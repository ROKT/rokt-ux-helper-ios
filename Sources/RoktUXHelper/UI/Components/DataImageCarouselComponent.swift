import SwiftUI
import Combine
import DcuiSchema

@available(iOS 15, *)
struct HSPageView<Content: View>: View {
    @Binding var page: Int
    let content: Content

    init(page: Binding<Int>, @ViewBuilder content: () -> Content) {
        self._page = page
        self.content = content()
    }

    var body: some View {
        GeometryReader { geo in
            _VariadicView.Tree(HSStackPager(width: geo.size.width, page: page), content: { content })
        }
    }

    struct HSStackPager: _VariadicView_UnaryViewRoot {
        let width: CGFloat
        let page: Int
        func body(children: _VariadicView.Children) -> some View {
            HStack(spacing: 0) {
                ForEach(Array(children.enumerated()), id: \.offset) { _, child in
                    child.frame(width: width)
                }
            }
            .offset(x: -CGFloat(page) * width)
        }
    }
}

private struct IsCarouselOfferVisibleKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var isCarouselOfferVisible: Bool {
        get { self[IsCarouselOfferVisibleKey.self] }
        set { self[IsCarouselOfferVisibleKey.self] = newValue }
    }
}

@available(iOS 15, *)
struct DataImageCarouselComponent: View {
    @SwiftUI.Environment(\.colorScheme) var colorScheme
    @SwiftUI.Environment(\.isCarouselOfferVisible) private var isCarouselOfferVisible

    private var style: DataImageCarouselStyles? {
        switch styleState {
        case .hovered:
            model.stylingProperties?[safe: breakpointIndex]?.hovered
        case .pressed:
            model.stylingProperties?[safe: breakpointIndex]?.pressed
        case .disabled:
            model.stylingProperties?[safe: breakpointIndex]?.disabled
        default:
            model.defaultStyle?[safe: breakpointIndex]
        }
    }

    @EnvironmentObject var globalScreenSize: GlobalScreenSize
    @State var breakpointIndex = 0

    var dimensionStyle: DimensionStylingProperties? { style?.dimension }
    var flexStyle: FlexChildStylingProperties? { style?.flexChild }
    var borderStyle: BorderStylingProperties? { style?.border }
    var spacingStyle: SpacingStylingProperties? { style?.spacing }
    var backgroundStyle: BackgroundStylingProperties? { style?.background }
    var containerStyle: ContainerStylingProperties? { style?.container }

    let config: ComponentConfig
    let model: DataImageCarouselViewModel

    @Binding var parentWidth: CGFloat?
    @Binding var parentHeight: CGFloat?
    @Binding var styleState: StyleState
    @Binding var customStateMap: RoktUXCustomStateMap?

    init(
        config: ComponentConfig,
        model: DataImageCarouselViewModel,
        parentWidth: Binding<CGFloat?>,
        parentHeight: Binding<CGFloat?>,
        styleState: Binding<StyleState>,
        parentOverride: ComponentParentOverride?
    ) {
        self.config = config
        self.model = model
        self._parentWidth = parentWidth
        self._parentHeight = parentHeight
        self._styleState = styleState
        self.parentOverride = parentOverride

        _customStateMap = model.layoutState?
            .items[LayoutState.customStateMap] as? Binding<RoktUXCustomStateMap?> ?? .constant(nil)
    }

    let parentOverride: ComponentParentOverride?

    // Carousel specific states
    @State private var currentImage = 0
    @State private var previousFadeImage: Int?
    @State private var page = 0
    @State private var isAutoScrolling = true
    @State private var availableWidth: CGFloat?
    @State private var availableHeight: CGFloat?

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

