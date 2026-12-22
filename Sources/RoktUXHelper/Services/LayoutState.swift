import Foundation
import SwiftUI
import DcuiSchema
import Combine

@available(iOS 13.0, *)
class LayoutState: LayoutStateRepresenting {

    static let breakPointsSharedKey = "breakPoints" // BreakPoint
    static let currentProgressKey = "currentProgress" // Binding<Int>
    static let visibleOfferIndexesKey = "visibleOfferIndexes" // [Int], independent of page/group progress
    static let totalItemsKey = "totalItems" // Int
    static let layoutType = "layoutCode" // PlacementLayoutCode
    static let viewableItemsKey = "viewableItems" // Binding<Int>
    static let layoutSettingsKey = "layoutSettings" // LayoutSettings
    static let customStateMap = "customStateMap" // CustomStateMap
    static let globalCustomStateMapKey = "globalCustomStateMap" // Global CustomStateMap
    static let activeCatalogItemKey = "activeCatalogItem" // CatalogItem
    static let activeCatalogItemScopeKey = "activeCatalogItemScope" // String, CatalogTemplateScope.id of the publisher
    static let fullOfferKey = "fullOffer" // OfferModel
    static let fullOfferScopeKey = "fullOfferScope" // CatalogTemplateScope of the offer in fullOfferKey
    static let catalogDropdownScopesKey = "catalogDropdownScopes" // [Int: CatalogTemplateScope] by offer slot
    static let catalogProductProgressionKey = "catalogProductProgression"
    static let catalogDropdownSelectedIndexKey = "catalogDropdownSelectedIndex" // [Int: Int] (attributeIndex -> optionIndex)
    // Holds runtime catalog values pushed by the host SDK after API calls
    // (e.g. {subtotal, tax, shipping, total} after `/cart/initialize-purchase`)
    // for reactive `%^DATA.catalogRuntime.<key>^%` placeholder resolution in text view models.
    static let catalogRuntimeDataKey = "catalogRuntimeData" // [String: String]
    static let defaultMaxActiveAutoAdvancingCarousels = 16

    /// Counter used during layout transformation to assign attribute indices to dropdowns.
    var nextCatalogDropdownAttributeIndex: Int = 0
    /// The offer whose catalog template is being transformed, so nodes inside it bind to that offer
    /// instead of `fullOfferKey`, which holds whichever offer was transformed last.
    var catalogTemplateScope: CatalogTemplateScope?

    private var _items = [String: Any]()
    private var _cachedBreakPoints: BreakPoint?
    private var _sortedBreakPointThresholds = [CGFloat]()
    private var _globalCustomStateMap = RoktUXCustomStateMap()
    private final class AutoAdvanceWaiterNode {
        let id: UUID
        let wake: () -> Bool
        weak var prev: AutoAdvanceWaiterNode?
        var next: AutoAdvanceWaiterNode?

        init(id: UUID, wake: @escaping () -> Bool) {
            self.id = id
            self.wake = wake
        }
    }

    private struct PromotedAutoAdvanceWaiter {
        let id: UUID
        let token: UInt64
        let wake: () -> Bool
    }

    private var _activeAutoAdvanceTokens: [UUID: UInt64] = [:]
    private var _waitingAutoAdvanceNodes: [UUID: AutoAdvanceWaiterNode] = [:]
    private var _waitingAutoAdvanceHead: AutoAdvanceWaiterNode?
    private var _waitingAutoAdvanceTail: AutoAdvanceWaiterNode?
    private var _nextAutoAdvanceToken: UInt64 = 0
    private let maxActiveAutoAdvancingCarousels: Int
    private var batchDepth = 0
    private var hasPendingPublish = false
    private(set) var itemsPublisher: CurrentValueSubject<[String: Any], Never> = .init([:])
    private let queue = DispatchQueue(label: kSharedDataItemsQueueLabel, attributes: .concurrent)
    let config: RoktUXConfig?
    let validationCoordinator: FormValidationCoordinating
    let placeholderTextLengthCache: PlaceholderTextLengthCache? = PlaceholderTextLengthCache()

