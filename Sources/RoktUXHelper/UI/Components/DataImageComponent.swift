import SwiftUI
import Combine
import DcuiSchema

@available(iOS 15, *)
struct DataImageViewComponent: View {
    @SwiftUI.Environment(\.colorScheme) var colorScheme

    private var style: DataImageStyles? {
        switch styleState {
        case .hovered:
            return model.hoveredStyle?.count ?? -1 > breakpointIndex ? model.hoveredStyle?[breakpointIndex] : nil
        case .pressed:
            return model.pressedStyle?.count ?? -1 > breakpointIndex ? model.pressedStyle?[breakpointIndex] : nil
        case .disabled:
            return model.disabledStyle?.count ?? -1 > breakpointIndex ? model.disabledStyle?[breakpointIndex] : nil
        default:
            return model.defaultStyle?.count ?? -1 > breakpointIndex ? model.defaultStyle?[breakpointIndex] : nil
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
    let model: DataImageViewModel

    @Binding var parentWidth: CGFloat?
    @Binding var parentHeight: CGFloat?
    @Binding var styleState: StyleState

    @State private var failedImageURL: String?

    private var activeImageURL: String {
        (colorScheme == .dark ? model.image?.dark : model.image?.light) ?? ""
    }

    let parentOverride: ComponentParentOverride?

    let expandsToContainerOnSelfAlign: Bool
    var defersInlineBase64Decode: Bool = false
    var deferredPlaceholderSize: CGSize?
    var resolvesDeferredSizingWhenHeaderMissing: Bool = false
    var onBase64DecodedSize: ((CGSize) -> Void)?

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
        if activeImageURL.isEmpty || failedImageURL == activeImageURL {
            EmptyView()
        } else {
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

        }
    }

    func build() -> some View {
        let url = activeImageURL
        return AsyncImageView(
            imageUrl: ThemeUrl(light: model.image?.light ?? "", dark: model.image?.dark ?? ""),
            scale: imageScale,
            alt: model.accessibilityHidden ? nil : model.image?.accessibilityAltText,
            imageLoader: model.imageLoader,
            isImageValid: Binding(get: { failedImageURL != url }, set: { valid in
                if !valid { failedImageURL = url }
            }),
            defersInlineBase64Decode: defersInlineBase64Decode,
            deferredPlaceholderSize: deferredPlaceholderSize,
            resolvesDeferredSizingWhenHeaderMissing: resolvesDeferredSizingWhenHeaderMissing,
            onBase64DecodedSize: onBase64DecodedSize
        )
    }
}
