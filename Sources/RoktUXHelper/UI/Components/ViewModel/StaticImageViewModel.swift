import Foundation
import DcuiSchema

@available(iOS 15, *)
class StaticImageViewModel: Hashable, Identifiable, BaseStyleAdaptive {

    let id: UUID = UUID()

    let url: StaticImageUrl?
    let alt: String?
    /// Set by the layout for a decorative image, which screen readers then skip.
    let accessibilityHidden: Bool
    let stylingProperties: [BasicStateStylingBlock<BaseStyles>]?

    weak var layoutState: (any LayoutStateRepresenting)?

    var imageLoader: RoktUXImageLoader? {
        layoutState?.imageLoader
    }

    init(url: StaticImageUrl?,
         alt: String?,
         stylingProperties: [BasicStateStylingBlock<BaseStyles>]?,
         accessibilityHidden: Bool = false,
         layoutState: (any LayoutStateRepresenting)?) {
        self.url = url
        self.alt = alt
        self.accessibilityHidden = accessibilityHidden

        self.stylingProperties = stylingProperties
        self.layoutState = layoutState
    }
}