    var items: [String: Any] {
        get {
            queue.sync {
                return _items
            }
        }
        set {
            let isBatching = queue.sync(flags: .barrier) {
                _items = newValue
                if let newBreakPoints = newValue[LayoutState.breakPointsSharedKey] as? BreakPoint {
                    if newBreakPoints != _cachedBreakPoints {
                        _cachedBreakPoints = newBreakPoints
                        _sortedBreakPointThresholds = newBreakPoints.values.sorted().map { CGFloat($0) }
                    }
                } else if _cachedBreakPoints != nil {
                    _cachedBreakPoints = nil
                    _sortedBreakPointThresholds = []
                }
                return deferPublishIfBatching()
            }
            if !isBatching {
                itemsPublisher.send(newValue)
            }
        }
    }

    /// Runs `updates` with publishing held back, then publishes once if anything was written.
    /// Writes are still readable straight away; only subscribers wait. Batches may nest, and only
    /// the outermost one publishes.
    func performBatchUpdates<T>(_ updates: () throws -> T) rethrows -> T {
        queue.sync(flags: .barrier) { batchDepth += 1 }
        defer {
            let shouldPublish = queue.sync(flags: .barrier) {
                batchDepth -= 1
                guard batchDepth == 0, hasPendingPublish else { return false }
                hasPendingPublish = false
                return true
            }
            if shouldPublish {
                publishStateChange()
            }
        }
        return try updates()
    }

    /// Call on `queue` under a barrier. Returns whether a batch is open, recording that it owes a publish.
    private func deferPublishIfBatching() -> Bool {
        guard batchDepth > 0 else { return false }
        hasPendingPublish = true
        return true
    }

    var actionCollection: ActionCollecting

    var colorMode: RoktUXConfig.ColorMode? {
        config?.colorMode
    }

    var imageLoader: (any RoktUXImageLoader)? {
        config?.imageLoader
    }

    let initialPluginViewState: RoktPluginViewState?
    private let pluginId: String?
    private let onPluginViewStateChange: ((RoktPluginViewState) -> Void)?

    init(actionCollection: ActionCollecting = ActionCollection(),
         config: RoktUXConfig? = nil,
         validationCoordinator: FormValidationCoordinating = FormValidationCoordinator(),
         pluginId: String? = nil,
         initialPluginViewState: RoktPluginViewState? = nil,
         onPluginViewStateChange: ((RoktPluginViewState) -> Void)? = nil,
         maxActiveAutoAdvancingCarousels: Int = LayoutState.defaultMaxActiveAutoAdvancingCarousels) {
        self.actionCollection = actionCollection
        self.config = config
        self.validationCoordinator = validationCoordinator
        self.pluginId = pluginId
        self.initialPluginViewState = initialPluginViewState
        self.onPluginViewStateChange = onPluginViewStateChange
        self.maxActiveAutoAdvancingCarousels = max(0, maxActiveAutoAdvancingCarousels)
        if let initialCustomStates = initialPluginViewState?.customStateMap {
            let globalEntries = initialCustomStates.filter { $0.key.position == nil }
            if !globalEntries.isEmpty {
                _globalCustomStateMap = globalEntries.reduce(into: RoktUXCustomStateMap()) { partialResult, element in
                    partialResult[element.key] = element.value
                }
            }
        }
        items[LayoutState.globalCustomStateMapKey] = globalCustomStateMapBinding
    }

    func capturePluginViewState(offerIndex: Int?, dismiss: Bool?) {
        guard let pluginId else { return }
        let currentProgress: Binding<Int>? = items[LayoutState.currentProgressKey] as? Binding<Int>
        let customStateMap: Binding<RoktUXCustomStateMap?>? = items[LayoutState.customStateMap] as? Binding<RoktUXCustomStateMap?>
        let globalStates = queue.sync { _globalCustomStateMap }
        // Filter out nil-position (global) entries from local state to avoid
        // resurrecting stale values that were cleared via resetGlobalCustomState.
        var combinedStates = (customStateMap?.wrappedValue ?? [:]).filter { $0.key.position != nil }
        for (key, value) in globalStates {
            combinedStates[key] = value
        }
        onPluginViewStateChange?(RoktPluginViewState(pluginId: pluginId,
                                                     offerIndex: offerIndex ?? currentProgress?.wrappedValue,
                                                     isPluginDismissed: dismiss,
                                                     customStateMap: combinedStates.isEmpty ? nil : combinedStates))
    }

