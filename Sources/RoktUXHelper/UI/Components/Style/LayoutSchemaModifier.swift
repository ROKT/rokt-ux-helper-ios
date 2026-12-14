import SwiftUI
import DcuiSchema

private struct ContentHeightForPercentagesKey: EnvironmentKey {
    static let defaultValue = false
}

/// Whether the enclosing container's height follows its content. Rows and overlapping stacks reset
/// `useContentHeightForPercentages` for their direct children, so children that stretch, fill or cap
/// themselves inside them read the container's own policy from here.
private struct ContainerHeightFollowsContentKey: EnvironmentKey {
    static let defaultValue = false
}

/// Whether the immediate parent is a vertical scroll view whose content stack is pinned to its
/// viewport (`scrollContentMinHeight != nil`), so direct column-weight children still fill the
/// viewport height while unpinned containers inside the scroll view follow content.
private struct ScrollContentPinsToViewportKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var useContentHeightForPercentages: Bool {
        get { self[ContentHeightForPercentagesKey.self] }
        set { self[ContentHeightForPercentagesKey.self] = newValue }
    }

    var containerHeightFollowsContent: Bool {
        get { self[ContainerHeightFollowsContentKey.self] }
        set { self[ContainerHeightFollowsContentKey.self] = newValue }
    }

    var scrollContentPinsToViewport: Bool {
        get { self[ScrollContentPinsToViewportKey.self] }
        set { self[ScrollContentPinsToViewportKey.self] = newValue }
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

/// Whether a component's own height is pinned or follows its content, so percentage-height
/// descendants know whether resolving against a measured height can feed back into it.
enum ContentHeightPolicy {
    static func fillsHeight(flex: FlexChildStylingProperties?,
                            parent: ComponentParentType,
                            parentOverride: ComponentParentOverride?) -> Bool {
        (parent == .column && (flex?.weight ?? 0) != 0)
            || (parent == .row && (flex?.alignSelf == .stretch || parentOverride?.stretchChildren == true))
    }

    static func fillsScrollViewportHeight(flex: FlexChildStylingProperties?,
                                          parent: ComponentParentType,
                                          scrollContentPinsToViewport: Bool) -> Bool {
        scrollContentPinsToViewport && parent == .column && (flex?.weight ?? 0) != 0
    }

    /// Whether the component's own frame height is pinned to a single length by a fixed height or
    /// equal `minHeight` and `maxHeight` bounds, taking fill modifiers into account.
    static func hasPinnedHeight(dimension: DimensionStylingProperties?,
                                flex: FlexChildStylingProperties?,
                                parent: ComponentParentType,
                                parentOverride: ComponentParentOverride?,
                                defaultHeight: HeightFitProperty) -> Bool {
        let fills = fillsHeight(flex: flex, parent: parent, parentOverride: parentOverride)
        if case .fixed(let value) = dimension?.height {
            if !fills {
                return true
            }
            if let maxHeight = dimension?.maxHeight, maxHeight <= value {
                return true
            }
            return false
        }
        guard let minHeight = dimension?.minHeight,
              let maxHeight = dimension?.maxHeight,
              minHeight == maxHeight else {
            return false
        }
        switch dimension?.height {
        case .fit(.fitHeight):
            return false
        case nil:
            return defaultHeight != .fitHeight
        default:
            // `.fit(.wrapContent)` and `.percentage` both apply `minHeight`/`maxHeight` in `HeightModifier`.
            return true
        }
    }

    /// Whether a container's own height follows its content (used by rows, stacks, and transparent
    /// forwarding containers that pass `containerHeightFollowsContent` to their children).
    static func containerFollowsContent(dimension: DimensionStylingProperties?,
                                        flex: FlexChildStylingProperties?,
                                        parent: ComponentParentType,
                                        parentOverride: ComponentParentOverride?,
                                        defaultHeight: HeightFitProperty = .wrapContent,
                                        fixesOwnHeight: Bool = false,
                                        scrollContentPinsToViewport: Bool = false,
                                        useContentHeightForPercentages: Bool,
                                        containerHeightFollowsContent: Bool) -> Bool {
        if hasPinnedHeight(dimension: dimension,
                           flex: flex,
                           parent: parent,
                           parentOverride: parentOverride,
                           defaultHeight: defaultHeight) {
            return false
        }
        if fillsHeight(flex: flex, parent: parent, parentOverride: parentOverride),
           fillsScrollViewportHeight(flex: flex,
                                     parent: parent,
                                     scrollContentPinsToViewport: scrollContentPinsToViewport) {
            return fixesOwnHeight || useContentHeightForPercentages
        }
        if case .percentage = dimension?.height, !useContentHeightForPercentages {
            return false
        }
        return fixesOwnHeight || containerHeightFollowsContent
    }
}

@available(iOS 15, *)
struct LayoutSchemaModifier: ViewModifier, SpacingStyleable {
    @SwiftUI.Environment(\.useContentHeightForPercentages) private var useContentHeightForPercentages
    @SwiftUI.Environment(\.containerHeightFollowsContent) private var containerHeightFollowsContent
    @SwiftUI.Environment(\.scrollContentPinsToViewport) private var scrollContentPinsToViewport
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
    let isScrollable: Bool
    let imageLoader: RoktUXImageLoader?

    private var usesContentHeightForPercentages: Bool {
        if ContentHeightPolicy.hasPinnedHeight(dimension: dimension,
                                               flex: flex,
                                               parent: parent,
                                               parentOverride: parentOverride,
                                               defaultHeight: defaultHeight) {
            return false
        }
        // A scrollable column capped by maxHeight (without fitHeight) bounds its viewport at that
        // cap and scrolls overflow, so percentage children resolve against the viewport without looping.
        if isScrollable, dimension?.maxHeight != nil, dimension?.height != .fit(.fitHeight) {
            return false
        }
        // A view that fills or caps itself inside a container whose height follows its content
        // also follows its content, so its percentage children must not feed its measured height.
        if ContentHeightPolicy.fillsHeight(flex: flex, parent: parent, parentOverride: parentOverride) {
            if ContentHeightPolicy.fillsScrollViewportHeight(flex: flex,
                                                             parent: parent,
                                                             scrollContentPinsToViewport: scrollContentPinsToViewport) {
                return useContentHeightForPercentages
            }
            if dimension?.maxHeight != nil {
                return containerHeightFollowsContent
            }
            return useContentHeightForPercentages || containerHeightFollowsContent
        }
        if dimension?.maxHeight != nil {
            // An authored cap bounds a non-scrolling view only when its container's height is set from outside.
            switch dimension?.height {
            case .fixed:
                return false
            case .percentage:
                return useContentHeightForPercentages
            default:
                return containerHeightFollowsContent
            }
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

    /// Whether this component's children receive a height proposal that follows content rather than
    /// an outside bound. Wrapping columns do not constrain the vertical proposal they pass through,
    /// so they forward the inherited value instead of forcing `true`.
    private var childrenContainerHeightFollowsContent: Bool {
        if ContentHeightPolicy.hasPinnedHeight(dimension: dimension,
                                               flex: flex,
                                               parent: parent,
                                               parentOverride: parentOverride,
                                               defaultHeight: defaultHeight) {
            return false
        }
        if isScrollable, dimension?.maxHeight != nil, dimension?.height != .fit(.fitHeight) {
            return false
        }
        if ContentHeightPolicy.fillsHeight(flex: flex, parent: parent, parentOverride: parentOverride) {
            if ContentHeightPolicy.fillsScrollViewportHeight(flex: flex,
                                                             parent: parent,
                                                             scrollContentPinsToViewport: scrollContentPinsToViewport) {
                return useContentHeightForPercentages
            }
            return containerHeightFollowsContent
        }
        if case .percentage = dimension?.height, !useContentHeightForPercentages {
            return false
        }
        return containerHeightFollowsContent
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
            .environment(\.containerHeightFollowsContent, childrenContainerHeightFollowsContent)
            .environment(\.scrollContentPinsToViewport, false)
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
        isScrollable: Bool = false,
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
            isScrollable: isScrollable,
            imageLoader: imageLoader
        ))
    }
}
