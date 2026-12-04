import DcuiSchema

/// Checks raw children so hidden branches and unexpanded templates cannot introduce nested actions.
enum SchemaInteractionValidation {
    /// `slotsContainNewAction` is `containsNewAction(in:)` over the slot layout variants, computed once by the
    /// caller so a distribution node does not re-walk every slot for each interactive ancestor.
    static func validate(_ children: [LayoutSchemaModel], slotsContainNewAction: Bool = false) throws {
        if containsNewAction(in: children, slotsContainNewAction: slotsContainNewAction) {
            throw LayoutTransformerError
                .unsupportedFeature("interactive ancestor contains an inline action or CatalogCarouselCollection")
        }
    }

    static func containsNewAction(in nodes: [LayoutSchemaModel], slotsContainNewAction: Bool = false) -> Bool {
        var pending = nodes
        while let node = pending.popLast() {
            switch node {
            case .catalogCarouselCollection: return true
            case .inlineContainer(let model):
                if model.children.contains(where: { if case .basicText = $0 { return false }; return true }) {
                    return true
                }
            case .oneByOneDistribution, .carouselDistribution, .groupedDistribution:
                if slotsContainNewAction { return true }
            default:
                pending.append(contentsOf: children(of: node))
            }
        }
        return false
    }

    private static func children(of node: LayoutSchemaModel) -> [LayoutSchemaModel] {
        switch node {
        case .row(let model): return model.children
        case .column(let model): return model.children
        case .scrollableRow(let model): return model.children
        case .scrollableColumn(let model): return model.children
        case .zStack(let model): return model.children
        case .overlay(let model): return model.children
        case .bottomSheet(let model): return model.children
        case .when(let model): return model.children
        case .staticLink(let model): return model.children
        case .closeButton(let model): return model.children
        case .progressControl(let model): return model.children
        case .creativeResponse(let model): return model.children
        case .toggleButtonStateTrigger(let model): return model.children
        case .catalogResponseButton(let model): return model.children
        case .catalogDevicePayButton(let model): return model.children
        case .catalogStackedCollection(let model):
            switch model.template {
            case .row(let row): return row.children
            case .column(let column): return column.children
            }
        case .catalogCombinedCollection(let model):
            switch model.template {
            case .row(let row): return row.children
            case .column(let column): return column.children
            }
        case .staticImage, .dataImage, .dataImageCarousel, .richText, .basicText, .progressIndicator,
             .oneByOneDistribution, .carouselDistribution, .groupedDistribution, .catalogDropdown,
             .catalogImageGallery, .inlineContainer, .catalogCarouselCollection, .accessibilityGrouped:
            return []
        }
    }
}
