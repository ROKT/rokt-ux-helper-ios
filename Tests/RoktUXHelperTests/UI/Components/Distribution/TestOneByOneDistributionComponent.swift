import XCTest
import SwiftUI
import ViewInspector
@testable import RoktUXHelper
import DcuiSchema
import SnapshotTesting

@available(iOS 15.0, *)
final class TestOneByOneDistributionComponent: XCTestCase {

    func test_one_by_one() throws {
        var closeActionCalled = false
        let view = try TestPlaceHolder.make(
            eventHandler: { event in
                if event.eventType == .SignalDismissal {
                    closeActionCalled = true
                }
            },
            layoutMaker: LayoutSchemaViewModel.makeOneByOne(layoutState:eventService:)
        )
        let oneByOneComponent = try view.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(OneByOneDistributionComponent.self)
            .actualView()

        let group = try oneByOneComponent
            .inspect()
            .group()

        let oneByOne = try group
            .find(LayoutSchemaComponent.self)

        // test custom modifier class
        let paddingModifier = try oneByOne.modifier(PaddingModifier.self)
        XCTAssertEqual(try paddingModifier.actualView().padding, FrameAlignmentProperty(top: 3, right: 4, bottom: 5, left: 6))

        // test the effect of custom modifier
        let padding = try oneByOne.padding()
        XCTAssertEqual(padding, EdgeInsets(top: 3.0, leading: 6.0, bottom: 5.0, trailing: 4.0))

        XCTAssertEqual(oneByOneComponent.accessibilityAnnouncement, "Offer 1 of 1")
        XCTAssertThrowsError(try group.accessibilityLabel())

        oneByOneComponent.goToNextOffer()
        XCTAssertTrue(closeActionCalled)
    }

    func test_goToNextOffer_with_closeOnComplete_false() throws {
        var closeActionCalled = false
        var SignalResponseCalled = false

        let closeOnCompleteSettings = LayoutSettings(closeOnComplete: false, bottomSheetPresentation: nil)

        let view = try TestPlaceHolder.make(
            layoutSettings: closeOnCompleteSettings,
            eventHandler: { event in
                if event.eventType == .SignalDismissal {
                    closeActionCalled = true
                } else if event.eventType == .SignalResponse {
                    SignalResponseCalled = true
                }
            },
            layoutMaker: LayoutSchemaViewModel.makeOneByOne(layoutState:eventService:)
        )
        let oneByOneComponent = try view.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(OneByOneDistributionComponent.self)
            .actualView()

        XCTAssertFalse(SignalResponseCalled)

        oneByOneComponent.goToNextOffer()
        XCTAssertFalse(closeActionCalled)
        XCTAssertFalse(SignalResponseCalled)
    }

    func test_emptyDistributionKeepsRestoredIndexAtZeroWithoutClosing() {
        let childLists: [[LayoutSchemaViewModel]?] = [nil, []]
        for children in childLists {
            for restoredIndex in [Int.min, 0, Int.max] {
                var closed = false
                let state = LayoutState(initialPluginViewState: .init(pluginId: "example-plugin", offerIndex: restoredIndex))
                state.items[LayoutState.layoutSettingsKey] = LayoutSettings(closeOnComplete: true, bottomSheetPresentation: nil)
                state.actionCollection[.close] = { _ in closed = true }
                let model = OneByOneViewModel(children: children, defaultStyle: nil, transition: nil,
                                              eventService: nil, slots: [], layoutState: state)
                let component = OneByOneDistributionComponent(config: .init(parent: .column, position: nil), model: model,
                                                              parentWidth: .constant(300), parentHeight: .constant(nil),
                                                              styleState: .constant(.default), parentOverride: nil)
                XCTAssertEqual(component.currentOffer, 0)
                component.goToNextOffer()
                component.goToPreviousOffer()
                XCTAssertEqual(component.currentOffer, 0)
                XCTAssertFalse(closed)
                state.actionCollection.reset()
            }
        }
    }

