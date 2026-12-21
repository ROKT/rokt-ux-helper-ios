import DcuiSchema
@testable import RoktUXHelper
import XCTest

@available(iOS 15, *)
final class TestCreativeResponseViewModel: XCTestCase {
    var events = [RoktEventRequest]()
    var stubUXHelper: MockUXHelper!
    var eventService: EventService!

    override func setUpWithError() throws {
        events = [RoktEventRequest]()
        self.stubUXHelper = MockUXHelper()
    }

    func test_send_signal_impression_event() throws {
        // Arrange
        eventService = get_mock_event_processor(
            uxEventDelegate: stubUXHelper,
            eventHandler: { event in
                self.events.append(event)
            }
        )
        let viewModel = get_model(eventService: eventService)

        // Act
        viewModel.sendSignalResponseEvent()

        // Assert
        XCTAssertEqual(events.first?.eventType, .SignalResponse)
        XCTAssertEqual(events.first?.parentGuid, "creativeInstance")
        XCTAssertEqual(events.first?.jwtToken, "response-jwt")
        XCTAssertNil(events.first?.metadata.first { $0.name == kTransformedTrafficURL })
    }

    func test_send_signal_response_with_url_includes_transformed_traffic_url() throws {
        // Arrange
        eventService = get_mock_event_processor(
            uxEventDelegate: stubUXHelper,
            eventHandler: { event in
                self.events.append(event)
            }
        )
        let viewModel = get_model(url: "https://example.com/offer", action: .url, eventService: eventService)

        // Act
        viewModel.sendSignalResponseEvent()

        // Assert
        XCTAssertEqual(events.first?.eventType, .SignalResponse)
        XCTAssertEqual(
            events.first?.metadata.first { $0.name == kTransformedTrafficURL }?.value,
            "https://example.com/offer"
        )
    }

    func test_send_signal_response_with_empty_url_omits_transformed_traffic_url() throws {
        // Arrange
        eventService = get_mock_event_processor(
            uxEventDelegate: stubUXHelper,
            eventHandler: { event in
                self.events.append(event)
            }
        )
        let viewModel = get_model(url: "", action: .url, eventService: eventService)

        // Act
        viewModel.sendSignalResponseEvent()

        // Assert
        XCTAssertEqual(events.first?.eventType, .SignalResponse)
        XCTAssertNil(events.first?.metadata.first { $0.name == kTransformedTrafficURL })
    }

    func test_send_signal_response_capture_only_omits_transformed_traffic_url() throws {
        // Arrange
        eventService = get_mock_event_processor(
            uxEventDelegate: stubUXHelper,
            eventHandler: { event in
                self.events.append(event)
            }
        )
        let viewModel = get_model(
            url: "https://example.com/offer",
            action: .captureOnly,
            eventService: eventService
        )

        // Act
        viewModel.sendSignalResponseEvent()

        // Assert
        XCTAssertEqual(events.first?.eventType, .SignalResponse)
        XCTAssertNil(events.first?.metadata.first { $0.name == kTransformedTrafficURL })
    }

    func test_send_signal_gated_impression_event() throws {
        // Arrange
        eventService = get_mock_event_processor(
            uxEventDelegate: stubUXHelper,
            eventHandler: { event in
                self.events.append(event)
            }
        )
        let viewModel = get_model(signalType: .signalGatedResponse, eventService: eventService)

        // Act
        viewModel.sendSignalResponseEvent()

        // Assert
        XCTAssertEqual(events.first?.eventType, .SignalGatedResponse)
        XCTAssertEqual(events.first?.parentGuid, "creativeInstance")
        XCTAssertEqual(events.first?.jwtToken, "response-jwt")
        XCTAssertNil(events.first?.metadata.first { $0.name == kTransformedTrafficURL })
    }

    func test_send_signal_gated_response_with_url_includes_transformed_traffic_url() throws {
        // Arrange
        eventService = get_mock_event_processor(
            uxEventDelegate: stubUXHelper,
            eventHandler: { event in
                self.events.append(event)
            }
        )
        let viewModel = get_model(
            signalType: .signalGatedResponse,
            url: "https://example.com/offer",
            action: .url,
            eventService: eventService
        )

        // Act
        viewModel.sendSignalResponseEvent()

        // Assert
        XCTAssertEqual(events.first?.eventType, .SignalGatedResponse)
        XCTAssertEqual(
            events.first?.metadata.first { $0.name == kTransformedTrafficURL }?.value,
            "https://example.com/offer"
        )
    }

