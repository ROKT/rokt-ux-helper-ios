import Combine
import Foundation
import DcuiSchema

@available(iOS 15, *)
final class CatalogImageGalleryViewModel: ObservableObject, ScreenSizeAdaptive, Identifiable, Hashable {
    typealias Item = CatalogImageGalleryStyles

    let id: UUID = UUID()
    weak var layoutState: (any LayoutStateRepresenting)?
    weak var eventService: EventDiagnosticServicing?

    @Published var images: [DataImageViewModel] {
        didSet { clampSelectedIndex() }
    }

    @Published var selectedIndex: Int = 0

    let defaultStyle: [CatalogImageGalleryStyles]?
    let mainImageStyles: [BasicStateStylingBlock<CatalogImageGalleryStyles>]?
    let controlButtonStyles: [BasicStateStylingBlock<CatalogImageGalleryStyles>]?

    private let indicatorStyleBlocks: [BasicStateStylingBlock<BaseStyles>]?
    private let activeIndicatorStyleBlocks: [BasicStateStylingBlock<BaseStyles>]?
    private let seenIndicatorStyleBlocks: [BasicStateStylingBlock<BaseStyles>]?
    private let progressIndicatorContainerBlocks: [BasicStateStylingBlock<BaseStyles>]?

    let showIndicators: Bool
    let indicatorType: CatalogImageGalleryIndicatorType
    let counterIndicatorStyles: [BasicStateStylingBlock<CatalogImageGalleryCounterIndicatorStyles>]?
    /// Applies the counter's conditional style while its predicates hold.
    let counterTransition: GalleryCounterTransitionViewModel
    let backwardImage: CatalogImageGalleryThemedImageUrl?
    let forwardImage: CatalogImageGalleryThemedImageUrl?
    let a11yLabel: String?
    /// The item whose images this gallery shows; its interactions are reported against it.
    private let catalogItem: CatalogItem?

    var imageLoader: RoktUXImageLoader? {
        layoutState?.imageLoader
    }

    init(
        images: [DataImageViewModel],
        defaultStyle: [CatalogImageGalleryStyles]?,
        mainImageStyles: [BasicStateStylingBlock<CatalogImageGalleryStyles>]?,
        controlButtonStyles: [BasicStateStylingBlock<CatalogImageGalleryStyles>]?,
        indicatorStyle: [BasicStateStylingBlock<CatalogImageGalleryIndicatorStyles>]?,
        activeIndicatorStyle: [BasicStateStylingBlock<CatalogImageGalleryIndicatorStyles>]?,
        seenIndicatorStyle: [BasicStateStylingBlock<CatalogImageGalleryIndicatorStyles>]?,
        progressIndicatorContainer: [BasicStateStylingBlock<CatalogImageGalleryIndicatorStyles>]?,
        showIndicators: Bool,
        indicatorType: CatalogImageGalleryIndicatorType = .dots,
        counterIndicatorStyles: [BasicStateStylingBlock<CatalogImageGalleryCounterIndicatorStyles>]? = nil,
        counterTransition: CatalogImageGalleryCounterTransition? = nil,
        backwardImage: CatalogImageGalleryThemedImageUrl?,
        forwardImage: CatalogImageGalleryThemedImageUrl?,
        a11yLabel: String?,
        layoutState: (any LayoutStateRepresenting)?,
        eventService: EventDiagnosticServicing? = nil,
        globalBreakPoints: BreakPoint? = nil,
        offers: [OfferModel?] = [],
        catalogItemContext: CatalogItemContext? = nil,
        predicateOfferIndex: Int? = nil,
        catalogItem: CatalogItem? = nil
    ) {
        self.catalogItem = catalogItem
        self.layoutState = layoutState
        self.eventService = eventService
        self.images = images
        self.defaultStyle = defaultStyle
        self.mainImageStyles = mainImageStyles
        self.controlButtonStyles = controlButtonStyles
        self.indicatorStyleBlocks = indicatorStyle?.mapToBaseStyles(BaseStyles.init)
        self.activeIndicatorStyleBlocks = activeIndicatorStyle?.mapToBaseStyles(BaseStyles.init)
        self.seenIndicatorStyleBlocks = seenIndicatorStyle?.mapToBaseStyles(BaseStyles.init)
        self.progressIndicatorContainerBlocks = progressIndicatorContainer?.mapToBaseStyles(BaseStyles.init)
        self.showIndicators = showIndicators
        self.indicatorType = indicatorType
        self.counterIndicatorStyles = counterIndicatorStyles
        self.counterTransition = GalleryCounterTransitionViewModel(
            transition: counterTransition,
            layoutState: layoutState,
            globalBreakPoints: globalBreakPoints,
            offers: offers,
            catalogItemContext: catalogItemContext,
            predicateOfferIndex: predicateOfferIndex
        )
        self.backwardImage = backwardImage
        self.forwardImage = forwardImage
        self.a11yLabel = a11yLabel
        clampSelectedIndex()
    }

