import Foundation
import DcuiSchema

/// Helpers for decoding the v2 selection-response layout-schema fields, which
/// arrive on the wire as JSON **strings** and are parsed into the renderer's
/// typed schema models. This matches the existing pattern in
/// ``LayoutVariantModel``.
@available(iOS 13, *)
enum SelectSchemaParsing {

    /// Decodes the `outer_layout_schema` field — a JSON string — into the typed
    /// ``OuterLayoutSchemaNetworkModel``. Returns `nil` when the field is absent
    /// or an empty string. `slotNodeCount` is the node total of the placement's
    /// slot layout variants, which every distribution node renders once.
    static func decodeOuterLayoutSchema<Key: CodingKey>(
        from container: KeyedDecodingContainer<Key>,
        forKey key: Key,
        slotNodeCount: Int
    ) throws -> OuterLayoutSchemaNetworkModel? {
        guard let schemaString = try container.decodeIfPresent(String.self, forKey: key),
              !schemaString.isEmpty,
              let schemaData = schemaString.data(using: .utf8)
        else { return nil }
        let model = try JSONDecoder().decode(OuterLayoutSchemaNetworkModel.self, from: schemaData)
        if let layout = model.layout {
            var counter = LayoutNodeCounter()
            try counter.validate(layout)
            // Both factors are capped (4,096 nodes and 128 x 4,096 slot nodes), so the product fits in Int.
            let expandedNodeCount = counter.expandedNodeCount + counter.distributionCount * slotNodeCount
            guard expandedNodeCount <= SelectDecodeLimits.maxExpandedLayoutNodeCount else {
                throw SelectDecodeLimits.Exceeded.expandedLayoutNodes(count: expandedNodeCount,
                                                                      distributions: counter.distributionCount)
            }
        }
        return model
    }

    /// Decodes the `layout_variant_schema` field — a JSON string — into the typed
    /// `LayoutSchemaModel` and the node count it expands to for the slot's `offer`.
    /// Returns `nil` when the field is absent or an empty string.
    static func decodeLayoutVariantSchema<Key: CodingKey>(
        from container: KeyedDecodingContainer<Key>,
        forKey key: Key,
        offer: SelectOffer?
    ) throws -> (schema: LayoutSchemaModel, nodeCount: Int)? {
        guard let schemaString = try container.decodeIfPresent(String.self, forKey: key),
              !schemaString.isEmpty,
              let schemaData = schemaString.data(using: .utf8)
        else { return nil }
        let model = try JSONDecoder().decode(LayoutSchemaModel.self, from: schemaData)
        var counter = LayoutNodeCounter(offer: offer)
        try counter.validate(model)
        return (model, counter.expandedNodeCount)
    }
}

/// Counts decoded nodes before mapping them to view models. Walk the original typed
/// children, without recursively adapting catalog templates or allocating a second tree.
private struct LayoutNodeCounter {
    private enum Node {
        case layout(LayoutSchemaModel)
        case accessibility(AccessibilityGroupedLayoutChildren)
        case accessibilityContent(AccessibilityGroupedContentChildren)
        case catalogCard(CatalogCarouselCollectionTemplateNodeChildren)
        case catalogAction(CatalogCarouselCollectionNonInteractableChildren)
    }

    private var remaining = SelectDecodeLimits.maxLayoutNodeCount
    private var pending: [(node: Node, weight: Int)] = []
    /// How many times the transform builds or walks the node being visited: at least once, and once per
    /// catalog item of each enclosing catalog template (plus one for a carousel's template check).
    private var weight = 1
    private let catalogItemCount: Int
    /// The most images on one catalog item; a gallery builds one view per image of its item.
    private let catalogItemImageCount: Int
    private let creativeImageCount: Int
    private let longestCreativeImageKey: Int
    /// Distribution nodes are counted as one node here; the caller charges their slot expansion.
    private(set) var distributionCount = 0
    private(set) var expandedNodeCount = 0

