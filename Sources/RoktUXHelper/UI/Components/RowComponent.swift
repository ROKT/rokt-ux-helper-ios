import SwiftUI
import DcuiSchema

@available(iOS 15, *)
struct RowComponent: View {
    @SwiftUI.Environment(\.colorScheme) var colorScheme
    @SwiftUI.Environment(\.useContentHeightForPercentages) private var useContentHeightForPercentages
    @SwiftUI.Environment(\.containerHeightFollowsContent) private var containerHeightFollowsContent
    @SwiftUI.Environment(\.scrollContentPinsToViewport) private var scrollContentPinsToViewport
    @SwiftUI.Environment(\.useContentWidthForPercentages) private var useContentWidthForPercentages
    @SwiftUI.Environment(\.widthOfferFollowsContent) private var widthOfferFollowsContent

    var style: BaseStyles? {
        switch styleState {
        case .hovered:
            model.stylingProperties?[safe: breakpointIndex]?.hovered
        case .pressed:
            model.stylingProperties?[safe: breakpointIndex]?.pressed
        case .disabled:
            model.stylingProperties?[safe: breakpointIndex]?.disabled
        default:
            model.stylingProperties?[safe: breakpointIndex]?.default
        }
    }

    @EnvironmentObject var globalScreenSize: GlobalScreenSize
    @State var breakpointIndex: Int = 0
    @State var frameChangeIndex: Int = 0

    var containerStyle: ContainerStylingProperties? { (currentStyle ?? style)?.container }
    var dimensionStyle: DimensionStylingProperties? { (currentStyle ?? style)?.dimension }
    var flexStyle: FlexChildStylingProperties? { (currentStyle ?? style)?.flexChild }
    var borderStyle: BorderStylingProperties? { (currentStyle ?? style)?.border }
    var spacingStyle: SpacingStylingProperties? { (currentStyle ?? style)?.spacing }
    var backgroundStyle: BackgroundStylingProperties? { (currentStyle ?? style)?.background }

    let config: ComponentConfig
    @ObservedObject var model: RowViewModel

    @Binding var parentWidth: CGFloat?
    @Binding var parentHeight: CGFloat?
    @Binding var styleState: StyleState
    @State private var availableWidth: CGFloat?
    @State private var availableHeight: CGFloat?
    @State private var scrollViewportWidth: CGFloat?
    @State private var currentStyle: BaseStyles?

    let parentOverride: ComponentParentOverride?
    var isScrollable: Bool = false

    var passableBackgroundStyle: BackgroundStylingProperties? {
        backgroundStyle ?? parentOverride?.parentBackgroundStyle
    }

    var verticalAlignment: VerticalAlignmentProperty {
        if let justifyContent = containerStyle?.alignItems?.asVerticalAlignmentProperty {
            return justifyContent
        } else if let parentAlign = parentOverride?.parentVerticalAlignment?.asVerticalAlignmentProperty {
            return parentAlign
        } else {
            return .top
        }
    }

    var horizontalAlignment: HorizontalAlignmentProperty {
        if let alignItems = containerStyle?.justifyContent?.asHorizontalAlignmentProperty {
            return alignItems
        } else if let parentAlign = parentOverride?.parentHorizontalAlignment?.asHorizontalAlignmentProperty {
            return parentAlign
        } else {
            return .start
        }
    }

    var accessibilityBehavior: AccessibilityChildBehavior {
        model.accessibilityGrouped ? .combine : .contain
    }

    private var widthModifier: WidthModifier {
        WidthModifier(widthProperty: dimensionStyle?.width,
                      minimum: dimensionStyle?.minWidth,
                      maximum: dimensionStyle?.maxWidth,
                      alignment: horizontalAlignment.getAlignment(),
                      defaultWidth: .fitWidth,
                      parentWidth: parentWidth)
    }

    // A `ScrollView` is greedy along its scroll axis. When no style constrains this
    // row's width, pin the viewport to its content so a scrollable row wraps exactly
    // like a non-scrollable one.
    private var scrollViewWrapsContent: Bool {
        let stretchesHorizontally = config.parent == .column
            && (flexStyle?.alignSelf == .stretch || parentOverride?.stretchChildren == true)

        return widthModifier.fixedWidth == nil
            && widthModifier.frameMinWidth == nil
            && widthModifier.frameMaxWidth == nil
            && !widthModifier.isPercentageWidth
            && flexStyle?.weight == nil
            && !stretchesHorizontally
    }

    // A wrapping row is as wide as its children together. A child sized as a percentage of that
    // measured width could feed back into the row's width, a possible sizing feedback loop.
    // To prevent it, such a child keeps its content width. The rule does not inspect the fraction
    // or the siblings, so it intentionally changes rendering even for percentage layouts not shown
    // to diverge.
    // A percentage-width row inside a wrapping row (or without a parent width) also follows its
    // content, so its own percentage children keep their content width too.
    // A row that fills a width offered from outside (a weight in a row, a stretch in a column)
    // is as wide as that offer, so its children keep their percentage widths.
    private var childrenUseContentWidthForPercentages: Bool {
        if ContentWidthPolicy.isBoundedFromOutside(dimension: dimensionStyle,
                                                   flex: flexStyle,
                                                   parent: config.parent,
                                                   parentOverride: parentOverride,
                                                   offerFollowsContent: widthOfferFollowsContent) {
            return false
        }
        switch dimensionStyle?.width {
        case .fit(.wrapContent):
            return true
        case .percentage:
            return useContentWidthForPercentages || parentWidth == nil
        default:
            return false
        }
    }

