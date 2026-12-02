import DcuiSchema

/// The content of an accessibility group, converted to the general layout model so the existing
/// builders render it. The schema keeps grouped content in its own type only to restrict which
/// nodes may appear inside a group.
extension AccessibilityGroupedContentChildren {
    var layoutSchemaModel: LayoutSchemaModel {
        switch self {
        case .row(let model):
            .row(RowModel(styles: model.styles, children: model.children.map(\.layoutSchemaModel)))
        case .column(let model):
            .column(ColumnModel(styles: model.styles, children: model.children.map(\.layoutSchemaModel)))
        case .zStack(let model):
            .zStack(ZStackModel(styles: model.styles, children: model.children.map(\.layoutSchemaModel)))
        case .when(let model):
            .when(WhenModel(predicates: model.predicates,
                            children: model.children.map(\.layoutSchemaModel),
                            transition: model.transition,
                            hide: model.hide))
        case .staticImage(let model): .staticImage(model)
        case .dataImage(let model): .dataImage(model)
        case .basicText(let model): .basicText(model)
        }
    }
}
