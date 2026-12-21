import SwiftUI
import DcuiSchema

/// The CarouselDistributionComponent is a container component that enables cycling through
/// offers in a carousel-like manner.
///
/// ## Usage Location
/// This component is designed for use in outer layouts.
@available(iOS 15, *)
struct CarouselDistributionComponent: View {
    @SwiftUI.Environment(\.colorScheme) var colorScheme

    var style: CarouselDistributionStyles? {
        return model.defaultStyle?.count ?? -1 > styleBreakpointIndex ? model.defaultStyle?[styleBreakpointIndex] : nil
    }

    @EnvironmentObject var globalScreenSize: GlobalScreenSize

    var containerStyle: ContainerStylingProperties? { style?.container }
    var dimensionStyle: DimensionStylingProperties? { style?.dimension }
    var flexStyle: FlexChildStylingProperties? { style?.flexChild }
    var borderStyle: BorderStylingProperties? { style?.border }
    var spacingStyle: SpacingStylingProperties? { style?.spacing }
    var backgroundStyle: BackgroundStylingProperties? { style?.background }

    let config: ComponentConfig

    @Binding var parentWidth: CGFloat?
    @Binding var parentHeight: CGFloat?
    @Binding var styleState: StyleState

    @GestureState private var offset: CGFloat = 0

    // states to track paging when we have multiple viewable items
    @ObservedObject var model: CarouselViewModel

    @State private var carouselHeightMap: [Int: CGFloat] = [:]
    @State private var maxHeight: CGFloat = 0

    @AccessibilityFocusState private var shouldFocusAccessibility: Bool

    var accessibilityAnnouncement: String {
        String(format: kPageAnnouncement,
               model.currentPage + 1,
               model.totalPages)
    }

    let parentOverride: ComponentParentOverride?

    var passableBackgroundStyle: BackgroundStylingProperties? {
        backgroundStyle ?? parentOverride?.parentBackgroundStyle
    }

    var styleBreakpointIndex: Int {
        let maxStyleIndex = (model.defaultStyle?.count ?? 1) - 1
        return max(min(model.breakpointIndex, maxStyleIndex), 0)
    }

    var peekThroughBreakpointIndex: Int {
        let maxPeekThroughIndex = (model.peekThroughSize.count) - 1
        return max(min(model.breakpointIndex, maxPeekThroughIndex), 0)
    }