    // MARK: - Image Navigation

    var selectedImage: DataImageViewModel? {
        images[safe: selectedIndex]
    }

    var canGoBackward: Bool { selectedIndex > 0 }
    var canGoForward: Bool { selectedIndex < images.count - 1 }

    func selectImage(at index: Int) {
        guard images.indices.contains(index), index != selectedIndex else { return }
        selectedIndex = index
    }

    func goBackward() {
        guard canGoBackward else { return }
        selectImage(at: selectedIndex - 1)
    }

    func goForward() {
        guard canGoForward else { return }
        selectImage(at: selectedIndex + 1)
    }

    // MARK: - Indicator Styles

    func dotStyle(for index: Int, breakpointIndex: Int) -> BaseStyles? {
        let activeStyle = activeIndicatorStyleBlocks?[safe: breakpointIndex]?.default
        let seenStyle = seenIndicatorStyleBlocks?[safe: breakpointIndex]?.default
        let indicatorStyle = indicatorStyleBlocks?[safe: breakpointIndex]?.default

        if index == selectedIndex {
            return activeStyle
        } else if index < selectedIndex {
            return seenStyle ?? indicatorStyle
        } else {
            return indicatorStyle
        }
    }

    func dotViewModel(for index: Int, breakpointIndex: Int) -> RowViewModel {
        let style = dotStyle(for: index, breakpointIndex: breakpointIndex)

        let stylingProperties = style.map {
            [
                BasicStateStylingBlock(
                    default: $0,
                    pressed: nil,
                    hovered: nil,
                    focussed: nil,
                    disabled: nil
                )
            ]
        }

        return .build(stylingProperties: stylingProperties, layoutState: layoutState)
    }

    var showsDots: Bool {
        showIndicators && indicatorType != .counter && images.count > 1
    }

    func indicatorContainerViewModel(for breakpointIndex: Int) -> RowViewModel? {
        guard images.count > 1, let containerBlocks = progressIndicatorContainerBlocks else { return nil }
        let children = images.indices.map { index in
            LayoutSchemaViewModel.row(dotViewModel(for: index, breakpointIndex: breakpointIndex))
        }
        return .build(children: children, stylingProperties: containerBlocks, layoutState: layoutState)
    }

    // MARK: - Counter Indicator

    /// True when the gallery shows a "{current}/{total}" counter instead of dots. Like the dots, it
    /// needs more than one image to say anything.
    var showsCounter: Bool {
        showIndicators && indicatorType == .counter && images.count > 1
    }

    /// The visible counter label, for example "2/5".
    var counterText: String {
        "\(selectedIndex + 1)/\(images.count)"
    }

    /// What screen readers say for the counter, for example "Image 2 of 5".
    var counterAccessibilityLabel: String {
        let format = NSLocalizedString(
            Self.counterAccessibilityFormatKey,
            value: Self.counterAccessibilityFormat,
            comment: "VoiceOver label announcing the current image position in a gallery, e.g. Image 2 of 5"
        )
        return String.localizedStringWithFormat(format, selectedIndex + 1, images.count)
    }

    static let counterAccessibilityFormatKey = "rokt.ux.gallery.counter.accessibility_label"
    static let counterAccessibilityFormat = "Image %1$d of %2$d"

    func counterStyle(
        for breakpointIndex: Int,
        styleState: StyleState = .default
    ) -> CatalogImageGalleryCounterIndicatorStyles? {
        guard let block = counterIndicatorStyles?[safe: breakpointIndex] else { return nil }
        switch styleState {
        case .hovered:
            return block.hovered ?? block.default
        case .pressed:
            return block.pressed ?? block.default
        case .disabled:
            return block.disabled ?? block.default
        case .default:
            return block.default
        }
    }

    /// The counter's breakpoint for a screen width. The counter has its own list of styles, which can be
    /// shorter or longer than the gallery's, so it is not tied to the gallery's breakpoint: the last
    /// style it defines carries on to wider screens, and styles past the gallery's own count still apply.
    func counterBreakpointIndex(for width: CGFloat?) -> Int {
        let index = min(
            layoutState?.getGlobalBreakpointIndex(width) ?? 0,
            (counterIndicatorStyles?.count ?? 1) - 1
        )
        return max(index, 0)
    }

    /// Black at 60%. White text on it over a white image is about 5.7:1, above the 4.5:1 that
    /// WCAG 1.4.3 asks of text; 50% would be about 4:1.
    static let defaultCounterBackgroundColor = "#99000000"
    static let defaultCounterTextColor = "#FFFFFF"
    static let defaultCounterFontSize: Float = 12