    var body: some View {

        if !model.images.isEmpty {
            ZStack(
                alignment: .init(
                    horizontal: horizontalAlignment.getHorizontalAlignment(),
                    vertical: verticalAlignment.getVerticalAlignment()
                )
            ) {
                switch model.transition {
                case let .slideInOut(duration):
                    let activeIndices = activeSlidePageIndices
                    imageView(for: model.images[0]).opacity(0.0)
                    HSPageView(page: $page) {
                        ForEach(0..<model.images.count, id: \.self) { index in
                            imageView(
                                for: model.images[index],
                                defersInlineBase64Decode: !activeIndices.contains(index)
                            )
                            .tag(index)
                        }
                        imageView(
                            for: model.images[0],
                            defersInlineBase64Decode: !activeIndices.contains(model.images.count)
                        )
                        .tag(model.images.count)
                    }
                    .disabled(true)
                    .tabViewStyle(PageTabViewStyle(indexDisplayMode: .never))
                    .onReceive(model.$pageIndex.dropFirst()) { pageIndex in
                        let suppressAnimation = model.suppressSlideAnimation
                        DispatchQueue.main.async {
                            if suppressAnimation && pageIndex == 0 {
                                page = 0
                                return
                            }
                            var realPageIndex = 0
                            if pageIndex == 0 {
                                realPageIndex = model.images.count
                            } else if pageIndex == 1 {
                                page = 0
                                realPageIndex = pageIndex
                            } else {
                                realPageIndex = pageIndex
                            }

                            withAnimation(.easeInOut(duration: duration/1000.0)) {
                                page = realPageIndex
                            }
                        }
                    }
                case let .fadeInOut(duration):
                    let activeIndices = activeFadeSlideIndices
                    ForEach(0..<model.images.count, id: \.self) { index in
                        imageView(
                            for: model.images[index],
                            defersInlineBase64Decode: !activeIndices.contains(index)
                        )
                        .opacity(index == currentImage ? 1 : 0)
                    }
                    .onReceive(model.$currentProgress.dropFirst()) { currentProgress in
                        let newPosition = max(currentProgress - 1, 0)
                        guard newPosition != currentImage, model.images.indices.contains(newPosition) else { return }
                        previousFadeImage = currentImage
                        withAnimation(.easeInOut(duration: duration/1000.0)) {
                            currentImage = newPosition
                        }
                    }
                }

                if let indicatorViewModel = model.indicatorViewModel, model.requiresIndicator(colorScheme) {
                    VStack(
                        alignment: .center, spacing: 0
                    ) {
                        Spacer()
                        ImageCarouselIndicator(
                            config: config,
                            model: indicatorViewModel,
                            styleState: $styleState,
                            parentWidth: $availableWidth,
                            parentHeight: $availableHeight,
                            parentOverride: parentOverride
                        )
                        .onReceive(model.$currentProgress.dropFirst()) { currentProgress in
                            let positionKey = CustomStateIdentifiable(position: config.position, key: .imageCarouselPosition)
                            customStateMap?[positionKey] = currentProgress
                            let key = CustomStateIdentifiable(position: config.position, key: .imageCarouselKey(key: model.key))
                            customStateMap?[key] = currentProgress
                            model.layoutState?.publishStateChange()
                        }
                    }
                }
            }
            .applyLayoutModifier(
                verticalAlignmentProperty: verticalAlignment,
                horizontalAlignmentProperty: horizontalAlignment,
                spacing: spacingStyle,
                dimension: dimensionStyle,
                flex: flexStyle,
                border: borderStyle,
                background: backgroundStyle,
                parent: config.parent,
                parentWidth: $parentWidth,
                parentHeight: $parentHeight,
                parentOverride: parentOverride,
                defaultHeight: .wrapContent,
                defaultWidth: .wrapContent,
                expandsToContainerOnSelfAlign: false,
                imageLoader: model.imageLoader
            )
            .onGlobalScreenWidthChange(globalScreenSize.width) { newSize in
                DispatchQueue.main.async {
                    breakpointIndex = model.updateBreakpointIndex(for: newSize)
                }
            }
            .readSize(spacing: spacingStyle) { size in
                availableWidth = size.width
                availableHeight = size.height
            }
            .onLoad {
                model.onAppear(isVisible: isCarouselOfferVisible)
            }
            .onChange(of: isCarouselOfferVisible) { visible in
                model.setOfferVisibility(visible)
            }
            .onDisappear {
                model.onDisappear()
            }
        } else {
            EmptyView()
        }
    }

    private var activeSlidePageIndices: Set<Int> {
        let count = model.images.count
        guard count > 3 else { return Set(0...count) }
        let current = min(max(page, 0), count)
        var indices: Set<Int> = [current]
        if current > 0 {
            indices.insert(current - 1)
        }
        if current < count {
            indices.insert(current + 1)
        }
        if current == count {
            indices.insert(0)
            indices.insert(1)
        }
        return indices
    }

    private var activeFadeSlideIndices: Set<Int> {
        let count = model.images.count
        guard count > 3 else { return Set(0..<count) }
        let active = min(max(currentImage, 0), count - 1)
        let next = (active + 1) % count
        var indices: Set<Int> = [active, next]
        if let previous = previousFadeImage, model.images.indices.contains(previous) {
            indices.insert(previous)
        }
        return indices
    }

    private func imageView(for image: CreativeImage, defersInlineBase64Decode: Bool = false) -> some View {
        AsyncImageView(
            imageUrl: ThemeUrl(light: image.light ?? "", dark: image.dark ?? ""),
            scale: .fit,
            alt: image.accessibilityAltText,
            imageLoader: model.imageLoader,
            isImageValid: .constant(true),
            defersInlineBase64Decode: defersInlineBase64Decode
        )
        .frame(maxWidth: .infinity)
        .aspectRatio(contentMode: .fit)
    }
}
