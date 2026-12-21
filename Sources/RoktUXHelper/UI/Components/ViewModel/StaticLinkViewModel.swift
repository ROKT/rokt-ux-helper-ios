import Foundation
import DcuiSchema

@available(iOS 15, *)
class StaticLinkViewModel: Identifiable, Hashable, ScreenSizeAdaptive {

    private let src: String
    private let open: LinkOpenTarget
    private weak var eventService: EventDiagnosticServicing?
    private(set) var children: [LayoutSchemaViewModel]?
    let id: UUID = UUID()
    let accessibilityLabel: String?
    private let accessibilityLabelExpansion: BNFPlacementTextBudget.Field?
    let defaultStyle: [StaticLinkStyles]?
    let pressedStyle: [StaticLinkStyles]?
    let hoveredStyle: [StaticLinkStyles]?
    let disabledStyle: [StaticLinkStyles]?
    weak var layoutState: (any LayoutStateRepresenting)?
    var imageLoader: RoktUXImageLoader? {
        layoutState?.imageLoader
    }

    init(children: [LayoutSchemaViewModel]?,
         src: String,
         open: LinkOpenTarget,
         defaultStyle: [StaticLinkStyles]?,
         pressedStyle: [StaticLinkStyles]?,
         hoveredStyle: [StaticLinkStyles]?,
         disabledStyle: [StaticLinkStyles]?,
         layoutState: (any LayoutStateRepresenting)?,
         eventService: EventDiagnosticServicing?,
         accessibilityLabel: String? = nil,
         accessibilityLabelExpansion: BNFPlacementTextBudget.Field? = nil) {
        self.children = children
        self.src = src
        self.accessibilityLabel = accessibilityLabel
        self.accessibilityLabelExpansion = accessibilityLabelExpansion
        self.open = open
        self.defaultStyle = defaultStyle
        self.pressedStyle = pressedStyle
        self.hoveredStyle = hoveredStyle
        self.disabledStyle = disabledStyle
        self.layoutState = layoutState
        self.eventService = eventService
    }

    func handleLink() {
        guard let url = URL(string: src) else {
            eventService?.sendDiagnostics(message: kUrlErrorCode,
                                          callStack: src)
            return
        }
        guard let openType = RoktUXOpenURLType(url: url, linkOpenTarget: open) else {
            eventService?.sendDiagnostics(message: kUrlErrorCode,
                                          callStack: RoktUXOpenURLType.unsupportedURLDiagnosticMessage)
            return
        }
        eventService?.openURL(url: url, type: openType, completionHandler: {})
    }
}