    /// `offer` is the slot's offer; nil for an outer layout, where catalog templates and images do not expand.
    init(offer: SelectOffer? = nil) {
        let items = offer?.catalogItems ?? []
        catalogItemCount = items.count
        catalogItemImageCount = items.map { $0.images?.count ?? 0 }.max() ?? 0
        creativeImageCount = offer?.creative?.images?.count ?? 0
        longestCreativeImageKey = offer?.creative?.images?.keys.map(\.utf8.count).max() ?? 0
    }

    mutating func validate(_ root: LayoutSchemaModel) throws {
        try enqueue([root], as: Node.layout)
        while let (node, nodeWeight) = pending.popLast() {
            weight = nodeWeight
            switch node {
            case .layout(let model): try visitLayout(model)
            case .accessibility(let model): try visitAccessibility(model)
            case .accessibilityContent(let model): try visitAccessibilityContent(model)
            case .catalogCard(let model): try visitCatalogCard(model)
            case .catalogAction(let model): try visitCatalogAction(model)
            }
        }
    }

    private mutating func charge(_ count: Int) throws {
        guard remaining >= count else { throw SelectDecodeLimits.Exceeded.layoutNodes }
        remaining -= count
        try chargeExpanded(count)
    }

    private mutating func chargeExpanded(_ count: Int) throws {
        // A template root is charged at its own weight first, so a weight above the budget never reaches a child.
        expandedNodeCount += count * weight
        guard expandedNodeCount <= SelectDecodeLimits.maxExpandedLayoutNodeCount else {
            throw SelectDecodeLimits.Exceeded.expandedLayoutNodes(count: expandedNodeCount,
                                                                  distributions: distributionCount)
        }
    }

    private mutating func enqueue<Child>(_ children: [Child], as wrap: (Child) -> Node) throws {
        // Charge the batch before appending so a wide tree cannot grow the stack past the limit.
        try charge(children.count)
        for child in children {
            pending.append((wrap(child), weight))
        }
    }

    private mutating func visitLayout(_ node: LayoutSchemaModel) throws {
        switch node {
        case .row(let model): try enqueue(model.children, as: Node.layout)
        case .column(let model): try enqueue(model.children, as: Node.layout)
        case .scrollableRow(let model): try enqueue(model.children, as: Node.layout)
        case .scrollableColumn(let model): try enqueue(model.children, as: Node.layout)
        case .zStack(let model): try enqueue(model.children, as: Node.layout)
        case .overlay(let model): try enqueue(model.children, as: Node.layout)
        case .bottomSheet(let model): try enqueue(model.children, as: Node.layout)
        case .when(let model): try enqueue(model.children, as: Node.layout)
        case .staticLink(let model): try enqueue(model.children, as: Node.layout)
        case .closeButton(let model): try enqueue(model.children, as: Node.layout)
        case .progressControl(let model): try enqueue(model.children, as: Node.layout)
        case .creativeResponse(let model): try enqueue(model.children, as: Node.layout)
        case .toggleButtonStateTrigger(let model): try enqueue(model.children, as: Node.layout)
        case .catalogResponseButton(let model): try enqueue(model.children, as: Node.layout)
        case .catalogDevicePayButton(let model): try enqueue(model.children, as: Node.layout)
        case .accessibilityGrouped(let model): try enqueue([model.child], as: Node.accessibility)
        case .catalogStackedCollection(let model):
            // Built once per catalog item; charged at least once because validation still walks an empty template.
            weight *= max(catalogItemCount, 1)
            try charge(1) // The template's row or column.
            switch model.template {
            case .row(let row): try enqueue(row.children, as: Node.layout)
            case .column(let column): try enqueue(column.children, as: Node.layout)
            }
        case .catalogCombinedCollection(let model):
            try charge(1)
            switch model.template {
            case .row(let row): try enqueue(row.children, as: Node.layout)
            case .column(let column): try enqueue(column.children, as: Node.layout)
            }
        case .catalogCarouselCollection(let model):
            // Adapted once before any card is built, then built once per catalog item.
            weight *= catalogItemCount + 1
            try charge(1)
            switch model.template {
            case .row(let row): try enqueue(row.children, as: Node.catalogCard)
            case .column(let column): try enqueue(column.children, as: Node.catalogCard)
            }
        case .inlineContainer(let model):
            try charge(model.children.count)
            for child in model.children {
                switch child {
                case .basicText: break
                case .staticLink(let link): try charge(link.children.count)
                case .toggleButtonStateTrigger(let toggle): try charge(toggle.children.count)
                }
            }
        case .oneByOneDistribution, .carouselDistribution, .groupedDistribution:
            distributionCount += 1
        case .catalogImageGallery: try chargeExpanded(catalogItemImageCount)
        case .dataImageCarousel(let model):
            // The carousel substring-matches every creative image key against every `|`-separated alternative.
            guard model.imageKey.utf8.count <= SelectDecodeLimits.maxImageKeyLength,
                  longestCreativeImageKey <= SelectDecodeLimits.maxImageKeyLength
            else { throw SelectDecodeLimits.Exceeded.imageKey }
            try chargeExpanded(creativeImageCount * max(model.imageKey.split(separator: "|").count, 1))
        case .staticImage, .dataImage, .richText, .basicText, .progressIndicator, .catalogDropdown:
            break
        }
    }

