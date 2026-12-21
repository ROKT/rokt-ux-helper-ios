import XCTest
import SwiftUI
import ViewInspector
@testable import RoktUXHelper
import DcuiSchema

@available(iOS 15.0, *)
final class TestStaticLinkComponent: XCTestCase {
    var stubComponent: MockUXHelper!

    override func setUpWithError() throws {
        self.stubComponent = MockUXHelper()
    }

    func test_static_link() throws {

        let view = try TestPlaceHolder.make(
            eventDelegate: stubComponent,
            layoutMaker: LayoutSchemaViewModel.makeStaticLink(layoutState:eventService:)
        )

        let staticLink = try view.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(StaticLinkComponent.self)
            .actualView()
            .inspect()
            .hStack()

        // test custom modifier class
        let paddingModifier = try staticLink.modifier(PaddingModifier.self)
        XCTAssertEqual(try paddingModifier.actualView().padding, FrameAlignmentProperty(top: 13, right: 14, bottom: 15, left: 16))

        // test the effect of custom modifier
        let padding = try staticLink.padding()
        XCTAssertEqual(padding, EdgeInsets(top: 13.0, leading: 16.0, bottom: 15.0, trailing: 14.0))
    }

    func test_staticLink_computedProperties_usesModelProperties() throws {
        let view = try TestPlaceHolder.make(
            eventDelegate: stubComponent,
            layoutMaker: LayoutSchemaViewModel.makeStaticLink(layoutState:eventService:)
        )

        let sut = try view.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(StaticLinkComponent.self)
            .actualView()

        let model = sut.model

        XCTAssertEqual(sut.style, model.defaultStyle?[0])
        XCTAssertEqual(sut.dimensionStyle, model.defaultStyle?[0].dimension)
        XCTAssertEqual(sut.flexStyle, model.defaultStyle?[0].flexChild)
        XCTAssertEqual(sut.backgroundStyle, model.defaultStyle?[0].background)
        XCTAssertEqual(sut.spacingStyle, model.defaultStyle?[0].spacing)

        XCTAssertEqual(sut.verticalAlignment, .top)
        XCTAssertEqual(sut.horizontalAlignment, .center)
        XCTAssertNotNil(model.layoutState)
    }

    func test_tapGesture_shouldTriggerLinkhandler() throws {
        let view = try TestPlaceHolder.make(
            eventDelegate: stubComponent,
            layoutMaker: LayoutSchemaViewModel.makeStaticLink(layoutState:eventService:)
        )

        let sut = try view.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(StaticLinkComponent.self)
            .actualView()

        XCTAssertFalse(stubComponent.roktEvents.contains(.OpenUrl))

        try sut.inspect().find(ViewType.HStack.self).callOnTapGesture()

        XCTAssertTrue(stubComponent.roktEvents.contains(.OpenUrl))
    }

    func test_longPressGesture_shouldUpdatePressedStyle() throws {
        let view = try TestPlaceHolder.make(
            eventDelegate: stubComponent,
            layoutMaker: LayoutSchemaViewModel.makeStaticLink(layoutState:eventService:)
        )

        let sut = try view.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(StaticLinkComponent.self)
            .actualView()

        let model = sut.model

        try sut.inspect().find(ViewType.HStack.self).callOnTapGesture()

        XCTAssertEqual(sut.style, model.pressedStyle?[0])
    }

    func test_handleLink_preservesConfiguredModeForWebURLs() throws {
        let cases = [
            StaticLinkCase(src: "http://example.com/terms", open: .internally, expectedType: .internally(sessionId: nil)),
            StaticLinkCase(src: "https://example.com/terms", open: .externally, expectedType: .externally),
            StaticLinkCase(src: "HTTPS://example.com/terms", open: .passthrough, expectedType: .passthrough)
        ]

        for testCase in cases {
            let events = StaticLinkEventSpy()
            let model = makeStaticLinkViewModel(src: testCase.src, open: testCase.open, events: events)

            model.handleLink()

            XCTAssertEqual(events.openCount, 1, testCase.src)
            XCTAssertEqual(events.openedLink?.url, URL(string: testCase.src), testCase.src)
            XCTAssertEqual(events.openedLink?.type, testCase.expectedType, testCase.src)
            XCTAssertTrue(events.diagnosticCallStacks.isEmpty, testCase.src)
        }
    }

