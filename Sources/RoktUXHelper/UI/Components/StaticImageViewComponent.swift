import SwiftUI
import Combine
import DcuiSchema

@available(iOS 15, *)
struct StaticImageViewComponent: View {
    @SwiftUI.Environment(\.colorScheme) var colorScheme

    private var style: BaseStyles? {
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
    @State var breakpointIndex = 0

    var dimensionStyle: DimensionStylingProperties? { style?.dimension }
    var flexStyle: FlexChildStylingProperties? { style?.flexChild }
    var borderStyle: BorderStylingProperties? { style?.border }
    var spacingStyle: SpacingStylingProperties? { style?.spacing }
    var backgroundStyle: BackgroundStylingProperties? { style?.background }
    var imageScale: ImageRenderScale { style?.image?.scale?.asImageRenderScale ?? .fit }
    var defaultWidth: WidthFitProperty { imageScale == .fit ? .wrapContent : .fitWidth }
    var clipsToBounds: Bool { imageScale != .fit || (borderStyle?.borderRadius ?? 0) > 0 }

    let config: ComponentConfig
    let model: StaticImageViewModel

    @Binding var parentWidth: CGFloat?
    @Binding var parentHeight: CGFloat?
    @Binding var styleState: StyleState

    @State private var failedImageURL: String?

    private var activeImageURL: String {
        let url = toThemeUrl(model.url)
        return (colorScheme == .dark ? url?.dark : url?.light) ?? ""
    }

    let parentOverride: ComponentParentOverride?
    let expandsToContainerOnSelfAlign: Bool

    var verticalAlignment: VerticalAlignmentProperty {
        parentOverride?.parentVerticalAlignment?.asVerticalAlignmentProperty ?? .center
    }

    var horizontalAlignment: HorizontalAlignmentProperty {
        parentOverride?.parentHorizontalAlignment?.asHorizontalAlignmentProperty ?? .center
    }

    var body: some View {
        content.onChange(of: activeImageURL) { url in
            if failedImageURL != url { failedImageURL = nil }
        }
    }

    @ViewBuilder
    private var content: some View {
        if !activeImageURL.isEmpty && failedImageURL != activeImageURL {
            build()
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
                    defaultWidth: defaultWidth,
                    expandsToContainerOnSelfAlign: expandsToContainerOnSelfAlign,
                    clipsToBounds: clipsToBounds,
                    imageLoader: model.imageLoader
                )
                .onGlobalScreenWidthChange(globalScreenSize.width) { newSize in
                    DispatchQueue.main.async {
                        breakpointIndex = model.updateBreakpointIndex(for: newSize)
                    }
                }
        } else {
            EmptyView()
        }
    }

    func build() -> some View {
        let url = activeImageURL
        return AsyncImageView(
            imageUrl: toThemeUrl(model.url),
            scale: imageScale,
            alt: model.accessibilityHidden ? nil : model.alt,
            imageLoader: model.imageLoader,
            isImageValid: Binding(get: { failedImageURL != url }, set: { valid in
                if !valid { failedImageURL = url }
            })
        )
    }

    func toThemeUrl(_ url: StaticImageUrl?) -> ThemeUrl? {
        guard let url else { return nil}
        return ThemeUrl(light: url.light, dark: url.dark ?? url.light)
    }

}
