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
    /// or an empty string.
    static func decodeOuterLayoutSchema<Key: CodingKey>(
        from container: KeyedDecodingContainer<Key>,
        forKey key: Key
    ) throws -> OuterLayoutSchemaNetworkModel? {
        guard let schemaString = try container.decodeIfPresent(String.self, forKey: key),
              !schemaString.isEmpty,
              let schemaData = schemaString.data(using: .utf8)
        else { return nil }
        let model = try JSONDecoder().decode(OuterLayoutSchemaNetworkModel.self, from: schemaData)
        if let layout = model.layout {
            try validateNodeCount(layout)
        }
        return model
    }

    /// Decodes the `layout_variant_schema` field — a JSON string — into the typed
    /// `LayoutSchemaModel`. Returns `nil` when the field is absent or an empty
    /// string.
    static func decodeLayoutVariantSchema<Key: CodingKey>(
        from container: KeyedDecodingContainer<Key>,
        forKey key: Key
    ) throws -> LayoutSchemaModel? {
        guard let schemaString = try container.decodeIfPresent(String.self, forKey: key),
              !schemaString.isEmpty,
              let schemaData = schemaString.data(using: .utf8)
        else { return nil }
        let model = try JSONDecoder().decode(LayoutSchemaModel.self, from: schemaData)
        try validateNodeCount(model)
        return model
    }

    private static func validateNodeCount(_ root: LayoutSchemaModel) throws {
        var counter = LayoutNodeCounter()
        try counter.validate(root)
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
    private var pending: [Node] = []

    mutating func validate(_ root: LayoutSchemaModel) throws {
        try enqueue([root], as: Node.layout)
        while let node = pending.popLast() {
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
    }

    private mutating func enqueue<Child>(_ children: [Child], as wrap: (Child) -> Node) throws {
        // Charge the batch before appending so a wide tree cannot grow the stack past the limit.
        try charge(children.count)
        for child in children {
            pending.append(wrap(child))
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
        case .staticImage, .dataImage, .dataImageCarousel, .richText, .basicText, .progressIndicator,
             .oneByOneDistribution, .carouselDistribution, .groupedDistribution, .catalogDropdown,
             .catalogImageGallery:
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