    func test_handleLink_routesSupportedNonWebURLsExternallyUnlessPassthrough() throws {
        let cases = [
            StaticLinkCase(src: "mailto:support@example.com", open: .passthrough, expectedType: .passthrough),
            StaticLinkCase(src: "tel:+15550100", open: .passthrough, expectedType: .passthrough),
            StaticLinkCase(src: "exampleapp://offers/123", open: .passthrough, expectedType: .passthrough),
            StaticLinkCase(src: "mailto:support@example.com", open: .internally, expectedType: .externally),
            StaticLinkCase(src: "tel:+15550100", open: .internally, expectedType: .externally),
            StaticLinkCase(src: "exampleapp://offers/123", open: .externally, expectedType: .externally)
        ]

        for testCase in cases {
            let events = StaticLinkEventSpy()
            let model = makeStaticLinkViewModel(src: testCase.src, open: testCase.open, events: events)

            model.handleLink()

            XCTAssertEqual(events.openCount, 1, testCase.src)
            XCTAssertEqual(events.openedLink?.url, URL(string: testCase.src), testCase.src)
            XCTAssertEqual(events.openedLink?.type, testCase.expectedType, testCase.src)
            XCTAssertTrue(events.diagnosticCallStacks.isEmpty, testCase.src)
        }
    }

    func test_handleLink_discardsUnsafeAndMalformedURLsWithDiagnostics() throws {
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
            let events = StaticLinkEventSpy()
            let model = makeStaticLinkViewModel(src: destination, open: .passthrough, events: events)

            model.handleLink()

            XCTAssertEqual(events.openCount, 0, destination)
            XCTAssertEqual(events.diagnosticCallStacks, ["Unsupported URL scheme or host"], destination)
        }
    }

    private func makeStaticLinkViewModel(
        src: String,
        open: LinkOpenTarget,
        events: StaticLinkEventSpy
    ) -> StaticLinkViewModel {
        StaticLinkViewModel(
            children: nil,
            src: src,
            open: open,
            defaultStyle: nil,
            pressedStyle: nil,
            hoveredStyle: nil,
            disabledStyle: nil,
            layoutState: nil,
            eventService: events
        )
    }

    private struct StaticLinkCase {
        let src: String
        let open: LinkOpenTarget
        let expectedType: RoktUXOpenURLType
    }

    private final class StaticLinkEventSpy: MockEventService {
        private(set) var openCount = 0
        private(set) var openedLink: (url: URL, type: RoktUXOpenURLType)?
        private(set) var diagnosticCallStacks: [String] = []

        override init() {
            super.init()
            useDiagnosticEvents = true
        }

        override func openURL(url: URL, type: RoktUXOpenURLType, completionHandler: @escaping () -> Void) {
            openCount += 1
            openedLink = (url, type)
            completionHandler()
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

@available(iOS 15.0, *)
extension LayoutSchemaViewModel {

    static func makeStaticLink(
        layoutState: LayoutState,
        eventService: EventService
    ) throws -> Self {
        let transformer = LayoutTransformer(
            layoutPlugin: get_mock_layout_plugin(),
            layoutState: layoutState,
            eventService: eventService
        )
        let model = ModelTestData.StaticLinkData.staticLink()
        return LayoutSchemaViewModel.staticLink(
            try transformer.getStaticLink(src: model.src,
                                          open: model.open,
                                          styles: model.styles,
                                          children: transformer.transformChildren(model.children, context: .outer([])))
        )
    }
}
