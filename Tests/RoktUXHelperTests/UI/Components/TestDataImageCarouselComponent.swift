import Combine
import XCTest
import SwiftUI
import ViewInspector
@testable import RoktUXHelper
import DcuiSchema

@available(iOS 15.0, *)
extension View {
    func inspectComponent<T: View>(_ type: T.Type) throws -> InspectableView<ViewType.ClassifiedView> {
        return try inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .find(type)
            .actualView()
            .inspect()
    }
}

@available(iOS 15.0, *)
extension DataImageCarouselViewModel {
    static func mock(
        key: String = "",
        images: [CreativeImage] = [],
        duration: Int32 = 0,
        ownStyle: [BasicStateStylingBlock<DataImageCarouselStyles>]? = nil,
        indicatorViewModel: ImageCarouselIndicatorViewModel? = nil,
        layoutState: (any LayoutStateRepresenting)? = nil,
        transition: Transition = .fadeInOut(0.3)
    ) -> DataImageCarouselViewModel {
        DataImageCarouselViewModel(
            key: key,
            images: images,
            duration: duration,
            ownStyle: ownStyle,
            indicatorViewModel: indicatorViewModel,
            layoutState: layoutState,
            transition: transition
        )
    }
}

extension CreativeImage {
    static func mock(light: String = "light", dark: String = "dark", alt: String = "", title: String = "") -> CreativeImage {
        .init(light: light, dark: dark, alt: alt, title: title)
    }
}

@available(iOS 15.0, *)
extension ImageCarouselIndicatorViewModel {
    static func mock(
        positions: Int = 2,
        duration: Int32 = 0,
        stylingProperties: [BasicStateStylingBlock<DataImageCarouselIndicatorStyles>]? = nil,
        indicatorStyle: [BasicStateStylingBlock<DataImageCarouselIndicatorStyles>]? = nil,
        seenIndicatorStyle: [BasicStateStylingBlock<DataImageCarouselIndicatorStyles>]? = nil,
        activeIndicatorStyle: [BasicStateStylingBlock<DataImageCarouselIndicatorStyles>]? = nil,
        layoutState: (any LayoutStateRepresenting)? = nil,
        shouldDisplayProgress: Bool = false
    ) -> ImageCarouselIndicatorViewModel {
        ImageCarouselIndicatorViewModel(
            positions: positions,
            duration: duration,
            stylingProperties: stylingProperties,
            indicatorStyle: indicatorStyle,
            seenIndicatorStyle: seenIndicatorStyle,
            activeIndicatorStyle: activeIndicatorStyle,
            layoutState: layoutState,
            shouldDisplayProgress: shouldDisplayProgress
        )
    }
}

@available(iOS 15.0, *)
final class TestDataImageCarouselComponent: XCTestCase {
    func test_autoAdvanceDurationPreservesDisabledAndSupportedIntervals() {
        let cases: [(input: Int32, expected: Int32)] = [(-100, 0), (0, 0), (499, 500), (500, 500), (3000, 3000)]

        for (input, expected) in cases {
            XCTAssertEqual(DataImageCarouselViewModel.mock(duration: input).duration, expected, "Duration: \(input)")
        }
    }