    init(
        config: ComponentConfig,
        model: CarouselViewModel,
        parentWidth: Binding<CGFloat?>,
        parentHeight: Binding<CGFloat?>,
        styleState: Binding<StyleState>,
        parentOverride: ComponentParentOverride?
    ) {
        self.config = config
        _parentWidth = parentWidth
        _parentHeight = parentHeight
        _styleState = styleState

        self.parentOverride = parentOverride
        self.model = model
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

    var gap: CGFloat {
        CGFloat(containerStyle?.gap ?? 0)
    }

    var gapOffset: CGFloat {
        getGapOffset()
    }

    var body: some View {
        if model.totalPages > 0 {
            GeometryReader { containerProxy in
                let peekThrough = getPeekThrough(containerProxy.size.width)
                let pageWidth = getPageWidth(width: containerProxy.size.width,
                                             peekThrough: peekThrough)

                let offerWidth = getOfferWidth(pageWidth: pageWidth,
                                               totalOffers: model.totalOffers)

                let pageStride = getPageStride(pageWidth: pageWidth,
                                               offerWidth: offerWidth,
                                               totalOffers: model.totalOffers)

                let peekThroughOffset = getPeekThroughOffset(peekThrough: peekThrough,
                                                             totalPages: model.totalPages)

                let pageOffset = CGFloat(model.currentPage) * -pageStride
                let indexOffset = CGFloat(model.indexWithinPage) * -offerWidth

                let totalOffset = pageOffset + indexOffset + offset + peekThroughOffset + gapOffset
                let baseShift = (containerProxy.size.width - pageStride)/2 - peekThrough + totalOffset

                HStack(alignment: rowPerpendicularAxisAlignment(alignItems: containerStyle?.alignItems),
                       spacing: gap) {
                    ForEach(model.pages, id: \.self) { page in
                        HStack(alignment: rowPerpendicularAxisAlignment(alignItems: containerStyle?.alignItems),
                               spacing: gap) {
                            build(page: page,
                                  offerWidth: offerWidth,
                                  viewportWidth: containerProxy.size.width,
                                  baseShift: baseShift)
                        }
                        .offset(x: (containerProxy.size.width - pageStride)/2 - peekThrough)
                    }
                }
                .offset(x: totalOffset)
                .gesture(
                    DragGesture()
                        .updating($offset, body: { value, out, _ in
                            out = value.translation.width
                        })
                        .onEnded({ value in
                            let progress = -value.translation.width/offerWidth
                            // offerWidth is floored above zero, but a purely vertical drag still
                            // divides a ~zero horizontal translation by it, and Int(Double) traps
                            // on a non-finite value.
                            guard progress.isFinite else { return }
                            let roundProgress = Int(progress.rounded())

                            model.updateStatesOnDragEnded(roundProgress)
                        })
                )
                .clipped()
            }
            .applyLayoutModifier(verticalAlignmentProperty: verticalAlignment,
                                 horizontalAlignmentProperty: horizontalAlignment,
                                 spacing: spacingStyle,
                                 dimension: dimensionStyle,
                                 flex: flexStyle,
                                 border: borderStyle,
                                 background: backgroundStyle,
                                 parent: config.parent,
                                 parentWidth: $parentWidth,
                                 parentHeight: $parentHeight,
                                 parentOverride: nil,
                                 defaultHeight: .wrapContent,
                                 defaultWidth: .wrapContent,
                                 isContainer: true,
                                 containerType: .row,
                                 frameChangeIndex: $model.frameChangeIndex,
                                 imageLoader: model.imageLoader)
            .onLoad {
                model.setupLayoutState()
                setupLayoutState()
                shouldFocusAccessibility = true
            }
            .onChange(of: model.currentLeadingOfferIndex) { newValue in
                model.layoutState?.capturePluginViewState(offerIndex: newValue, dismiss: false)
                model.sendViewableImpressionEvents(currentLeadingOffer: newValue)
                shouldFocusAccessibility = true
            }
            .onChange(of: model.currentPage) { v in
                UIAccessibility.post(notification: .announcement, argument: accessibilityAnnouncement)
                currentPage = v
            }
            .onChange(of: model.customStateMap) { _ in
                model.layoutState?.publishStateChange()
                model.layoutState?.capturePluginViewState(offerIndex: nil, dismiss: false)
            }
            .onGlobalScreenWidthChange(globalScreenSize.width) { newSize in
                DispatchQueue.main.async {
                    model.globalScreenSizeUpdated(newSize)
                }
            }
            .animation(.linear, value: model.currentLeadingOfferIndex)
            // workaround to set dynamic height otherwise GeometryReader fills available space
            .frame(height: getContentHeight())
        }
    }

    @State var currentPage: Int = 0

    func setupLayoutState() {
        model.layoutState?.items[LayoutState.currentProgressKey] = $currentPage
    }

    func isOfferFrameVisible(
        index: Int,
        offerWidth: CGFloat,
        viewportWidth: CGFloat,
        baseShift: CGFloat
    ) -> Bool {
        guard viewportWidth > 0, offerWidth > 0 else { return true }
        let offerMinX = baseShift + CGFloat(index) * (offerWidth + gap)
        let offerMaxX = offerMinX + offerWidth
        return offerMaxX > 0 && offerMinX < viewportWidth
    }

    func build(page: [LayoutSchemaViewModel],
               offerWidth: CGFloat,
               viewportWidth: CGFloat = 0,
               baseShift: CGFloat = 0) -> some View {
        ForEach(page, id: \.self) { child in
            if let childIndex = model.children?.firstIndex(of: child) {
                let isVisible = isOfferFrameVisible(
                    index: childIndex,
                    offerWidth: offerWidth,
                    viewportWidth: viewportWidth,
                    baseShift: baseShift
                )
                LayoutSchemaComponent(config: config.updatePosition(childIndex),
                                      layout: child,
                                      parentWidth: $parentWidth,
                                      parentHeight: $carouselHeightMap[childIndex],
                                      styleState: $styleState)
                .environment(\.isCarouselOfferVisible, isVisible)
                .frame(width: offerWidth)
                .readSize { size in
                    let newHeight = size.height
                    if carouselHeightMap[childIndex] != newHeight {
                        carouselHeightMap[childIndex] = newHeight
                        // Update maxHeight only if it's different to prevent infinite loops
                        let newMaxHeight = carouselHeightMap.values.max() ?? 0
                        if abs(maxHeight - newMaxHeight) > 1.0 {
                            DispatchQueue.main.async {
                                maxHeight = newMaxHeight
                            }
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityFocused($shouldFocusAccessibility)
                .accessibilityLabel(accessibilityAnnouncement)
                .onBecomingViewed { visibilityInfo in
                    if visibilityInfo.isInViewAndCorrectSize {
                        model.sendCreativeViewedEvent(currentOffer: childIndex)
                    }
                }
                .onUserInteraction {
                    model.sendCreativeViewedEvent(currentOffer: childIndex)
                }
            }
        }
    }

    func getGapOffset() -> CGFloat {
        // This calculates the gap offset to add on each drag end
        guard model.currentLeadingOfferIndex != 0, gap != 0 else { return 0 }
        if model.currentPage == model.totalPages - 1 {
            return gap - gap * CGFloat(model.indexWithinPage)
        } else {
            return gap/2 - gap * CGFloat(model.indexWithinPage)
        }
    }

    func getPeekThrough(_ width: CGFloat) -> CGFloat {
        guard let breakPointPeekThrough = model.peekThroughSize[safe: peekThroughBreakpointIndex] else {
            return 0
        }

        // convert PeekThroughSize to actual width
        let rawPeekThrough: CGFloat
        switch breakPointPeekThrough {
        case .fixed(let peekthrough):
            rawPeekThrough = CGFloat(peekthrough)
        case .percentage(let percentage):
            rawPeekThrough = width * CGFloat(percentage/100)
        }

        // Keeps pageWidth (width - peekThrough * 2) from reaching zero for an ordinary
        // container width, regardless of a schema peek-through that is, or rounds up to, half
        // the container width or more. getOfferWidth's own floor is the backstop for the
        // remaining edge case: a container width small enough that this clamp alone can't keep
        // pageWidth meaningfully positive.
        guard rawPeekThrough.isFinite, width.isFinite else { return 0 }
        return max(0, min(rawPeekThrough, width/2 - 1))
    }

    func getPageWidth(width: CGFloat,
                      peekThrough: CGFloat) -> CGFloat {
        return width - peekThrough * 2
    }

    func getOfferWidth(pageWidth: CGFloat,
                       totalOffers: Int) -> CGFloat {
        let rawOfferWidth = model.viewableItems > 1 && totalOffers > 1
        ? pageWidth/CGFloat(model.viewableItems) - gap
            : pageWidth - gap
        // A schema gap at or above the per-item width would otherwise drive this to zero or
        // negative, which the drag gesture then divides by.
        guard rawOfferWidth.isFinite else { return Self.minimumOfferWidth }
        return max(Self.minimumOfferWidth, rawOfferWidth)
    }

    /// A floor, not a target: real offers are always wider than this. Only reached when a
    /// schema's gap/peek-through configuration would otherwise collapse the offer to zero or
    /// negative width, which the drag gesture divides by.
    private static let minimumOfferWidth: CGFloat = 1

    /// The page-to-page stride consistent with `offerWidth`. When `offerWidth` wasn't floored,
    /// this is `pageWidth` (the two formulas are the same relationship solved for different
    /// variables). When it was floored, the page's actual laid-out width is wider than
    /// `pageWidth` — reconstructing the stride from the floored `offerWidth` here keeps paging
    /// and rendering consistent instead of dragging by a stride narrower than what's on screen.
    func getPageStride(pageWidth: CGFloat,
                       offerWidth: CGFloat,
                       totalOffers: Int) -> CGFloat {
        let renderedWidth = model.viewableItems > 1 && totalOffers > 1
        ? CGFloat(model.viewableItems) * (offerWidth + gap)
            : offerWidth + gap
        return max(pageWidth, renderedWidth)
    }

    func getPeekThroughOffset(peekThrough: CGFloat,
                              totalPages: Int) -> CGFloat {
        // This calculates the offset we require to apply peek through logic:
        // 1. 1st offer has trailing peek through width=peekThrough*2
        // 2. Last offer has leading peek through width=peekThrough*2
        // 3. In-between offers have both leading and trailing peek through width=peekThrough
        if model.viewableItems > 1 {
            return model.currentLeadingOfferIndex == 0 ? 0 : (model.currentPage == totalPages - 1 ? peekThrough * 2 : peekThrough)
        } else {
            return model.currentPage == 0 ? 0 : (model.currentPage == totalPages - 1 ? peekThrough * 2 : peekThrough)
        }
    }

    private func getContentHeight() -> CGFloat {
        let modifier = MarginModifier(spacing: spacingStyle, applyMargin: false)
        let margin = modifier.getMargin()
        let padding = modifier.getPadding()
        return maxHeight + margin.top + margin.bottom + padding.top + padding.bottom
    }
}