    func setLayoutType(_ type: RoktUXPlacementLayoutCode) {
        items[LayoutState.layoutType] = type
    }

    func layoutType() -> RoktUXPlacementLayoutCode {
        (items[LayoutState.layoutType] as? RoktUXPlacementLayoutCode) ?? .unknown
    }

    func closeOnComplete() -> Bool {
        guard let layoutSettings = items[LayoutState.layoutSettingsKey] as? LayoutSettings,
              let closeOnComplete = layoutSettings.closeOnComplete
        else {
            return true
        }
        return closeOnComplete
    }

    /// Nil when the layout doesn't ask for a specific presentation, which is the case for every
    /// layout published before schema 2.10 — callers must treat nil as the platform's own sheet.
    func bottomSheetPresentation() -> BottomSheetPresentation? {
        (items[LayoutState.layoutSettingsKey] as? LayoutSettings)?.bottomSheetPresentation
    }

    func getGlobalBreakpointIndex(_ width: CGFloat?) -> Int {
        guard let width else { return 0 }
        let thresholds = queue.sync { _sortedBreakPointThresholds }
        guard !thresholds.isEmpty else { return 0 }

        var low = 0
        var high = thresholds.count
        while low < high {
            let mid = low + (high - low)/2
            if thresholds[mid] > width {
                high = mid
            } else {
                low = mid + 1
            }
        }
        return low
    }

    func publishStateChange() {
        let isBatching = queue.sync(flags: .barrier) { deferPublishIfBatching() }
        guard !isBatching else { return }
        itemsPublisher.send(items)
    }

    private lazy var globalCustomStateMapBinding: Binding<RoktUXCustomStateMap?> = Binding(
        get: { [weak self] in
            guard let self else { return nil }
            return self.queue.sync {
                self._globalCustomStateMap.isEmpty ? nil : self._globalCustomStateMap
            }
        },
        set: { [weak self] newValue in
            guard let self else { return }
            self.queue.async(flags: .barrier) {
                self._globalCustomStateMap = newValue ?? [:]
                DispatchQueue.main.async {
                    self.publishStateChange()
                }
            }
        }
    )

    func globalCustomStateValue(for key: String) -> Int? {
        let identifier = CustomStateIdentifiable(position: nil, key: key)
        return queue.sync { _globalCustomStateMap[identifier] }
    }

    func setGlobalCustomState(key: String, value: Int) {
        let identifier = CustomStateIdentifiable(position: nil, key: key)
        queue.async(flags: .barrier) {
            self._globalCustomStateMap[identifier] = value
            DispatchQueue.main.async {
                self.publishStateChange()
            }
        }
    }

    func resetGlobalCustomState(key: String) {
        let identifier = CustomStateIdentifiable(position: nil, key: key)
        queue.async(flags: .barrier) {
            self._globalCustomStateMap.removeValue(forKey: identifier)
            DispatchQueue.main.async {
                self.publishStateChange()
            }
        }
    }

    private func nextAutoAdvanceToken() -> UInt64 {
        _nextAutoAdvanceToken &+= 1
        return _nextAutoAdvanceToken
    }

    private func removeWaitingAutoAdvanceCarousel(for id: UUID) {
        guard let node = _waitingAutoAdvanceNodes.removeValue(forKey: id) else { return }
        if let prev = node.prev {
            prev.next = node.next
        } else {
            _waitingAutoAdvanceHead = node.next
        }
        if let next = node.next {
            next.prev = node.prev
        } else {
            _waitingAutoAdvanceTail = node.prev
        }
        node.prev = nil
        node.next = nil
    }

    private func enqueueWaitingAutoAdvanceCarousel(for id: UUID, wake: @escaping () -> Bool) {
        removeWaitingAutoAdvanceCarousel(for: id)
        let node = AutoAdvanceWaiterNode(id: id, wake: wake)
        if let tail = _waitingAutoAdvanceTail {
            tail.next = node
            node.prev = tail
            _waitingAutoAdvanceTail = node
        } else {
            _waitingAutoAdvanceHead = node
            _waitingAutoAdvanceTail = node
        }
        _waitingAutoAdvanceNodes[id] = node
    }