    private mutating func visitAccessibility(_ node: AccessibilityGroupedLayoutChildren) throws {
        switch node {
        case .row(let model): try enqueue(model.children, as: Node.accessibilityContent)
        case .column(let model): try enqueue(model.children, as: Node.accessibilityContent)
        case .zStack(let model): try enqueue(model.children, as: Node.accessibilityContent)
        }
    }

    private mutating func visitAccessibilityContent(_ node: AccessibilityGroupedContentChildren) throws {
        switch node {
        case .row(let model): try enqueue(model.children, as: Node.accessibilityContent)
        case .column(let model): try enqueue(model.children, as: Node.accessibilityContent)
        case .zStack(let model): try enqueue(model.children, as: Node.accessibilityContent)
        case .when(let model): try enqueue(model.children, as: Node.accessibilityContent)
        case .staticImage, .dataImage, .basicText: break
        }
    }

    private mutating func visitCatalogCard(_ node: CatalogCarouselCollectionTemplateNodeChildren) throws {
        switch node {
        case .row(let model): try enqueue(model.children, as: Node.catalogCard)
        case .column(let model): try enqueue(model.children, as: Node.catalogCard)
        case .zStack(let model): try enqueue(model.children, as: Node.catalogCard)
        case .when(let model): try enqueue(model.children, as: Node.catalogCard)
        case .staticLink(let model): try enqueue(model.children, as: Node.catalogAction)
        case .toggleButtonStateTrigger(let model): try enqueue(model.children, as: Node.catalogAction)
        case .catalogResponseButton(let model): try enqueue(model.children, as: Node.catalogAction)
        case .inlineContainer(let model):
            try charge(model.children.count)
            for child in model.children {
                switch child {
                case .basicText: break
                case .staticLink(let link): try charge(link.children.count)
                case .toggleButtonStateTrigger(let toggle): try charge(toggle.children.count)
                }
            }
        case .staticImage, .dataImage, .richText, .basicText: break
        }
    }

    private mutating func visitCatalogAction(_ node: CatalogCarouselCollectionNonInteractableChildren) throws {
        switch node {
        case .row(let model): try enqueue(model.children, as: Node.catalogAction)
        case .column(let model): try enqueue(model.children, as: Node.catalogAction)
        case .zStack(let model): try enqueue(model.children, as: Node.catalogAction)
        case .when(let model): try enqueue(model.children, as: Node.catalogAction)
        case .inlineContainer(let model): try charge(model.children.count)
        case .staticImage, .dataImage, .richText, .basicText: break
        }
    }
}
