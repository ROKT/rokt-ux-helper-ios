import Foundation
import Combine
import DcuiSchema

@available(iOS 15, *)
final class CatalogCombinedCollectionViewModel: Identifiable, Hashable, ScreenSizeAdaptive, ObservableObject {
    typealias Item = CatalogCombinedCollectionStyles

    let id: UUID = UUID()
    @Published var children: [LayoutSchemaViewModel]?
    let defaultStyle: [CatalogCombinedCollectionStyles]?
    weak var layoutState: (any LayoutStateRepresenting)?
    weak var eventService: EventServicing?
    private let childBuilder: ((CatalogItem) -> [LayoutSchemaViewModel]?)?
    /// The offer's own items. The active item lives in layout state shared by every slot, so a
    /// publish can name another offer's item; only these are ever built or reported.
    private let ownedItems: [CatalogItem]
    /// The `CatalogTemplateScope.id` of this collection's offer slot.
    private let scopeId: String?
    /// The owned item the current children were built for.
    private(set) var activeCatalogItem: CatalogItem?
    private var lastPublishedItemId: String?
    private var hasSentImpression = false

    var activeCatalogItemId: String? { activeCatalogItem?.catalogItemId }

    var imageLoader: RoktUXImageLoader? {
        layoutState?.imageLoader
    }

    /// `children` must have been built for `ownedItems.first`, which becomes the active item.
    init(
        children: [LayoutSchemaViewModel]?,
        defaultStyle: [CatalogCombinedCollectionStyles]?,
        layoutState: any LayoutStateRepresenting,
        eventService: EventServicing? = nil,
        ownedItems: [CatalogItem],
        scopeId: String? = nil,
        childBuilder: ((CatalogItem) -> [LayoutSchemaViewModel]?)? = nil
    ) {
        self.children = children
        self.defaultStyle = defaultStyle
        self.layoutState = layoutState
        self.eventService = eventService
        self.ownedItems = ownedItems
        self.scopeId = scopeId
        self.activeCatalogItem = ownedItems.first
        self.lastPublishedItemId = ownedItems.first?.catalogItemId
        self.childBuilder = childBuilder
    }

    /// Reports the impression of the item shown when the collection first appears, unless a
    /// rebuild has already reported one.
    func collectionDidAppear() {
        guard !hasSentImpression, let activeCatalogItem else { return }
        sendImpression(for: activeCatalogItem)
    }

    /// Handles a publish of the shared active catalog item. Publishes by another offer slot, repeat
    /// publishes of the same id, and publishes of the item already shown, do nothing.
    @discardableResult
    func activeCatalogItemDidChange(to catalogItem: CatalogItem, publishedBy publisher: String? = nil) -> Bool {
        if let publisher, let scopeId, publisher != scopeId { return false }
        guard catalogItem.catalogItemId != lastPublishedItemId else { return false }
        lastPublishedItemId = catalogItem.catalogItemId
        guard catalogItem.catalogItemId != activeCatalogItemId else { return false }
        return rebuildChildren(for: catalogItem)
    }

    /// Rebuilds for this offer's item with the requested id, and reports that owned item (not the
    /// requested one, which can come from another offer sharing the id). Refuses ids it does not own.
    @discardableResult
    func rebuildChildren(for requested: CatalogItem) -> Bool {
        guard let owned = ownedItems.first(where: { $0.catalogItemId == requested.catalogItemId }),
              let newChildren = childBuilder?(owned) else { return false }
        activeCatalogItem = owned

        newChildren.forEach { child in
            AttributedStringTransformer.convertRichTextHTMLIfExists(
                uiModel: child,
                config: layoutState?.config
            )
        }

        children = newChildren
        sendImpression(for: owned)

        return true
    }

    private func sendImpression(for catalogItem: CatalogItem) {
        hasSentImpression = true
        eventService?.sendSlotImpressionEvent(
            instanceGuid: catalogItem.instanceGuid,
            jwtToken: catalogItem.token
        )
    }

    static func == (lhs: CatalogCombinedCollectionViewModel, rhs: CatalogCombinedCollectionViewModel) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
