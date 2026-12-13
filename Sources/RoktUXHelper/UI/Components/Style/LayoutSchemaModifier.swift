import SwiftUI
import DcuiSchema

private struct ContentHeightForPercentagesKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var useContentHeightForPercentages: Bool {
        get { self[ContentHeightForPercentagesKey.self] }
        set { self[ContentHeightForPercentagesKey.self] = newValue }
    }
}

private struct ContentWidthForPercentagesKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Set by a wrapping row on its children. Ordinary layout components reset it for their content.
    /// The three transparent forwarding containers (OneByOne distribution, Grouped distribution and
    /// ProgressControl) pass it on, until a wrapper whose width is set from outside stops it.
    var useContentWidthForPercentages: Bool {
        get { self[ContentWidthForPercentagesKey.self] }
        set { self[ContentWidthForPercentagesKey.self] = newValue }
    }
}

private struct WidthOfferFollowsContentKey: EnvironmentKey {
    static let defaultValue = false
}

private struct ResolvedPercentageWidthKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

extension EnvironmentValues {
    /// True where the width offered to a component comes from content, not an outside bound: inside a
    /// horizontal scroll view or a stretching column, until a fixed or resolved percentage width bounds it.
    var widthOfferFollowsContent: Bool {
        get { self[WidthOfferFollowsContentKey.self] }
        set { self[WidthOfferFollowsContentKey.self] = newValue }
    }
}

/// Whether a component's own width is set from outside its content, so percentage-width children
/// can share its measured width without that share feeding back into the width.
enum ContentWidthPolicy {
    /// A fixed width, or a fill of a width offered from outside: an explicit fit-width in any parent, a
    /// weight in a row or a stretch in a column, as `frame(dimension:...)` applies them. A stretch in a
    /// row or a weight in a column sizes the height only, and a fill of an offer that follows content
    /// follows content too.
    static func isBoundedFromOutside(dimension: DimensionStylingProperties?,
                                     flex: FlexChildStylingProperties?,
                                     parent: ComponentParentType,
                                     parentOverride: ComponentParentOverride?,
                                     offerFollowsContent: Bool) -> Bool {
        if case .fixed = dimension?.width {
            return true
        }
        if case .fit(.fitWidth) = dimension?.width {
            // `WidthModifier` gives an explicit fit-width `maxWidth: .infinity`, as a weight in a row does.
            return !offerFollowsContent
        }
        let fillsWidth = (parent == .row && (flex?.weight ?? 0) != 0)
            || (parent == .column && (flex?.alignSelf == .stretch || parentOverride?.stretchChildren == true))
        return fillsWidth && !offerFollowsContent
    }
}

@available(iOS 15, *)
struct LayoutSchemaModifier: ViewModifier, SpacingStyleable {
    @SwiftUI.Environment(\.useContentHeightForPercentages) private var useContentHeightForPercentages
    @SwiftUI.Environment(\.visibilityFrameReportDepth) private var visibilityFrameReportDepth
    @SwiftUI.Environment(\.useContentWidthForPercentages) private var useContentWidthForPercentages
    @SwiftUI.Environment(\.widthOfferFollowsContent) private var widthOfferFollowsContent
    @State private var hasPercentageWidthSubtree = false
    let verticalAlignmentProperty: VerticalAlignmentProperty
    let horizontalAlignmentProperty: HorizontalAlignmentProperty

    let spacing: SpacingStylingProperties?
    let dimension: DimensionStylingProperties?
    let flex: FlexChildStylingProperties?
    let border: BorderStylingProperties?
    let background: BackgroundStylingProperties?
    let container: CommonContainerStylingProperties?

    let parent: ComponentParentType

    @Binding var parentWidth: CGFloat?
    @Binding var parentHeight: CGFloat?

    let parentOverride: ComponentParentOverride?

    let verticalAlignmentOverride: VerticalAlignment?
    let horizontalAlignmentOverride: HorizontalAlignment?

    let defaultHeight: HeightFitProperty
    let defaultWidth: WidthFitProperty