    @MainActor
    func test_scheduledAutoAdvanceUsesMinimumInterval() {
        let model = DataImageCarouselViewModel.mock(images: [.mock(), .mock()], duration: 499)
        let disabledModels: [DataImageCarouselViewModel] = [
            .mock(images: [.mock(), .mock()], duration: 0),
            .mock(images: [.mock(), .mock()], duration: -100),
            .mock(images: [.mock()], duration: 500),
            .mock(images: [], duration: 500)
        ]
        defer {
            model.timer?.invalidate()
            disabledModels.forEach { $0.timer?.invalidate() }
        }
        let timerStarted = expectation(description: "Auto-advance scheduled")
        let subscription = model.$currentProgress.dropFirst().first(where: { $0 == 1 }).sink { _ in
            // The progress update is published just before onAppear assigns the timer.
            DispatchQueue.main.async {
                XCTAssertEqual(model.timer?.timeInterval, 0.5)
                XCTAssertEqual(model.timer?.isValid, true)
                for disabledModel in disabledModels {
                    XCTAssertNil(disabledModel.timer, "Disabled auto-advance must not schedule a timer")
                }
                timerStarted.fulfill()
            }
        }

        // Any delayed startup for a disabled model would be queued before the enabled model's startup.
        for disabledModel in disabledModels {
            disabledModel.onAppear()
            XCTAssertEqual(disabledModel.currentProgress, 1, "Disabled auto-advance must not reset progress")
        }
        model.onAppear()
        withExtendedLifetime(subscription) {
            wait(for: [timerStarted], timeout: 5)
        }
    }

    func test_slidePage_matchesProgress_afterCarouselReappears() {
        let model = DataImageCarouselViewModel.mock(images: [.mock(), .mock(), .mock()], duration: 400,
                                                    transition: .slideInOut(0.3))
        model.onAppear()
        waitUntil(model, reaches: [3])
        model.onDisappear()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))

        model.onAppear()
        waitUntil(model, reaches: [2])
        model.onDisappear()

        XCTAssertEqual(model.pageIndex, model.currentProgress - 1)
    }

    func test_no_images() throws {
        let view = TestPlaceHolder(layout: LayoutSchemaViewModel.dataImageCarousel(
            .mock()
        ))

        let emptyView = try view.inspectComponent(DataImageCarouselComponent.self)
            .find(ViewType.EmptyView.self)

        XCTAssertNotNil(emptyView)
    }

    func test_images_rendersHSPageView() throws {
        let view = TestPlaceHolder(layout: LayoutSchemaViewModel.dataImageCarousel(
            .mock(images: [.mock(), .mock()], transition: .slideInOut(0.3))
        ))

        let zStack = try view.inspectComponent(DataImageCarouselComponent.self)
            .zStack()

        XCTAssertNotNil(try zStack.find(AsyncImageView.self))
        XCTAssertNotNil(try zStack.find(HSPageView<AnyView>.self))
    }

    func test_images_rendersOnlyAsyncImageView() throws {
        let view = TestPlaceHolder(layout: LayoutSchemaViewModel.dataImageCarousel(
            .mock(images: [.mock(), .mock()])
        ))

        let zStack = try view.inspectComponent(DataImageCarouselComponent.self)
            .zStack()

        XCTAssertNotNil(try? zStack.find(AsyncImageView.self))
        XCTAssertNil(try? zStack.find(HSPageView<AnyView>.self))
    }

    func test_images_indicatorViewModel_rendersOnlyAsyncImageView() throws {
        let view = TestPlaceHolder(layout: LayoutSchemaViewModel.dataImageCarousel(
            .mock(images: [.mock(), .mock()], indicatorViewModel: .mock())
        ))

        let zStack = try view.inspectComponent(DataImageCarouselComponent.self)
            .zStack()

        let vStack = try zStack.find(ViewType.VStack.self)
        XCTAssertNotNil(try? vStack[0].find(ViewType.Spacer.self))
        XCTAssertNotNil(try? vStack[1].find(ImageCarouselIndicator.self))
    }
}

@available(iOS 15.0, *)
extension XCTestCase {
    /// Waits until the carousel's progress has passed through `values` in order.
    func waitUntil(_ carousel: DataImageCarouselViewModel, reaches values: [Int]) {
        var remaining = values[...]
        let reached = expectation(description: "Carousel progress passes through \(values)")
        let subscription = carousel.$currentProgress.sink { progress in
            guard progress == remaining.first else { return }
            remaining.removeFirst()
            if remaining.isEmpty { reached.fulfill() }
        }
        wait(for: [reached], timeout: 3)
        subscription.cancel()
    }
}
