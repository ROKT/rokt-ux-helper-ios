import Foundation
import DcuiSchema

@available(iOS 15, *)
class CreativeResponseViewModel: Identifiable, Hashable, ScreenSizeAdaptive {
    let id: UUID = UUID()
    var children: [LayoutSchemaViewModel]?
    let responseKey: BNFNamespace.CreativeResponseKey
    let responseOptions: RoktUXResponseOption?
    let openLinks: LinkOpenTarget?
    weak var eventService: EventDiagnosticServicing?
    weak var layoutState: (any LayoutStateRepresenting)?
    var imageLoader: RoktUXImageLoader? {
        layoutState?.imageLoader
    }

    let defaultStyle: [CreativeResponseStyles]?
    let pressedStyle: [CreativeResponseStyles]?
    let hoveredStyle: [CreativeResponseStyles]?
    let disabledStyle: [CreativeResponseStyles]?

    init(children: [LayoutSchemaViewModel]?,
         responseKey: BNFNamespace.CreativeResponseKey,
         responseOptions: RoktUXResponseOption?,
         openLinks: LinkOpenTarget?,
         layoutState: (any LayoutStateRepresenting)?,
         eventService: EventDiagnosticServicing?,
         defaultStyle: [CreativeResponseStyles]?,
         pressedStyle: [CreativeResponseStyles]?,
         hoveredStyle: [CreativeResponseStyles]?,
         disabledStyle: [CreativeResponseStyles]?) {
        self.children = children
        self.responseKey = responseKey
        self.responseOptions = responseOptions
        self.defaultStyle = defaultStyle
        self.pressedStyle = pressedStyle
        self.hoveredStyle = hoveredStyle
        self.disabledStyle = disabledStyle
        self.openLinks = openLinks
        self.layoutState = layoutState
        self.eventService = eventService
    }

    func sendSignalResponseEvent() {
        guard let responseJWTToken = responseOptions?.responseJWTToken else { return }
        let destinationURL = clickDestinationURL()

        switch responseOptions?.signalType {
        case .signalGatedResponse:
            eventService?.sendGatedSignalResponseEvent(
                instanceGuid: responseOptions?.instanceGuid ?? "",
                jwtToken: responseJWTToken,
                isPositive: responseKey == .positive,
                destinationURL: destinationURL
            )
        case .signalResponse:
            eventService?.sendSignalResponseEvent(
                instanceGuid: responseOptions?.instanceGuid ?? "",
                jwtToken: responseJWTToken,
                isPositive: responseKey == .positive,
                destinationURL: destinationURL
            )
        default:
            break
        }
    }

    private func clickDestinationURL() -> String? {
        guard responseOptions?.action == .url,
              let url = responseOptions?.url,
              !url.isEmpty else { return nil }
        return url
    }

    func getOfferUrl() -> URL? {
        guard let urlString = responseOptions?.url,
              responseOptions?.action == .url,
              let url = URL(string: urlString) else { return nil }

        guard RoktUXOpenURLType.isAllowedURL(url) else {
            eventService?.sendDiagnostics(
                message: kUrlErrorCode,
                callStack: RoktUXOpenURLType.unsupportedURLDiagnosticMessage
            )
            return nil
        }

        return url
    }

    func handleLink(url: URL) {
        guard let openType = RoktUXOpenURLType(
            url: url,
            linkOpenTarget: openLinks,
            sessionId: (eventService as? EventService)?.sessionId
        ) else {
            eventService?.sendDiagnostics(
                message: kUrlErrorCode,
                callStack: RoktUXOpenURLType.unsupportedURLDiagnosticMessage
            )
            goToNextOffer()
            return
        }
        eventService?.openURL(url: url, type: openType, completionHandler: { [weak self] in
            self?.goToNextOffer()
        })
    }

    func goToNextOffer() {
        layoutState?.actionCollection[.nextOffer](nil)
    }
}