    func test_get_valid_url() throws {
        // Arrange
        eventService = get_mock_event_processor(
            uxEventDelegate: stubUXHelper,
            eventHandler: { event in
                self.events.append(event)
            }
        )
        let viewModel = get_model(url: "https://www.rokt.com", eventService: eventService)
        // Act
        let url = viewModel.getOfferUrl()
        // Assert
        XCTAssertEqual(url, URL(string: "https://www.rokt.com"))
    }

    func test_get_inavlid_url_nil() throws {
        // Arrange
        eventService = get_mock_event_processor(
            uxEventDelegate: stubUXHelper,
            eventHandler: { event in
                self.events.append(event)
            }
        )
        let viewModel = get_model(signalType: .signalGatedResponse, eventService: eventService)

        // Act
        let url = viewModel.getOfferUrl()
        // Assert
        XCTAssertNil(url)
    }

    func test_get_inavlid_url_nil_when_action_is_not_url() throws {
        // Arrange
        eventService = get_mock_event_processor(
            uxEventDelegate: stubUXHelper,
            eventHandler: { event in
                self.events.append(event)
            }
        )
        let viewModel = get_model(action: .captureOnly, eventService: eventService)
        // Act
        let url = viewModel.getOfferUrl()
        // Assert
        XCTAssertNil(url)
    }

    func test_next_offer() {
        eventService = get_mock_event_processor()
        let actionCollection = ActionCollection()
        var nextOfferCalled = false
        actionCollection[.nextOffer] = { _ in
            nextOfferCalled = true
        }
        let layoutState = LayoutState(actionCollection: actionCollection)
        let viewModel = get_model(action: .captureOnly, eventService: eventService, layoutState: layoutState)
        viewModel.goToNextOffer()

        XCTAssertTrue(nextOfferCalled)
    }

