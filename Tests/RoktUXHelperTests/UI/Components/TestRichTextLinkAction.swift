import DcuiSchema
@testable import RoktUXHelper
import SwiftUI
import XCTest

final class TestRichTextLinkAction: XCTestCase {
    @MainActor
    func test_web_links_keep_the_configured_navigation_mode() throws {
        let cases = [
            LinkCase(destination: "http://example.com/terms", target: nil, expectedType: .internally(sessionId: nil)),
            LinkCase(destination: "https://example.com/terms", target: .externally, expectedType: .externally),
            LinkCase(destination: "HTTPS://example.com/terms", target: .passthrough, expectedType: .passthrough)
        ]
        for testCase in cases {
            let events = LinkEventSpy()
            let action = makeAction(target: testCase.target, events: events)
            let url = try XCTUnwrap(URL(string: testCase.destination))

            assertAction(action, for: url, accepts: true)
            XCTAssertEqual(events.openCount, 1)
            XCTAssertEqual(events.openedLink?.url, url)
            XCTAssertEqual(events.openedLink?.type, testCase.expectedType)
        }
    }

    @MainActor
    func test_supported_non_web_links_preserve_passthrough_and_external_navigation() throws {
        let cases = [
            LinkCase(destination: "mailto:support@example.com", target: .passthrough, expectedType: .passthrough),
            LinkCase(destination: "tel:+15550100", target: .passthrough, expectedType: .passthrough),
            LinkCase(destination: "exampleapp://offers/123", target: .passthrough, expectedType: .passthrough),
            LinkCase(destination: "mailto:support@example.com", target: nil, expectedType: .externally),
            LinkCase(destination: "tel:+15550100", target: .internally, expectedType: .externally),
            LinkCase(destination: "exampleapp://offers/123", target: .externally, expectedType: .externally)
        ]
        for testCase in cases {
            let events = LinkEventSpy()
            let action = makeAction(target: testCase.target, events: events)
            let url = try XCTUnwrap(URL(string: testCase.destination))

            assertAction(action, for: url, accepts: true)
            XCTAssertEqual(events.openCount, 1, testCase.destination)
            XCTAssertEqual(events.openedLink?.url, url, testCase.destination)
            XCTAssertEqual(events.openedLink?.type, testCase.expectedType, testCase.destination)
        }
    }

    @MainActor
    func test_unsafe_and_malformed_links_are_discarded_without_notifying_the_host() throws {
        let events = LinkEventSpy()
        let action = makeAction(target: .passthrough, events: events)
        let destinations = [
            "javascript:alert(1)",
            "JAVASCRIPT:alert(1)",
            "data:text/html,test",
            "file:///tmp/example",
            "/terms",
            "https:/terms",
            "https:///terms",
            "https://"
        ]
        for destination in destinations {
            let url = try XCTUnwrap(URL(string: destination))
            assertAction(action, for: url, accepts: false)
            XCTAssertEqual(events.openCount, 0, destination)
        }
    }

    @MainActor
    private func makeAction(target: LinkOpenTarget?, events: LinkEventSpy) -> OpenURLAction {
        let model = RichTextViewModel(
            value: nil, defaultStyle: nil, openLinks: target, layoutState: nil, eventService: events
        )
        return RichTextComponent.linkAction(for: model)
    }

    @MainActor
    private func assertAction(_ action: OpenURLAction, for url: URL, accepts expected: Bool) {
        let completed = expectation(description: "Link action reports its result")
        action(url) { accepted in
            XCTAssertEqual(accepted, expected, url.absoluteString)
            completed.fulfill()
        }
        wait(for: [completed], timeout: 1)
    }

    private struct LinkCase {
        let destination: String
        let target: LinkOpenTarget?
        let expectedType: RoktUXOpenURLType
    }

    private final class LinkEventSpy: MockEventService {
        private(set) var openCount = 0
        private(set) var openedLink: (url: URL, type: RoktUXOpenURLType)?

        override func openURL(url: URL, type: RoktUXOpenURLType, completionHandler: @escaping () -> Void) {
            openCount += 1
            openedLink = (url, type)
            completionHandler()
        }
    }
}
