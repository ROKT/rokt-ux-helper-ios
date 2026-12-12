import SwiftUI
import DcuiSchema

@available(iOS 15, *)
struct BasicTextComponent: View {
    @SwiftUI.Environment(\.colorScheme) var colorScheme
    @SwiftUI.Environment(\.sizeCategory) var sizeCategory

    var style: BasicTextStyle? { model.currentStylingProperties }
    var dimensionStyle: DimensionStylingProperties? { style?.dimension }
    var flexStyle: FlexChildStylingProperties? { style?.flexChild }
    var spacingStyle: SpacingStylingProperties? { style?.spacing }
    var backgroundStyle: BackgroundStylingProperties? { style?.background }

    var lineLimit: Int? {
        guard let lineLimit = style?.text?.lineLimit else { return nil }
        return Int(lineLimit)
    }
    var lineHeight: CGFloat { style?.text?.lineSpacing() ?? 0 }

    var lineHeightPadding: CGFloat { style?.text?.lineHeightPadding() ?? 0 }

    @EnvironmentObject var globalScreenSize: GlobalScreenSize

    let config: ComponentConfig
    @ObservedObject var model: BasicTextViewModel

    @Binding var parentWidth: CGFloat?
    @Binding var parentHeight: CGFloat?

    @Binding var styleState: StyleState

    @Binding var currentIndex: Int
    @Binding var viewableItems: Int

    var totalOffers: Int
    var totalPages: Int {
        return Int(ceil(Double(totalOffers)/Double(viewableItems)))
    }

    var stateReplacedValue: String {
        model.stateReplacedText
    }

    let parentOverride: ComponentParentOverride?

    let expandsToContainerOnSelfAlign: Bool

    var verticalAlignment: VerticalAlignmentProperty {
        parentOverride?.parentVerticalAlignment?.asVerticalAlignmentProperty ?? .top
    }

    var horizontalAlignment: HorizontalAlignmentProperty {
        if let textAlign = style?.text?.horizontalTextAlign?.asHorizontalAlignmentProperty {
            return textAlign
        } else if let parentAlign = parentOverride?.parentHorizontalAlignment?.asHorizontalAlignmentProperty {
            return parentAlign
        } else {
            return .start
        }
    }

    var horizontalAlignmentOverride: HorizontalAlignment? {
        style?.text?.horizontalTextAlign?.asAlignment.horizontal
    }

    init(
        config: ComponentConfig,
        model: BasicTextViewModel,
        parentWidth: Binding<CGFloat?>,
        parentHeight: Binding<CGFloat?>,
        styleState: Binding<StyleState>,
        parentOverride: ComponentParentOverride?,
        expandsToContainerOnSelfAlign: Bool
    ) {
        self.config = config
        self.model = model

        _parentWidth = parentWidth
        _parentHeight = parentHeight
        _styleState = styleState

        self.parentOverride = parentOverride
        self.expandsToContainerOnSelfAlign = expandsToContainerOnSelfAlign

        _currentIndex = model.currentIndex
        totalOffers = model.totalOffer
        _viewableItems = model.viewableItems
    }

    var body: some View {
        if !stateReplacedValue.isEmpty {
            build()
                .applyLayoutModifier(
                    verticalAlignmentProperty: verticalAlignment,
                    horizontalAlignmentProperty: horizontalAlignment,
                    spacing: spacingStyle,
                    dimension: dimensionStyle,
                    flex: flexStyle,
                    border: nil,
                    background: backgroundStyle,
                    parent: config.parent,
                    parentWidth: $parentWidth,
                    parentHeight: $parentHeight,
                    parentOverride: parentOverride,
                    horizontalAlignmentOverride: horizontalAlignmentOverride,
                    defaultHeight: .wrapContent,
                    defaultWidth: .wrapContent,
                    expandsToContainerOnSelfAlign: expandsToContainerOnSelfAlign,
                    imageLoader: model.imageLoader
                )
                .onChange(of: styleState) { styleState in
                    model.styleState = styleState
                }
                .onChange(of: currentIndex) { newIndex in
                    model.refreshStateDisplay(currentIndex: newIndex, viewableItems: viewableItems)
                }
                .onChange(of: viewableItems) { newViewableItems in
                    model.refreshStateDisplay(currentIndex: currentIndex, viewableItems: newViewableItems)
                }
                .onChange(of: style?.text) { _ in
                    model.validateFont(textStyle: style?.text)
                }
                .onAppear {
                    model.refreshStateDisplay(currentIndex: currentIndex, viewableItems: viewableItems)
                    model.validateFont(textStyle: style?.text)
                }
                .onGlobalScreenWidthChange(globalScreenSize.width) { newSize in
                    DispatchQueue.main.async {
                        // update breakpoint index
                        let index = min(model.layoutState?.getGlobalBreakpointIndex(newSize) ?? 0,
                                        (model.defaultStyle?.count ?? 1) - 1)
                        model.breakpointIndex = index >= 0 ? index : 0
                    }
                }
        }
    }

    func build() -> some View {
        Text(stateReplacedValue)
            .styledText(style?.text)
            .foregroundColor(hex: style?.text?.textColor?.getAdaptiveColor(colorScheme))
    }
}