    private func dequeueWaitingAutoAdvanceCarousel() -> (id: UUID, wake: () -> Bool)? {
        guard let head = _waitingAutoAdvanceHead else { return nil }
        removeWaitingAutoAdvanceCarousel(for: head.id)
        return (id: head.id, wake: head.wake)
    }

    func acquireAutoAdvanceSlot(for id: UUID, onAvailable: @escaping () -> Bool) -> Bool {
        queue.sync(flags: .barrier) {
            guard maxActiveAutoAdvancingCarousels > 0 else {
                removeWaitingAutoAdvanceCarousel(for: id)
                return false
            }
            if _activeAutoAdvanceTokens[id] != nil {
                removeWaitingAutoAdvanceCarousel(for: id)
                _activeAutoAdvanceTokens[id] = nextAutoAdvanceToken()
                return true
            }
            if _activeAutoAdvanceTokens.count < maxActiveAutoAdvancingCarousels {
                removeWaitingAutoAdvanceCarousel(for: id)
                _activeAutoAdvanceTokens[id] = nextAutoAdvanceToken()
                return true
            }
            enqueueWaitingAutoAdvanceCarousel(for: id, wake: onAvailable)
            return false
        }
    }

    func releaseAutoAdvanceSlot(for id: UUID) {
        releaseAutoAdvanceSlot(for: id, matchingToken: nil)
    }

    private func releaseAutoAdvanceSlot(for id: UUID, matchingToken: UInt64?) {
        let nextWaiter: PromotedAutoAdvanceWaiter? = queue.sync(flags: .barrier) {
            if matchingToken == nil {
                removeWaitingAutoAdvanceCarousel(for: id)
            }
            guard let currentToken = _activeAutoAdvanceTokens[id] else { return nil }
            if let matchingToken, currentToken != matchingToken {
                return nil
            }
            _activeAutoAdvanceTokens.removeValue(forKey: id)
            guard _activeAutoAdvanceTokens.count < maxActiveAutoAdvancingCarousels,
                  let next = dequeueWaitingAutoAdvanceCarousel()
            else { return nil }
            let promotedToken = nextAutoAdvanceToken()
            _activeAutoAdvanceTokens[next.id] = promotedToken
            return PromotedAutoAdvanceWaiter(id: next.id, token: promotedToken, wake: next.wake)
        }
        guard let nextWaiter else { return }
        DispatchQueue.main.async { [weak self] in
            if !nextWaiter.wake() {
                self?.releaseAutoAdvanceSlot(for: nextWaiter.id, matchingToken: nextWaiter.token)
            }
        }
    }
}

extension Int {
    /// Returns the current value and increments it. Used for assigning sequential indices.
    mutating func advanceAndReturnPrevious() -> Int {
        let current = self
        self += 1
        return current
    }
}

/// Binds the nodes of one offer's catalog template to that offer.
struct CatalogTemplateScope {
    let offer: OfferModel
    let offerIndex: Int?
    let inStockItemIDs: Set<String>
    /// Layout-state key for this offer's dropdown selections (`[attributeIndex: optionIndex]`).
    let dropdownSelectionKey: String
    /// Identifies the offer slot that published the active catalog item.
    var id: String { dropdownSelectionKey }

    init(offer: OfferModel, offerIndex: Int?) {
        self.offer = offer
        self.offerIndex = offerIndex
        self.inStockItemIDs = Self.inStockItemIDs(for: offer)
        self.dropdownSelectionKey = offerIndex.map { "\(LayoutState.catalogDropdownSelectedIndexKey).\($0)" }
            ?? LayoutState.catalogDropdownSelectedIndexKey
    }

    static func inStockItemIDs(for offer: OfferModel) -> Set<String> {
        guard let group = offer.catalogItemGroup else { return [] }
        let inStock = Set((offer.catalogItems ?? []).filter(\.isInStock).map(\.catalogItemId))
        guard !inStock.isEmpty else { return [] }
        return inStock.intersection(group.catalogItemIds)
    }
}