    func test_imageCarousel_runsWithItsOwnOffer_afterMovingToOfferWithFewerImages() {
        let firstCarousel = DataImageCarouselViewModel.mock(images: Array(repeating: .mock(), count: 4), duration: 50)
        let nextCarousel = DataImageCarouselViewModel.mock(images: [.mock(), .mock()], duration: 50)
        let (host, layoutState) = hostOneByOne(firstCarousel, nextCarousel)
        defer { withExtendedLifetime(host) {} }

        // Leave the first carousel on an image the next offer does not have.
        waitUntil(firstCarousel, reaches: [4])
        layoutState.actionCollection[.nextOffer](nil)

        // The next carousel starts, advances through its images and wraps around.
        waitUntil(nextCarousel, reaches: [2, 1])
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))

        let firstCarouselAdvanced = expectation(description: "The previous offer's carousel keeps advancing")
        firstCarouselAdvanced.isInverted = true
        let subscription = firstCarousel.$currentProgress.dropFirst().sink { _ in firstCarouselAdvanced.fulfill() }
        wait(for: [firstCarouselAdvanced], timeout: 0.3)
        subscription.cancel()
    }

    func test_imageCarousel_staysInRange_afterMovingToOfferWithMoreImages() {
        let firstCarousel = DataImageCarouselViewModel.mock(images: [.mock(), .mock()], duration: 50)
        // An offer without images between them makes the carousel load again for the last offer.
        let emptyCarousel = DataImageCarouselViewModel.mock()
        let lastCarousel = DataImageCarouselViewModel.mock(images: Array(repeating: .mock(), count: 4), duration: 50)
        let (host, layoutState) = hostOneByOne(firstCarousel, emptyCarousel, lastCarousel)
        defer { withExtendedLifetime(host) {} }

        waitUntil(firstCarousel, reaches: [2])
        layoutState.actionCollection[.nextOffer](nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        layoutState.actionCollection[.nextOffer](nil)

        waitUntil(lastCarousel, reaches: [4, 1])
    }

    func test_imageCarousel_keepsRunning_afterQuickNextAndPrevious() {
        let firstCarousel = DataImageCarouselViewModel.mock(images: [.mock(), .mock(), .mock()], duration: 100)
        let nextCarousel = DataImageCarouselViewModel.mock(images: [.mock(), .mock()], duration: 100)
        let (host, layoutState) = hostOneByOne(firstCarousel, nextCarousel)
        defer { withExtendedLifetime(host) {} }

        waitUntil(firstCarousel, reaches: [2])
        layoutState.actionCollection[.progressControlNext](nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        layoutState.actionCollection[.progressControlPrevious](nil)

        // Past the restart and the stop left over from leaving, the first carousel still advances.
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        let advanced = expectation(description: "The first carousel advances after coming back")
        advanced.assertForOverFulfill = false
        let subscription = firstCarousel.$currentProgress.dropFirst().sink { _ in advanced.fulfill() }
        wait(for: [advanced], timeout: 1)
        subscription.cancel()
    }

    func test_nextOffer_usesBreakpointForCurrentWidth_withoutResizing() {
        let layoutState = LayoutState()
        layoutState.items[LayoutState.breakPointsSharedKey] = ["wide": Float(200)]
        let style = BasicTextStyle(dimension: nil, flexChild: nil, spacing: nil, background: nil, text: nil)
        let texts = (0..<2).map {
            BasicTextViewModel(value: "Offer \($0)", defaultStyle: [style, style], pressedStyle: nil,
                               hoveredStyle: nil, disabledStyle: nil, layoutState: layoutState,
                               diagnosticService: nil)
        }
        let host = hostOneByOne(texts.map { .basicText($0) }, layoutState: layoutState)
        defer { withExtendedLifetime(host) {} }

        // The host is 300 wide, past the "wide" breakpoint, and stays that wide.
        waitUntil(texts[0].breakpointIndex, is: 1)
        layoutState.actionCollection[.nextOffer](nil)
        waitUntil(texts[1].breakpointIndex, is: 1)
    }

    func test_nextOffer_carouselUsesBreakpointForCurrentWidth_withoutResizing() {
        let layoutState = LayoutState()
        layoutState.items[LayoutState.breakPointsSharedKey] = ["wide": Float(200)]
        let style = BasicStateStylingBlock(
            default: DataImageCarouselIndicatorStyles(container: nil, background: nil, border: nil, dimension: nil,
                                                      flexChild: nil, spacing: nil),
            pressed: nil, hovered: nil, focussed: nil, disabled: nil
        )
        let indicators = (0..<2).map { _ in
            ImageCarouselIndicatorViewModel.mock(stylingProperties: [style, style], layoutState: layoutState)
        }
        let carousels = indicators.map {
            DataImageCarouselViewModel.mock(images: [.mock(), .mock()], indicatorViewModel: $0, layoutState: layoutState)
        }
        let host = hostOneByOne(carousels.map { .dataImageCarousel($0) }, layoutState: layoutState)
        defer { withExtendedLifetime(host) {} }

        waitUntil(indicators[0].breakpointIndex, is: 1)
        layoutState.actionCollection[.nextOffer](nil)
        waitUntil(indicators[1].breakpointIndex, is: 1)
    }

    func testEmbeddedOneByOne() {
//        withSnapshotTesting(diffTool: .ksdiff) {
//            waitForViewController("embedded_onebyone") { testViewController in
//                assertSnapshot(of: testViewController, as: .image(on: .iPhone13Pro(.portrait)))
//            }
//        }
    }

    private func hostOneByOne(_ carousels: DataImageCarouselViewModel...) -> (ScrollViewHost, LayoutState) {
        let layoutState = LayoutState()
        return (hostOneByOne(carousels.map { .dataImageCarousel($0) }, layoutState: layoutState), layoutState)
    }

    private func hostOneByOne(_ children: [LayoutSchemaViewModel], layoutState: LayoutState) -> ScrollViewHost {
        let model = OneByOneViewModel(children: children, defaultStyle: nil, transition: nil, eventService: nil,
                                      slots: [], layoutState: layoutState)
        let host = ScrollViewHost(layout: .oneByOne(model), size: CGSize(width: 300, height: 300),
                                  layoutState: layoutState)
        host.layoutIfNeeded()
        return host
    }

    private func waitUntil(_ breakpointIndex: @autoclosure () -> Int, is expected: Int,
                           file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(3)
        while breakpointIndex() != expected, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        XCTAssertEqual(breakpointIndex(), expected, file: file, line: line)
    }
}

@available(iOS 15.0, *)
extension LayoutSchemaViewModel {

    static func makeOneByOne(
        layoutState: LayoutState,
        eventService: EventService
    ) throws -> Self {
        let slots = ModelTestData.PageModelData.withBNF().layoutPlugins?.first?.slots
        let transformer = LayoutTransformer(layoutPlugin: get_mock_layout_plugin(slots: slots!),
                                            layoutState: layoutState,
                                            eventService: eventService)
        let model = ModelTestData.OneByOneData.oneByOne()
        return LayoutSchemaViewModel.oneByOne(try transformer.getOneByOne(
            oneByOneModel: model!,
            context: .outer(slots!.map(\.offer))
        ))
    }
}
