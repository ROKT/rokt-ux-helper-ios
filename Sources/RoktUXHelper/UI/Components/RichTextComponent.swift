import SwiftUI
import DcuiSchema

@available(iOS 15, *)
struct RichTextComponent: View {
    @SwiftUI.Environment(\.colorScheme) var colorScheme
    @SwiftUI.Environment(\.sizeCategory) var sizeCategory

    var style: RichTextStyle? {
        guard let styles = model.defaultStyle, !styles.isEmpty else { return nil }
        let index = min(breakpointIndex, styles.count - 1)
        return index >= 0 ? styles[index] : nil
    }

    var dimensionStyle: DimensionStylingProperties? { style?.dimension }
    var flexStyle: FlexChildStylingProperties? { style?.flexChild }
    var spacingStyle: SpacingStylingProperties? { style?.spacing }
    var backgroundStyle: BackgroundStylingProperties? { style?.background }
    var linkStyle: InlineTextStylingProperties? {
        model.linkStyle?.count ?? -1 > breakpointLinkIndex ? model.linkStyle?[breakpointLinkIndex].text : nil
    }

    @EnvironmentObject var globalScreenSize: GlobalScreenSize
    @State var breakpointIndex: Int = 0
    @State var breakpointLinkIndex: Int = 0

    var lineLimit: Int? {
        guard let lineLimit = style?.text?.lineLimit else { return nil }
        return Int(lineLimit)
    }

    var lineHeight: CGFloat { style?.text?.lineSpacing() ?? 0 }

    var lineHeightPadding: CGFloat { style?.text?.lineHeightPadding() ?? 0 }

    let config: ComponentConfig
    @ObservedObject var model: RichTextViewModel

    @Binding var parentWidth: CGFloat?
    @Binding var parentHeight: CGFloat?

    let parentOverride: ComponentParentOverride?

    // for indicator styling
    let borderStyle: BorderStylingProperties?

    @State private var hasValidated = false

    var textView: Text? {
        let attributed = model.attributedString
        guard attributed.length > 0 else {
            let fallback = model.stateReplacedText
            return fallback.isEmpty ? nil : Text(fallback)
        }
        guard model.hasDisplayText else { return nil }
        let source = attributed.string
        let needsStateReplacement = source.contains(BNFSeparator.startDelimiter.rawValue) ||
            source.contains(BNFSeparator.endDelimiter.rawValue)
        let display = needsStateReplacement ? model.stateReplacedAttributedString : attributed
        return display.length == 0 ? nil : Text(AttributedString(display))
    }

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

    init(
        config: ComponentConfig,
        model: RichTextViewModel,
        parentWidth: Binding<CGFloat?>,
        parentHeight: Binding<CGFloat?>,
        parentOverride: ComponentParentOverride?,
        borderStyle: BorderStylingProperties?
    ) {
        self.config = config
        self.model = model

        _parentWidth = parentWidth
        _parentHeight = parentHeight

        self.parentOverride = parentOverride
        self.borderStyle = borderStyle
    }

    var body: some View {
        // Keep the environment modifiers without adding an empty child to the parent stack.
        Group {
            if let text = textView {
                build(text)
                    .applyLayoutModifier(
                        verticalAlignmentProperty: verticalAlignment,
                        horizontalAlignmentProperty: horizontalAlignment,
                        spacing: spacingStyle,
                        dimension: dimensionStyle,
                        flex: flexStyle,
                        border: borderStyle ?? nil,
                        background: backgroundStyle,
                        parent: config.parent,
                        parentWidth: $parentWidth,
                        parentHeight: $parentHeight,
                        parentOverride: parentOverride,
                        defaultHeight: .wrapContent,
                        defaultWidth: .wrapContent,
                        imageLoader: model.imageLoader
                    )
                    .onAppear { model.onAppear(textStyle: style) }
            }
        }
        .onGlobalScreenWidthChange(globalScreenSize.width) { newSize in
            DispatchQueue.main.async {
                breakpointIndex = model.updateBreakpointIndex(for: newSize)
                breakpointLinkIndex = model.updateBreakpointLinkIndex(for: newSize)
                model.breakpointIndex = breakpointIndex
                model.breakpointLinkIndex = breakpointLinkIndex
                model.refreshAttributedString()
            }
        }
        .onChange(of: colorScheme) { newSchema in
            model.updateAttributedString(newSchema)
        }
        .onChange(of: sizeCategory) { _ in
            model.updateAttributedString(colorScheme)
        }
        .onChange(of: style?.text) { _ in
            model.validateFont(textStyle: style?.text)
        }
        .onChange(of: model.styleVersion) { _ in
            breakpointIndex = model.updateBreakpointIndex(for: globalScreenSize.width)
            model.breakpointIndex = breakpointIndex
        }
        .onChange(of: model.currentIndex.wrappedValue) { newIndex in
            model.refreshPlainTextIfNeeded(currentIndex: newIndex)
        }
        .onChange(of: model.totalPages) { _ in
            model.refreshPlainTextIfNeeded()
        }
        .onAppear {
            model.refreshPlainTextIfNeeded()
            // An offer revealed later still needs the live SwiftUI color scheme.
            model.updateAttributedString(colorScheme)
        }
    }

    private func build(_ text: Text) -> some View {
        text
            .baselineOffset(style?.text?.baselineOffset ?? 0)
            .underline(style?.text?.textDecoration == .underline)
            .strikethrough(style?.text?.textDecoration == .strikeThrough)
            .tracking(CGFloat(style?.text?.letterSpacing ?? 0))
            .lineSpacing(lineHeight)
            .padding(.vertical, lineHeightPadding)
            .multilineTextAlignment(style?.text?.horizontalTextAlign?.asTextAlignment ?? .leading)
            .lineLimit(lineLimit)
            // fixedSize required for consistent lineLimit behaviour
            .fixedSize(horizontal: false, vertical: true)
            .scaledFont(textStyle: style?.text)
            .tint(Color(hex: style?.text?.textColor?.getAdaptiveColor(colorScheme)))
            .environment(\.openURL, Self.linkAction(for: model))
    }

    static func linkAction(for model: RichTextViewModel) -> OpenURLAction {
        OpenURLAction { url in
            model.dispatchLink(url) ? .handled : .discarded
        }
    }
}
