import Foundation
import Combine
import DcuiSchema

@available(iOS 13.0, *)
protocol LayoutStateRepresenting: Hashable, Equatable, AnyObject {
    var items: [String: Any] { get set }
    var itemsPublisher: CurrentValueSubject<[String: Any], Never> { get }
    var actionCollection: ActionCollecting { get set }
    var imageLoader: RoktUXImageLoader? { get }
    var colorMode: RoktUXConfig.ColorMode? { get }
    var config: RoktUXConfig? { get }
    var initialPluginViewState: RoktPluginViewState? { get }
    var validationCoordinator: FormValidationCoordinating { get }
    var placeholderTextLengthCache: PlaceholderTextLengthCache? { get }
    func setLayoutType(_ type: RoktUXPlacementLayoutCode)
    func layoutType() -> RoktUXPlacementLayoutCode
    func closeOnComplete() -> Bool
    func bottomSheetPresentation() -> BottomSheetPresentation?
    func getGlobalBreakpointIndex(_ width: CGFloat?) -> Int
    func capturePluginViewState(offerIndex: Int?, dismiss: Bool?)
    func publishStateChange()
    func setGlobalCustomState(key: String, value: Int)
    func resetGlobalCustomState(key: String)
    func globalCustomStateValue(for key: String) -> Int?
    func acquireAutoAdvanceSlot(for id: UUID, onAvailable: @escaping () -> Bool) -> Bool
    func releaseAutoAdvanceSlot(for id: UUID)
}

extension LayoutStateRepresenting {
    var placeholderTextLengthCache: PlaceholderTextLengthCache? { nil }
    func acquireAutoAdvanceSlot(for id: UUID, onAvailable: @escaping () -> Bool) -> Bool { true }
    func releaseAutoAdvanceSlot(for id: UUID) {}

    /// Publishes the active catalog item together with the offer slot that chose it, in one write so
    /// no subscriber sees the item paired with a stale publisher.
    func publishActiveCatalogItem(_ catalogItem: CatalogItem, scopeId: String?) {
        var updated = items
        updated[LayoutState.activeCatalogItemScopeKey] = scopeId
        updated[LayoutState.activeCatalogItemKey] = catalogItem
        items = updated
    }
}