    let expandsToContainerOnSelfAlign: Bool
    let isContainer: Bool
    let containerType: ComponentParentType
    let applyAlignSelf: Bool
    let applyMargin: Bool
    @Binding var frameChangeIndex: Int
    let clipsToBounds: Bool
    let imageLoader: RoktUXImageLoader?

    private var usesContentHeightForPercentages: Bool {
        if dimension?.maxHeight != nil {
            return false
        }
        let fillsHeight = (parent == .column && (flex?.weight ?? 0) != 0)
            || (parent == .row && (flex?.alignSelf == .stretch || parentOverride?.stretchChildren == true))
        if fillsHeight {
            return useContentHeightForPercentages
        }
        switch dimension?.height {
        case .fixed:
            return false
        case .percentage, .fit(.fitHeight):
            return useContentHeightForPercentages
        case .fit(.wrapContent):
            return true
        default:
            return defaultHeight != .fitHeight || useContentHeightForPercentages
        }
    }

    private var contentWidthOfferFollowsContent: Bool {
        switch dimension?.width {
        case .fixed:
            return false
        case .percentage where parentWidth != nil && !useContentWidthForPercentages:
            return false
        default:
            break
        }
        // `EqualStretchModifier` fixes a stretching column to its ideal width, so it offers none.
        if isContainer && container?.alignItems == .stretch && containerType != .row {
            return true
        }
        return widthOfferFollowsContent
    }

    func body(content: Content) -> some View {
        let renderedOffset = getOffset()
        let resolvesOwnPercentageWidth = PercentageWidthModifier(
            width: useContentWidthForPercentages ? nil : parentWidth,
            percentage: dimension?.width,
            horizontalAxisAlignment: horizontalAlignmentProperty.getAlignment(),
            margin: getMargin()
        ).frameWidth != nil

        content
            .onPreferenceChange(ResolvedPercentageWidthKey.self) { hasPercentageWidthSubtree = $0 }
            // Wrapping columns need content-height children to avoid a sizing feedback loop.
            .environment(\.useContentHeightForPercentages, usesContentHeightForPercentages)
            .environment(\.visibilityFrameReportDepth, max(0, visibilityFrameReportDepth - 1))
            // Ordinary layout components reset this for their content. The three transparent forwarding
            // containers pass it on instead, until a wrapper whose width is set from outside stops it.
            .environment(\.useContentWidthForPercentages, false)
            .environment(\.widthOfferFollowsContent, contentWidthOfferFollowsContent)
            .padding(frame: getPadding())
            // HAS TO BE APPLIED BEFORE BACKGROUND
            .frame(dimension: dimension,
                   weight: flex?.weight,
                   parent: parent,
                   defaultWidth: defaultWidth,
                   parentWidth: parentWidth,
                   useContentWidthForPercentages: useContentWidthForPercentages,
                   hasPercentageWidthSubtree: hasPercentageWidthSubtree,
                   defaultHeight: defaultHeight,
                   parentHeight: parentHeight,
                   useContentHeightForPercentages: useContentHeightForPercentages,
                   horizontalAxisAlignment: horizontalAlignmentProperty.getAlignment(),
                   verticalAxisAlignment: verticalAlignmentProperty.getAlignment(),
                   alignSelf: flex?.alignSelf,
                   parentOverride: parentOverride,
                   margin: getMargin())
            .background(backgroundStyle: background, imageLoader: imageLoader)
            .clipToBounds(clipsToBounds, borderRadius: border?.borderRadius)
            .border(
                borderRadius: border?.borderRadius,
                borderColor: border?.borderColor,
                borderWidth: border?.borderWidth,
                borderStyle: border?.borderStyle
            )
            .ifLet(container?.overflow) { $0.overflow(overflow: $1) }
            .ifLet(container?.blur) { $0.blur(blur: $1) }
            .shadow(
                backgroundColor: parentOverride?.parentBackgroundStyle?.backgroundColor,
                borderRadius: border?.borderRadius,
                xOffset: container?.shadow?.offsetX,
                yOffset: container?.shadow?.offsetY,
                shadowColor: container?.shadow?.color,
                blurRadius: container?.shadow?.blurRadius,
                isContainer: isContainer
            )
            .opacity(Double(container?.opacity ?? 1))
            .reportRenderedVisibilityFrameIfNeeded(visibilityFrameReportDepth > 0 && renderedOffset != .zeroOffset)
            .offset(offset: renderedOffset)
            .ifLet(dimension?.rotateZ) { $0.rotate(rotateZ: $1) }
            // HAS TO BE APPLIED AFTER BACKGROUND BUT BEFORE MARGIN
            .alignSelf(
                alignSelf: flex?.alignSelf,
                parent: parent,
                parentHeight: parentHeight,
                parentWidth: parentWidth,
                parentVerticalAlignment: parentOverride?.parentVerticalAlignment,
                parentHorizontalAlignment: parentOverride?.parentHorizontalAlignment,
                rowAlignmentOverride: verticalAlignmentOverride,
                columnAlignmentOverride: horizontalAlignmentOverride,
                expandsToContainerOnSelfAlign: expandsToContainerOnSelfAlign,
                applyAlignSelf: applyAlignSelf
            )
            .equalStretch(containerType: containerType,
                          isContainer: isContainer,
                          stretchChildren: container?.alignItems == .stretch,
                          breakpointIndex: $frameChangeIndex)
            .margin(spacing: spacing,
                    applyMargin: applyMargin)
            .transformPreference(ResolvedPercentageWidthKey.self) { value in
                if case .fixed = dimension?.width {
                    value = false
                } else {
                    value = value || resolvesOwnPercentageWidth
                }
            }
    }
}

