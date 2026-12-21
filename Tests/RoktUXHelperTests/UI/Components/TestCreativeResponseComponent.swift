import XCTest
import SwiftUI
import ViewInspector
import SnapshotTesting
@testable import RoktUXHelper
import DcuiSchema

@available(iOS 15.0, *)
final class TestCreativeResponseComponent: XCTestCase {

    // MARK: - Styling

    @MainActor
    func test_withoutOwnStylesRendersItsChildWithoutExpandingHeight() throws {
        // `defaultStyle: []` (no `elements.own` in schema) previously crashed on
        // `model.defaultStyle?[breakpointIndex]` inside `shouldExpandToContainerOnSelfAlign()`.
        let child = LayoutSchemaViewModel.basicText(
            BasicTextViewModel(
                value: "View offer",
                defaultStyle: nil,
                pressedStyle: nil,
                hoveredStyle: nil,
                disabledStyle: nil,
                layoutState: MockLayoutState(),
                diagnosticService: nil
            )
        )
        let model = CreativeResponseViewModel(
            children: [child],
            responseKey: .positive,
            responseOptions: nil,
            openLinks: nil,
            layoutState: MockLayoutState(),
            eventService: MockEventService(),
            defaultStyle: [],
            pressedStyle: nil,
            hoveredStyle: nil,
            disabledStyle: nil
        )

        let component = CreativeResponseComponent(
            config: .init(parent: .column, position: 1),
            model: model,
            parentWidth: .constant(240),
            parentHeight: .constant(nil),
            parentOverride: nil
        ).environmentObject(GlobalScreenSize())

        let basicTextChild = try component.inspect().find(BasicTextComponent.self).actualView()
        XCTAssertFalse(basicTextChild.expandsToContainerOnSelfAlign)
    }

    @MainActor
    func test_tapGesture_rejectedDestinationSendsConstantDiagnosticAndAdvancesOffer() throws {
        let destination = "javascript:alert(1)"
        let spy = TapResponseEventSpy()
        let actionCollection = ActionCollection()
        var nextOfferCalled = false
        actionCollection[.nextOffer] = { _ in
            nextOfferCalled = true
        }
        let layoutState = LayoutState(actionCollection: actionCollection)
        let model = CreativeResponseViewModel(
            children: [],
            responseKey: .positive,
            responseOptions: RoktUXResponseOption(
                id: "",
                action: .url,
                instanceGuid: "creativeInstance",
                signalType: .signalResponse,
                shortLabel: "",
                longLabel: "",
                shortSuccessLabel: "",
                isPositive: nil,
                url: destination,
                responseJWTToken: "response-jwt"
            ),
            openLinks: .passthrough,
            layoutState: layoutState,
            eventService: spy,
            defaultStyle: [],
            pressedStyle: nil,
            hoveredStyle: nil,
            disabledStyle: nil
        )

        let component = CreativeResponseComponent(
            config: .init(parent: .column, position: 1),
            model: model,
            parentWidth: .constant(240),
            parentHeight: .constant(nil),
            parentOverride: nil
        ).environmentObject(GlobalScreenSize())

        try component.inspect().find(ViewType.HStack.self).callOnTapGesture()

        XCTAssertTrue(spy.signalResponseEventCalled)
        XCTAssertEqual(spy.openCount, 0)
        XCTAssertEqual(spy.diagnosticCallStacks, [RoktUXOpenURLType.unsupportedURLDiagnosticMessage])
        XCTAssertFalse(spy.diagnosticCallStacks.contains(where: { $0.contains(destination) }))
        XCTAssertTrue(nextOfferCalled)
    }

    func test_creative_response() throws {
        let view = TestPlaceHolder(layout: LayoutSchemaViewModel.creativeResponse(try get_model()))

        let creativeResponse = try view.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(CreativeResponseComponent.self)
            .actualView()
            .inspect()
            .hStack()

        // test custom modifier class
        let paddingModifier = try creativeResponse.modifier(PaddingModifier.self)
        XCTAssertEqual(try paddingModifier.actualView().padding, FrameAlignmentProperty(top: 10, right: 10, bottom: 10, left: 10))

        // test the effect of custom modifier
        let padding = try creativeResponse.padding()
        XCTAssertEqual(padding, EdgeInsets(top: 10.0, leading: 10.0, bottom: 10.0, trailing: 10.0))

        // background
        let backgroundModifier = try creativeResponse.modifier(BackgroundModifier.self)
        let backgroundStyle = try backgroundModifier.actualView().backgroundStyle

        XCTAssertEqual(backgroundStyle?.backgroundColor, ThemeColor(light: "#000000", dark: nil))
    }

    func test_creativeResponse_computedProperties_usesModelProperties() throws {
        let view = TestPlaceHolder(layout: LayoutSchemaViewModel.creativeResponse(try get_model()))

        let sut = try view.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(CreativeResponseComponent.self)
            .actualView()

        let defaultStyle = sut.model.defaultStyle?[0]

        XCTAssertEqual(sut.style, defaultStyle)
        XCTAssertEqual(sut.containerStyle, defaultStyle?.container)
        XCTAssertEqual(sut.dimensionStyle, defaultStyle?.dimension)
        XCTAssertEqual(sut.flexStyle, defaultStyle?.flexChild)
        XCTAssertEqual(sut.borderStyle, defaultStyle?.border)
        XCTAssertEqual(sut.backgroundStyle, defaultStyle?.background)
        XCTAssertEqual(sut.passableBackgroundStyle, defaultStyle?.background)

        XCTAssertEqual(sut.verticalAlignment, .top)
        XCTAssertEqual(sut.horizontalAlignment, .center)

        XCTAssertEqual(sut.verticalAlignmentOverride, .center)
        XCTAssertEqual(sut.horizontalAlignment, .center)
    }

    // MARK: - Snapshots

    func testSnapshot() throws {
        let model = try get_model()
        guard case .basicText(let label) = model.children?.first else {
            XCTFail("Expected the response label")
            return
        }
        // This fixture has no response data and snapshots only the container styling.
        XCTAssertEqual(label.boundValue, "", "Missing response data must not render an unresolved placeholder")
        let view = TestPlaceHolder(layout: LayoutSchemaViewModel.creativeResponse(model))
            .frame(width: 350, height: 200)

        let hostingController = UIHostingController(rootView: view)
        assertSnapshot(of: hostingController,
                       as: .image(on: snapshotDevice, precision: snapshotPrecision,
                                  perceptualPrecision: snapshotPerceptualPrecision))
    }

    // MARK: - Helpers

    func get_model() throws -> CreativeResponseViewModel {
        let transformer = LayoutTransformer(layoutPlugin: get_mock_layout_plugin())
        let creativeResponse = ModelTestData.CreativeResponseData.positive()
        let offer = OfferModel.mock()
        return try transformer.getCreativeResponseUIModel(responseKey: creativeResponse?.responseKey ?? "",
                                                          openLinks: nil,
                                                          styles: creativeResponse?.styles,
                                                          children: transformer.transformChildren(creativeResponse?.children,
                                                                                                  context: .inner(
                                                                                                      .positive(offer)
                                                                                                  )),
                                                          offer: offer)
    }

    private final class TapResponseEventSpy: MockEventService {
        private(set) var openCount = 0
        private(set) var diagnosticCallStacks: [String] = []

        override init() {
            super.init()
            useDiagnosticEvents = true
        }

        override func openURL(url: URL, type: RoktUXOpenURLType, completionHandler: @escaping () -> Void) {
            openCount += 1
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
