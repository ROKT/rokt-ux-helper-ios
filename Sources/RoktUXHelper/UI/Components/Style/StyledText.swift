import SwiftUI
import DcuiSchema

@available(iOS 15, *)
extension Text {
    /// Applies a layout's text styling the way `BasicText` does: baseline, decoration, letter spacing,
    /// line height, alignment, line limit and the scaled font. Colour is left to the caller.
    func styledText(_ text: TextStylingProperties?) -> some View {
        self
            .baselineOffset(text?.baselineOffset ?? 0)
            .underline(text?.textDecoration == .underline)
            .strikethrough(text?.textDecoration == .strikeThrough)
            .tracking(CGFloat(text?.letterSpacing ?? 0))
            .lineSpacing(text?.lineSpacing() ?? 0)
            .padding(.vertical, text?.lineHeightPadding() ?? 0)
            .multilineTextAlignment(text?.horizontalTextAlign?.asTextAlignment ?? .leading)
            .lineLimit(text?.lineLimit.map { Int($0) })
            // fixedSize required for consistent lineLimit behaviour
            .fixedSize(horizontal: false, vertical: true)
            .scaledFont(textStyle: text)
    }
}