    /// The counter's style with defaults filled in for anything the layout leaves out: white 12pt
    /// text on a translucent black pill with rounded corners, inset from the image's corner.
    func resolvedCounterStyle(
        for breakpointIndex: Int,
        styleState: StyleState = .default,
        applyingTransition: Bool = false
    ) -> CatalogImageGalleryCounterIndicatorStyles {
        let authored = counterStyle(for: breakpointIndex, styleState: styleState)
        let style = applyingTransition
            ? CatalogImageGalleryCounterIndicatorStyles.union(authored, diff: counterTransition.transition?.style)
            : authored
        let text = style?.text
        let background = style?.background
        let border = style?.border
        let spacing = style?.spacing
        return CatalogImageGalleryCounterIndicatorStyles(
            container: style?.container,
            background: BackgroundStylingProperties(
                backgroundColor: background?.backgroundColor
                    ?? ThemeColor(light: Self.defaultCounterBackgroundColor, dark: nil),
                backgroundImage: background?.backgroundImage
            ),
            border: BorderStylingProperties(
                borderRadius: border?.borderRadius ?? 4,
                borderColor: border?.borderColor,
                borderWidth: border?.borderWidth,
                borderStyle: border?.borderStyle
            ),
            dimension: style?.dimension,
            spacing: SpacingStylingProperties(
                padding: spacing?.padding ?? "4 8",
                margin: spacing?.margin ?? "8",
                offset: spacing?.offset
            ),
            text: TextStylingProperties(
                textColor: text?.textColor ?? ThemeColor(light: Self.defaultCounterTextColor, dark: nil),
                fontSize: text?.fontSize ?? Self.defaultCounterFontSize,
                fontFamily: text?.fontFamily,
                fontWeight: text?.fontWeight,
                lineHeight: text?.lineHeight,
                horizontalTextAlign: text?.horizontalTextAlign,
                baselineTextAlign: text?.baselineTextAlign,
                fontStyle: text?.fontStyle,
                textTransform: text?.textTransform,
                letterSpacing: text?.letterSpacing,
                textDecoration: text?.textDecoration,
                lineLimit: text?.lineLimit
            )
        )
    }

    func indicatorAlignSelf(for breakpointIndex: Int) -> FlexAlignment? {
        progressIndicatorContainerBlocks?[safe: breakpointIndex]?.default.flexChild?.alignSelf
    }

    // MARK: - Event Tracking

    func handleNavButtonBackward() {
        sendScrollEvent(direction: .left, isSwipe: false)
    }

    func handleNavButtonForward() {
        sendScrollEvent(direction: .right, isSwipe: false)
    }

    func handleSwipeForward() {
        sendScrollEvent(direction: .right, isSwipe: true)
    }

    func handleSwipeBackward() {
        sendScrollEvent(direction: .left, isSwipe: true)
    }

    func handleIndicatorTap() {
        guard let catalogItem = activeCatalogItem else { return }
        eventService?.cartItemUserInteraction(
            catalogItem: catalogItem,
            action: .ThumbnailClick,
            context: .CatalogImageGallery
        )
    }

    private var activeCatalogItem: CatalogItem? {
        catalogItem ?? layoutState?.items[LayoutState.activeCatalogItemKey] as? CatalogItem
    }

    private func sendScrollEvent(direction: ScrollDirection, isSwipe: Bool) {
        guard let catalogItem = activeCatalogItem else { return }
        let action: UserInteraction = switch (isSwipe, direction) {
        case (true, .left): .MainImageSwipeLeft
        case (true, .right): .MainImageSwipeRight
        case (false, .left): .MainImageScrollIconLeftClick
        case (false, .right): .MainImageScrollIconRightClick
        }
        eventService?.cartItemUserInteraction(
            catalogItem: catalogItem,
            action: action,
            context: .CatalogImageGallery
        )
    }

    private enum ScrollDirection {
        case left, right
    }

    // MARK: - Hashable

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    static func == (lhs: CatalogImageGalleryViewModel, rhs: CatalogImageGalleryViewModel) -> Bool {
        lhs.id == rhs.id
    }

    private func clampSelectedIndex() {
        if images.isEmpty {
            selectedIndex = 0
            return
        }
        if selectedIndex > images.count - 1 {
            selectedIndex = images.count - 1
        }
    }
}

@available(iOS 15, *)
extension RowViewModel {
    static func build(
        children: [LayoutSchemaViewModel]? = nil,
        stylingProperties: [BasicStateStylingBlock<BaseStyles>]? = nil,
        animatableStyle: AnimationStyle? = nil,
        accessibilityGrouped: Bool = false,
        layoutState: (any LayoutStateRepresenting)? = nil,
        predicates: [WhenPredicate]? = nil,
        globalBreakPoints: BreakPoint? = nil,
        offers: [OfferModel?] = []
    ) -> RowViewModel {
        RowViewModel(
            children: children,
            stylingProperties: stylingProperties,
            animatableStyle: animatableStyle,
            accessibilityGrouped: accessibilityGrouped,
            layoutState: layoutState,
            predicates: predicates,
            globalBreakPoints: globalBreakPoints,
            offers: offers
        )
    }
}
