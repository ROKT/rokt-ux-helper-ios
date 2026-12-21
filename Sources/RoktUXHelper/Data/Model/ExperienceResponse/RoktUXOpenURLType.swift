import DcuiSchema
import Foundation

/// This enum defines whether to open a URL using an internal browser or delegate the task to the device's external browser.
/// - `internally`: Opens the URL within the app's internal browser, typically for in-app web view use cases.
/// - `externally`: Opens the URL using the device's default external browser, like Safari or Chrome.
/// - `passthrough`: Send the event to the consumer to handle the URL.
public enum RoktUXOpenURLType: Equatable {
    case `internally`(sessionId: String?)
    case externally
    case passthrough

    private static let blockedSchemes: Set<String> = ["javascript", "data", "file"]
    private static let webSchemes: Set<String> = ["http", "https"]
    static let unsupportedURLDiagnosticMessage = "Unsupported URL scheme or host"

    init(_ linkOpenTarget: LinkOpenTarget?, sessionId: String? = nil) {
        switch linkOpenTarget {
        case .externally:
            self = .externally
        case .passthrough:
            self = .passthrough
        default:
            self = .internally(sessionId: sessionId)
        }
    }

    static func isAllowedURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(),
              !scheme.isEmpty,
              !blockedSchemes.contains(scheme) else { return false }

        if webSchemes.contains(scheme), url.host?.isEmpty != false {
            return false
        }
        return true
    }

    init?(url: URL, linkOpenTarget: LinkOpenTarget?, sessionId: String? = nil) {
        guard Self.isAllowedURL(url),
              let scheme = url.scheme?.lowercased() else { return nil }

        if linkOpenTarget == .passthrough {
            self = .passthrough
        } else if Self.webSchemes.contains(scheme) {
            self = .init(linkOpenTarget, sessionId: sessionId)
        } else {
            self = .externally
        }
    }
}