@available(iOS 15, *)
internal extension View {
    func applyLayoutModifier(
        verticalAlignmentProperty: VerticalAlignmentProperty,
        horizontalAlignmentProperty: HorizontalAlignmentProperty,
        spacing: SpacingStylingProperties?,
        dimension: DimensionStylingProperties?,
        flex: FlexChildStylingProperties?,
        border: BorderStylingProperties?,
        background: BackgroundStylingProperties?,
        container: CommonContainerStylingProperties? = nil,
        parent: ComponentParentType,
        parentWidth: Binding<CGFloat?>,
        parentHeight: Binding<CGFloat?>,
        parentOverride: ComponentParentOverride?,
        verticalAlignmentOverride: VerticalAlignment? = nil,
        horizontalAlignmentOverride: HorizontalAlignment? = nil,
        defaultHeight: HeightFitProperty,
        defaultWidth: WidthFitProperty,
        expandsToContainerOnSelfAlign: Bool = false,
        isContainer: Bool = false,
        containerType: ComponentParentType = .column,
        applyAlignSelf: Bool = true,
        applyMargin: Bool = true,
        frameChangeIndex: Binding<Int> = .constant(0),
        clipsToBounds: Bool = false,
        imageLoader: RoktUXImageLoader?
    ) -> some View {
        modifier(LayoutSchemaModifier(
            verticalAlignmentProperty: verticalAlignmentProperty,
            horizontalAlignmentProperty: horizontalAlignmentProperty,
            spacing: spacing,
            dimension: dimension,
            flex: flex,
            border: border,
            background: background,
            container: container,
            parent: parent,
            parentWidth: parentWidth,
            parentHeight: parentHeight,
            parentOverride: parentOverride,
            verticalAlignmentOverride: verticalAlignmentOverride,
            horizontalAlignmentOverride: horizontalAlignmentOverride,
            defaultHeight: defaultHeight,
            defaultWidth: defaultWidth,
            expandsToContainerOnSelfAlign: expandsToContainerOnSelfAlign,
            isContainer: isContainer,
            containerType: containerType,
            applyAlignSelf: applyAlignSelf,
            applyMargin: applyMargin,
            frameChangeIndex: frameChangeIndex,
            clipsToBounds: clipsToBounds,
            imageLoader: imageLoader
        ))
    }
}