    func test_getOfferUrl_rejectsUnsafeAndMalformedURLs() {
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
            let spy = ResponseLinkEventSpy()
            let viewModel = get_model(url: destination, eventService: spy)
            XCTAssertNil(viewModel.getOfferUrl(), destination)
            XCTAssertEqual(
                spy.diagnosticCallStacks,
                [RoktUXOpenURLType.unsupportedURLDiagnosticMessage],
                destination
            )
            XCTAssertFalse(
                spy.diagnosticCallStacks.contains(where: { $0.contains(destination) }),
                destination
            )
        }
    }

    func test_getOfferUrl_allowsSupportedNonWebURLs() {
        let destinations = [
            "mailto:support@example.com",
            "tel:+15550100",
            "exampleapp://offers/123"
        ]
        let spy = ResponseLinkEventSpy()

        for destination in destinations {
            let viewModel = get_model(url: destination, eventService: spy)
            XCTAssertEqual(viewModel.getOfferUrl(), URL(string: destination), destination)
            XCTAssertTrue(spy.diagnosticCallStacks.isEmpty, destination)
        }
    }

    func test_handleLink_preservesConfiguredModeForWebURLs() throws {
        let cases = [
            ResponseLinkCase(url: "http://example.com/offer", target: nil, expectedType: .internally(sessionId: nil)),
            ResponseLinkCase(url: "https://example.com/offer", target: .internally, expectedType: .internally(sessionId: nil)),
            ResponseLinkCase(url: "https://example.com/offer", target: .externally, expectedType: .externally),
            ResponseLinkCase(url: "HTTPS://example.com/offer", target: .passthrough, expectedType: .passthrough)
        ]

        for testCase in cases {
            let spy = ResponseLinkEventSpy()
            let (layoutState, wasNextOfferCalled) = makeNextOfferLayoutState()
            let viewModel = get_model(
                url: testCase.url,
                openLinks: testCase.target,
                eventService: spy,
                layoutState: layoutState
            )
            let url = try XCTUnwrap(URL(string: testCase.url))

            viewModel.handleLink(url: url)

            XCTAssertEqual(spy.openCount, 1, testCase.url)
            XCTAssertEqual(spy.openedLink?.url, url, testCase.url)
            XCTAssertEqual(spy.openedLink?.type, testCase.expectedType, testCase.url)
            XCTAssertFalse(wasNextOfferCalled(), testCase.url)

            spy.lastCompletionHandler?()
            XCTAssertTrue(wasNextOfferCalled(), testCase.url)
        }
    }

    func test_handleLink_routesSupportedNonWebURLsExternallyUnlessPassthrough() throws {
        let cases = [
            ResponseLinkCase(url: "mailto:support@example.com", target: .passthrough, expectedType: .passthrough),
            ResponseLinkCase(url: "tel:+15550100", target: .passthrough, expectedType: .passthrough),
            ResponseLinkCase(url: "exampleapp://offers/123", target: .passthrough, expectedType: .passthrough),
            ResponseLinkCase(url: "mailto:support@example.com", target: nil, expectedType: .externally),
            ResponseLinkCase(url: "tel:+15550100", target: .internally, expectedType: .externally),
            ResponseLinkCase(url: "exampleapp://offers/123", target: .externally, expectedType: .externally)
        ]

        for testCase in cases {
            let spy = ResponseLinkEventSpy()
            let (layoutState, wasNextOfferCalled) = makeNextOfferLayoutState()
            let viewModel = get_model(
                url: testCase.url,
                openLinks: testCase.target,
                eventService: spy,
                layoutState: layoutState
            )
            let url = try XCTUnwrap(URL(string: testCase.url))

            viewModel.handleLink(url: url)

            XCTAssertEqual(spy.openCount, 1, testCase.url)
            XCTAssertEqual(spy.openedLink?.url, url, testCase.url)
            XCTAssertEqual(spy.openedLink?.type, testCase.expectedType, testCase.url)
            XCTAssertFalse(wasNextOfferCalled(), testCase.url)

            spy.lastCompletionHandler?()
            XCTAssertTrue(wasNextOfferCalled(), testCase.url)
        }
    }

    func test_handleLink_discardsUnsafeAndMalformedURLsAndAdvancesOffer() throws {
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
            let spy = ResponseLinkEventSpy()
            let (layoutState, wasNextOfferCalled) = makeNextOfferLayoutState()
            let viewModel = get_model(
                url: destination,
                openLinks: .passthrough,
                eventService: spy,
                layoutState: layoutState
            )
            let url = try XCTUnwrap(URL(string: destination))

            viewModel.handleLink(url: url)

            XCTAssertEqual(spy.openCount, 0, destination)
            XCTAssertEqual(
                spy.diagnosticCallStacks,
                [RoktUXOpenURLType.unsupportedURLDiagnosticMessage],
                destination
            )
            XCTAssertTrue(wasNextOfferCalled(), destination)
        }
    }

    private func makeNextOfferLayoutState() -> (LayoutState, () -> Bool) {
        let actionCollection = ActionCollection()
        var nextOfferCalled = false
        actionCollection[.nextOffer] = { _ in
            nextOfferCalled = true
        }
        return (LayoutState(actionCollection: actionCollection), { nextOfferCalled })
    }

    func get_model(
        signalType: RoktUXSignalType = .signalResponse,
        url: String? = nil,
        action: Action = .url,
        openLinks: LinkOpenTarget? = nil,
        eventService: EventDiagnosticServicing,
        layoutState: LayoutState = LayoutState()
    ) -> CreativeResponseViewModel {
        return CreativeResponseViewModel(
            children: [],
            responseKey: .positive,
            responseOptions:
                RoktUXResponseOption(id: "",
                                     action: action,
                                     instanceGuid: "creativeInstance",
                                     signalType: signalType,
                                     shortLabel: "",
                                     longLabel: "",
                                     shortSuccessLabel: "",
                                     isPositive: nil,
                                     url: url,
                                     responseJWTToken: "response-jwt"),
            openLinks: openLinks,
            layoutState: layoutState,
            eventService: eventService,
            defaultStyle: nil,
            pressedStyle: nil,
            hoveredStyle: nil,
            disabledStyle: nil
        )
    }

    private struct ResponseLinkCase {
        let url: String
        let target: LinkOpenTarget?
        let expectedType: RoktUXOpenURLType
    }

    private final class ResponseLinkEventSpy: MockEventService {
        private(set) var openCount = 0
        private(set) var openedLink: (url: URL, type: RoktUXOpenURLType)?
        private(set) var lastCompletionHandler: (() -> Void)?
        private(set) var diagnosticCallStacks: [String] = []

        override init() {
            super.init()
            useDiagnosticEvents = true
        }

        override func openURL(url: URL, type: RoktUXOpenURLType, completionHandler: @escaping () -> Void) {
            openCount += 1
            openedLink = (url, type)
            lastCompletionHandler = completionHandler
        }

        override func sendEvent(
            _ eventType: RoktUXEventType,
            parentGuid: String,
            extraMetadata: [RoktEventNameValue],
            eventData: [String: String],
            objectData: [String: String]?,
            jwtToken: String
        ) {
            if eventType == .SignalSdkDiagnostic,
               eventData[kErrorCode] == kUrlErrorCode,
               let callStack = eventData[kErrorStackTrace] {
                diagnosticCallStacks.append(callStack)
            }
        }
    }
}