    private var mainAxisAlignment: Alignment {
        rowPrimaryAxisAlignment(justifyContent: containerStyle?.justifyContent)
    }

    // A ScrollView pins its content to the leading edge, so `justifyContent` cannot place
    // the stack on its own. Let the stack fill a viewport that is wider than its content and
    // carry the alignment; wider content leaves this a no-op and still defines the scroll range.
    private var scrollContentMinWidth: CGFloat? {
        scrollViewWrapsContent ? nil : scrollViewportWidth
    }

    var body: some View {
        build()
            .applyLayoutModifier(
                verticalAlignmentProperty: verticalAlignment,
                horizontalAlignmentProperty: horizontalAlignment,
                spacing: spacingStyle,
                dimension: dimensionStyle,
                flex: flexStyle,
                border: borderStyle,
                background: backgroundStyle,
                container: containerStyle,
                parent: config.parent,
                parentWidth: $parentWidth,
                parentHeight: $parentHeight,
                parentOverride: parentOverride?.updateBackground(passableBackgroundStyle),
                defaultHeight: .wrapContent,
                defaultWidth: .fitWidth,
                isContainer: true,
                containerType: .row,
                frameChangeIndex: $frameChangeIndex,
                imageLoader: model.imageLoader
            )
            .readSize(spacing: spacingStyle) { size in
                availableWidth = size.width
                availableHeight = size.height
            }
            .onGlobalScreenWidthChange(globalScreenSize.width) { newSize in
                model.width = newSize ?? 0
                DispatchQueue.main.async {
                    breakpointIndex = model.updateBreakpointIndex(for: newSize)
                    frameChangeIndex += 1
                    updateStyle()
                }
            }
            .accessibilityElement(children: accessibilityBehavior)
            .onLoad {
                currentStyle = style
                updateStyle()
                // Pass the config to the model as early as possible
                model.componentConfig = config
            }
            .onChange(of: model.animate) { _ in
                updateStyle()
            }
    }

    private func updateStyle() {
        if model.animate {
            withAnimation(.linear(duration: model.animatableStyle?.duration ?? 0)) {
                currentStyle = .union(style, diff: model.animatableStyle?.style)
            }
        } else {
            currentStyle = style
        }
    }

    @ViewBuilder
    func build() -> some View {
        // Horizontal sizing, decoration and margin are applied by `applyLayoutModifier`
        // outside this `ScrollView`, so they belong to the viewport while the stack
        // inside stays unbounded and defines the scrollable range.
        if isScrollable {
            ScrollView(.horizontal) {
                stack().frame(minWidth: scrollContentMinWidth, alignment: mainAxisAlignment)
                    // A scroll view offers its content no width, so a fill inside it follows content.
                    .environment(\.widthOfferFollowsContent, true)
            }
            .fixedSize(horizontal: scrollViewWrapsContent, vertical: false)
            .readFrameSize { scrollViewportWidth = $0.width }
        } else {
            stack()
        }
    }

    /// A row's height follows its content when `alignItems: .stretch` fixes its vertical size or
    /// when its enclosing container follows content, unless the row's own height is pinned.
    private var heightFollowsContent: Bool {
        ContentHeightPolicy.containerFollowsContent(
            dimension: dimensionStyle,
            flex: flexStyle,
            parent: config.parent,
            parentOverride: parentOverride,
            fixesOwnHeight: containerStyle?.alignItems == .stretch,
            scrollContentPinsToViewport: scrollContentPinsToViewport,
            useContentHeightForPercentages: useContentHeightForPercentages,
            containerHeightFollowsContent: containerHeightFollowsContent
        )
    }

    private func stack() -> some View {
        return HStack(alignment: rowPerpendicularAxisAlignment(alignItems: containerStyle?.alignItems),
                      spacing: CGFloat(containerStyle?.gap ?? 0)) {
            if let children = model.children {
                ForEach(children, id: \.self) { child in
                    LayoutSchemaComponent(
                        config: config.updateParent(.row),
                        layout: child,
                        parentWidth: $availableWidth,
                        parentHeight: $availableHeight,
                        styleState: $styleState,
                        parentOverride:
                            ComponentParentOverride(
                                parentVerticalAlignment: rowPerpendicularAxisAlignment(
                                    alignItems: containerStyle?.alignItems
                                ),
                                parentHorizontalAlignment: rowPrimaryAxisAlignment(
                                    justifyContent: containerStyle?.justifyContent
                                ).asHorizontalType,
                                parentBackgroundStyle: passableBackgroundStyle,
                                stretchChildren: containerStyle?.alignItems == .stretch
                            )
                    )
                    .environment(\.useContentHeightForPercentages, false)
                    .environment(\.containerHeightFollowsContent, heightFollowsContent)
                    .environment(\.useContentWidthForPercentages, childrenUseContentWidthForPercentages)
                }
            }
        }
    }
}
