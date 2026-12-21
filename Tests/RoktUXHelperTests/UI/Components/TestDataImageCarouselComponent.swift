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

    @MainActor
    func test_layoutState_capsConcurrentAutoAdvancingCarouselsAndReclaimsReleasedSlots() {
        let layoutState = LayoutState(maxActiveAutoAdvancingCarousels: 2)
        let disabled = DataImageCarouselViewModel.mock(images: [.mock(), .mock()], duration: 0, layoutState: layoutState)
        let first = DataImageCarouselViewModel.mock(images: [.mock(), .mock()], duration: 500, layoutState: layoutState)
        let second = DataImageCarouselViewModel.mock(images: [.mock(), .mock()], duration: 500, layoutState: layoutState)
        let third = DataImageCarouselViewModel.mock(images: [.mock(), .mock()], duration: 500, layoutState: layoutState)
        defer {
            [disabled, first, second, third].forEach { $0.timer?.invalidate() }
        }

        let firstTwoStarted = expectation(description: "First two carousels scheduled")
        let initialSubscription = Publishers.Zip(
            first.$currentProgress.dropFirst().first(where: { $0 == 1 }),
            second.$currentProgress.dropFirst().first(where: { $0 == 1 })
        ).sink { _, _ in
            DispatchQueue.main.async {
                XCTAssertNil(disabled.timer)
                XCTAssertEqual(first.timer?.isValid, true)
                XCTAssertEqual(second.timer?.isValid, true)
                XCTAssertNil(third.timer, "Carousel beyond layout cap must not schedule a timer")
                XCTAssertEqual(third.currentProgress, 1)
                firstTwoStarted.fulfill()
            }
        }

        disabled.onAppear()
        first.onAppear()
        second.onAppear()
        third.onAppear()
        withExtendedLifetime(initialSubscription) {
            wait(for: [firstTwoStarted], timeout: 5)
        }

        let originalFirstTimer = first.timer
        let thirdStarted = expectation(description: "Waiting third carousel starts automatically when slot releases")
        let reclaimedSubscription = third.$currentProgress
            .dropFirst()
            .drop(while: { $0 != 0 })
            .first(where: { $0 == 1 })
            .sink { _ in
                DispatchQueue.main.async {
                    XCTAssertEqual(third.timer?.isValid, true)
                    thirdStarted.fulfill()
                }
            }

        first.onDisappear()
        withExtendedLifetime(reclaimedSubscription) {
            wait(for: [thirdStarted], timeout: 5)
        }
        XCTAssertEqual(originalFirstTimer?.isValid, false)
        XCTAssertNil(first.timer, "Disappeared carousel must invalidate its timer and release its slot")

        first.currentProgress = 2
        first.pageIndex = 1
        first.onAppear()
        XCTAssertEqual(first.currentProgress, 1)
        XCTAssertEqual(first.pageIndex, 0)
        XCTAssertTrue(first.suppressSlideAnimation)
        let deniedDelayElapsed = expectation(description: "Delayed startup window elapsed for capped carousel")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            XCTAssertNil(first.timer)
            deniedDelayElapsed.fulfill()
        }
        wait(for: [deniedDelayElapsed], timeout: 5)
    }

    @MainActor
    func test_offscreenCarouselOffersRelinquishSlotsForVisibleOffer() {
        let layoutState = LayoutState(maxActiveAutoAdvancingCarousels: 1)
        let offer0 = DataImageCarouselViewModel.mock(images: [.mock(), .mock()], duration: 500, layoutState: layoutState)
        let offer1 = DataImageCarouselViewModel.mock(images: [.mock(), .mock()], duration: 500, layoutState: layoutState)
        let offer2 = DataImageCarouselViewModel.mock(images: [.mock(), .mock()], duration: 500, layoutState: layoutState)
        defer {
            [offer0, offer1, offer2].forEach { $0.timer?.invalidate() }
        }

        let offer2Started = expectation(description: "Visible offer 2 starts when offscreen offers are clipped")
        let offer2Sub = offer2.$currentProgress.dropFirst().first(where: { $0 == 1 }).sink { _ in
            DispatchQueue.main.async {
                XCTAssertNil(offer0.timer)
                XCTAssertNil(offer1.timer)
                XCTAssertEqual(offer2.timer?.isValid, true)
                offer2Started.fulfill()
            }
        }
        offer0.onAppear(isVisible: false)
        offer1.onAppear(isVisible: false)
        offer2.onAppear(isVisible: true)
        withExtendedLifetime(offer2Sub) {
            wait(for: [offer2Started], timeout: 5)
        }

        offer2.currentProgress = 2
        offer2.pageIndex = 1
        let originalOffer2Timer = offer2.timer
        let offer0Started = expectation(description: "Offer 0 starts when paged into view")
        let offer0Sub = offer0.$currentProgress.dropFirst().first(where: { $0 == 1 }).sink { _ in
            DispatchQueue.main.async {
                XCTAssertEqual(originalOffer2Timer?.isValid, false)
                XCTAssertNil(offer2.timer)
                XCTAssertEqual(offer0.timer?.isValid, true)
                offer0Started.fulfill()
            }
        }
        offer2.setOfferVisibility(false)
        offer0.setOfferVisibility(true)
        withExtendedLifetime(offer0Sub) {
            wait(for: [offer0Started], timeout: 5)
        }

        offer0.setOfferVisibility(false)
        offer2.setOfferVisibility(true)
        XCTAssertEqual(offer2.currentProgress, 2)
        XCTAssertEqual(offer2.pageIndex, 1)
        XCTAssertEqual(offer2.timer?.isValid, true)
    }

    @MainActor
    func test_stalePromotedWakeDoesNotReleaseReacquiredSlot() {
        let layoutState = LayoutState(maxActiveAutoAdvancingCarousels: 1)
        let first = DataImageCarouselViewModel.mock(images: [.mock(), .mock()], duration: 500, layoutState: layoutState)
        let second = DataImageCarouselViewModel.mock(images: [.mock(), .mock()], duration: 500, layoutState: layoutState)
        let third = DataImageCarouselViewModel.mock(images: [.mock(), .mock()], duration: 500, layoutState: layoutState)
        defer {
            [first, second, third].forEach { $0.timer?.invalidate() }
        }

        let firstStarted = expectation(description: "First carousel acquired the single slot")
        let firstSub = first.$currentProgress.dropFirst().first(where: { $0 == 1 }).sink { _ in
            DispatchQueue.main.async {
                XCTAssertEqual(first.timer?.isValid, true)
                firstStarted.fulfill()
            }
        }
        first.onAppear()
        second.onAppear()
        third.onAppear()
        withExtendedLifetime(firstSub) {
            wait(for: [firstStarted], timeout: 5)
        }

        // Releasing first reserves the slot for second and queues second's stale wake on the main queue.
        first.timer?.invalidate()
        layoutState.releaseAutoAdvanceSlot(for: first.id)
        second.onAppear()

        let settled = expectation(description: "Stale wake drained and second timer started")
        let secondSub = second.$currentProgress.dropFirst().first(where: { $0 == 1 }).sink { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                XCTAssertEqual(first.timer?.isValid, false)
                XCTAssertEqual(second.timer?.isValid, true)
                XCTAssertNil(third.timer)
                settled.fulfill()
            }
        }
        withExtendedLifetime(secondSub) {
            wait(for: [settled], timeout: 5)
        }
    }

    @MainActor
    func test_carouselVisibleFrameAndClippedReloadReleaseSlotToWaiter() {
        let layoutState = LayoutState(maxActiveAutoAdvancingCarousels: 1)
        let models = (0..<8).map { _ in
            DataImageCarouselViewModel.mock(images: [.mock(), .mock()], duration: 500, layoutState: layoutState)
        }
        defer {
            models.forEach { $0.timer?.invalidate() }
        }
        let slots = (0..<8).map { _ in
            SlotModel(instanceGuid: nil, offer: nil, layoutVariant: nil, jwtToken: "")
        }
        let children = models.map { LayoutSchemaViewModel.dataImageCarousel($0) }
        let carouselVM = CarouselViewModel(
            children: children,
            defaultStyle: nil,
            viewableItems: [4],
            peekThroughSize: [.fixed(60)],
            eventService: nil,
            slots: slots,
            layoutState: layoutState
        )
        let distribution = CarouselDistributionComponent(
            config: ComponentConfig(parent: .column, position: nil),
            model: carouselVM,
            parentWidth: .constant(320),
            parentHeight: .constant(nil),
            styleState: .constant(.default),
            parentOverride: nil
        )

        // 320pt viewport, 4 offers per page, 60pt peek, 0 gap => offerWidth 50, baseShift 0:
        // offers 0..6 intersect [0, 320), offer 7 starts at x=350 and is clipped.
        for idx in 0...6 {
            XCTAssertTrue(
                distribution.isOfferFrameVisible(index: idx, offerWidth: 50, viewportWidth: 320, baseShift: 0),
                "Offer \(idx) intersects the 320pt viewport"
            )
        }
        XCTAssertFalse(
            distribution.isOfferFrameVisible(index: 7, offerWidth: 50, viewportWidth: 320, baseShift: 0)
        )

        let offer2Started = expectation(description: "Offer 2 acquired the single slot")
        let offer2Sub = models[2].$currentProgress.dropFirst().first(where: { $0 == 1 }).sink { _ in
            DispatchQueue.main.async {
                XCTAssertEqual(models[2].timer?.isValid, true)
                XCTAssertNil(models[3].timer)
                offer2Started.fulfill()
            }
        }
        models[2].onAppear(isVisible: true)
        models[3].onAppear(isVisible: true)
        withExtendedLifetime(offer2Sub) {
            wait(for: [offer2Started], timeout: 5)
        }

        let originalOffer2Timer = models[2].timer
        let offer3Promoted = expectation(description: "Waiting offer 3 starts after clipped reload releases offer 2's slot")
        let offer3Sub = models[3].$currentProgress
            .dropFirst()
            .drop(while: { $0 != 0 })
            .first(where: { $0 == 1 })
            .sink { _ in
                DispatchQueue.main.async {
                    XCTAssertEqual(originalOffer2Timer?.isValid, false)
                    XCTAssertNil(models[2].timer)
                    XCTAssertEqual(models[3].timer?.isValid, true)
                    offer3Promoted.fulfill()
                }
            }
        models[2].onDisappear()
        models[2].onAppear(isVisible: false)
        withExtendedLifetime(offer3Sub) {
            wait(for: [offer3Promoted], timeout: 5)
        }
    }

    @MainActor
    func test_queuedCarouselPublishesFirstPositionAndMatchesActiveIndicator() {
        let layoutState = LayoutState()
        let activeCarousels = (0..<LayoutState.defaultMaxActiveAutoAdvancingCarousels).map { _ in
            DataImageCarouselViewModel.mock(images: [.mock(), .mock()], duration: 500, layoutState: layoutState)
        }
        var customStateMap: RoktUXCustomStateMap? = RoktUXCustomStateMap()
        layoutState.items[LayoutState.customStateMap] = Binding<RoktUXCustomStateMap?>(
            get: { customStateMap },
            set: { customStateMap = $0 }
        )

        let activeStyle = BasicStateStylingBlock<DataImageCarouselIndicatorStyles>(
            default: .init(
                container: nil,
                background: nil,
                border: nil,
                dimension: DimensionStylingProperties(
                    minWidth: nil,
                    maxWidth: nil,
                    width: .fixed(24),
                    minHeight: nil,
                    maxHeight: nil,
                    height: .fixed(8),
                    rotateZ: nil
                ),
                flexChild: nil,
                spacing: nil
            ),
            pressed: nil,
            hovered: nil,
            focussed: nil,
            disabled: nil
        )
        let inactiveStyle = BasicStateStylingBlock<DataImageCarouselIndicatorStyles>(
            default: .init(
                container: nil,
                background: nil,
                border: nil,
                dimension: DimensionStylingProperties(
                    minWidth: nil,
                    maxWidth: nil,
                    width: .fixed(8),
                    minHeight: nil,
                    maxHeight: nil,
                    height: .fixed(8),
                    rotateZ: nil
                ),
                flexChild: nil,
                spacing: nil
            ),
            pressed: nil,
            hovered: nil,
            focussed: nil,
            disabled: nil
        )
        let indicatorVM = ImageCarouselIndicatorViewModel.mock(
            positions: 2,
            duration: 500,
            indicatorStyle: [inactiveStyle],
            seenIndicatorStyle: [inactiveStyle],
            activeIndicatorStyle: [activeStyle],
            layoutState: layoutState,
            shouldDisplayProgress: false
        )
        let queued = DataImageCarouselViewModel.mock(
            key: "queued-carousel",
            images: [.mock(), .mock()],
            duration: 500,
            indicatorViewModel: indicatorVM,
            layoutState: layoutState,
            transition: .slideInOut(0.3)
        )
        defer {
            activeCarousels.forEach { $0.timer?.invalidate() }
            queued.timer?.invalidate()
        }

        activeCarousels.forEach { $0.onAppear() }
        let slotsOccupiedDeadline = Date().addingTimeInterval(3.0)
        while activeCarousels.contains(where: { $0.timer?.isValid != true }), Date() < slotsOccupiedDeadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertTrue(activeCarousels.allSatisfy { $0.timer?.isValid == true })

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 240))
        let component = DataImageCarouselComponent(
            config: ComponentConfig(parent: .column, position: 0),
            model: queued,
            parentWidth: .constant(320),
            parentHeight: .constant(200),
            styleState: .constant(.default),
            parentOverride: nil
        )
        .environmentObject(GlobalScreenSize())
        window.rootViewController = UIHostingController(rootView: component)
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        let positionKey = CustomStateIdentifiable(position: 0, key: .imageCarouselPosition)
        let namedKey = CustomStateIdentifiable(position: 0, key: .imageCarouselKey(key: "queued-carousel"))
        let indicatorReadyDeadline = Date().addingTimeInterval(3.0)
        while customStateMap?[positionKey] != 1, Date() < indicatorReadyDeadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }

        XCTAssertNil(queued.timer)
        XCTAssertEqual(queued.currentProgress, 1)
        XCTAssertEqual(queued.pageIndex, 0)
        XCTAssertEqual(customStateMap?[positionKey], 1)
        XCTAssertEqual(customStateMap?[namedKey], 1)

        XCTAssertEqual(indicatorVM.rowViewModels.count, 2)
        guard let firstDotChildren = indicatorVM.rowViewModels[0].children,
              let secondDotChildren = indicatorVM.rowViewModels[1].children,
              firstDotChildren.count == 3,
              secondDotChildren.count == 3,
              case let .when(firstSeen) = firstDotChildren[0],
              case let .when(firstActive) = firstDotChildren[1],
              case let .when(firstNotSeen) = firstDotChildren[2],
              case let .when(secondSeen) = secondDotChildren[0],
              case let .when(secondActive) = secondDotChildren[1],
              case let .when(secondNotSeen) = secondDotChildren[2]
        else {
            XCTFail("Expected three WhenViewModel branches per indicator item")
            return
        }

        XCTAssertFalse(firstSeen.shouldApply())
        XCTAssertTrue(firstActive.shouldApply())
        XCTAssertFalse(firstNotSeen.shouldApply())
        XCTAssertFalse(secondSeen.shouldApply())
        XCTAssertFalse(secondActive.shouldApply())
        XCTAssertTrue(secondNotSeen.shouldApply())
    }

    @MainActor
    func test_hostedCarouselDistribution_transfersTimerOwnershipWhenPagingBetweenOffers() {
        let layoutState = LayoutState(maxActiveAutoAdvancingCarousels: 1)
        let fixedHeightStyle = [
            BasicStateStylingBlock<DataImageCarouselStyles>(
                default: DataImageCarouselStyles(
                    container: nil,
                    background: nil,
                    border: nil,
                    dimension: DimensionStylingProperties(
                        minWidth: nil,
                        maxWidth: nil,
                        width: nil,
                        minHeight: nil,
                        maxHeight: nil,
                        height: .fixed(120),
                        rotateZ: nil
                    ),
                    flexChild: nil,
                    spacing: nil
                ),
                pressed: nil,
                hovered: nil,
                focussed: nil,
                disabled: nil
            )
        ]
        let models = (0..<3).map { _ in
            DataImageCarouselViewModel.mock(
                images: [.mock(), .mock()],
                duration: 500,
                ownStyle: fixedHeightStyle,
                layoutState: layoutState
            )
        }
        defer {
            models.forEach { $0.timer?.invalidate() }
        }
        let slots = (0..<3).map { _ in
            SlotModel(instanceGuid: nil, offer: nil, layoutVariant: nil, jwtToken: "")
        }
        let carouselVM = CarouselViewModel(
            children: models.map { LayoutSchemaViewModel.dataImageCarousel($0) },
            defaultStyle: nil,
            viewableItems: [1],
            peekThroughSize: [.fixed(0)],
            eventService: nil,
            slots: slots,
            layoutState: layoutState
        )
        let distribution = CarouselDistributionComponent(
            config: ComponentConfig(parent: .column, position: nil),
            model: carouselVM,
            parentWidth: .constant(320),
            parentHeight: .constant(nil),
            styleState: .constant(.default),
            parentOverride: nil
        )
        .frame(width: 320, height: 160)
        .environmentObject(GlobalScreenSize())

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 400))
        window.rootViewController = UIHostingController(rootView: distribution)
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        let waitUntilValid: (DataImageCarouselViewModel, TimeInterval) -> Void = { target, timeout in
            let deadline = Date().addingTimeInterval(timeout)
            while target.timer?.isValid != true, Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            }
        }

        waitUntilValid(models[0], 3.0)
        XCTAssertEqual(models[0].timer?.isValid, true)
        XCTAssertNil(models[1].timer)
        XCTAssertNil(models[2].timer)

        let originalOffer0Timer = models[0].timer
        carouselVM.goToNextPage(nil)
        waitUntilValid(models[1], 3.0)
        XCTAssertEqual(originalOffer0Timer?.isValid, false)
        XCTAssertNil(models[0].timer)
        XCTAssertEqual(models[1].timer?.isValid, true)
        XCTAssertNil(models[2].timer)

        let originalOffer1Timer = models[1].timer
        carouselVM.goToNextPage(nil)
        waitUntilValid(models[2], 3.0)
        XCTAssertEqual(originalOffer1Timer?.isValid, false)
        XCTAssertNil(models[0].timer)
        XCTAssertNil(models[1].timer)
        XCTAssertEqual(models[2].timer?.isValid, true)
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

    func test_fadeCarousel_defersInlineBase64DecodeForOffWindowSlides() throws {
        Base64Image.clearDecodeCache()
        let tinyPNG = "iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAAAAABX3VL4AAAADklEQVR42mP4/5/h/38AC/oD/f1NxGYAAAAASUVORK5CYII="
        let images = (0..<20).map { index in
            let uri = "data:image/png;base64,\(tinyPNG)\(String(repeating: " ", count: index))"
            return CreativeImage.mock(light: uri, dark: uri)
        }
        let view = TestPlaceHolder(layout: LayoutSchemaViewModel.dataImageCarousel(
            .mock(images: images, transition: .fadeInOut(0.3))
        ))

        let zStack = try view.inspectComponent(DataImageCarouselComponent.self)
            .zStack()

        let mountedImages = zStack.findAll(AsyncImageView.self)
        XCTAssertEqual(mountedImages.count, 20)
        var renderedIndices: [Int] = []
        for (index, inspected) in mountedImages.enumerated() where (try? inspected.find(Base64Image.self)) != nil {
            renderedIndices.append(index)
        }
        XCTAssertEqual(renderedIndices, [0, 1])
    }

    private func makeSolidPNGDataURI(width: Int, height: Int) throws -> String {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        let cgImage: CGImage = try bytes.withUnsafeMutableBytes { rawBuffer in
            let context = try XCTUnwrap(
                CGContext(
                    data: rawBuffer.baseAddress,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: colorSpace,
                    bitmapInfo: bitmapInfo
                )
            )
            return try XCTUnwrap(context.makeImage())
        }
        let encoded = try XCTUnwrap(UIImage(cgImage: cgImage).pngData()).base64EncodedString()
        return "data:image/png;base64,\(encoded)"
    }

    @MainActor
    func test_fadeCarousel_mixedAspectRatioDeferredInlineSlides_keepsHeightStableAcrossRotations() async throws {
        Base64Image.clearDecodeCache()
        Base64Image.clearResidentDecodedImages()
        defer {
            Base64Image.clearResidentDecodedImages()
        }

        let wideURI = try makeSolidPNGDataURI(width: 100, height: 50)
        let tallURI = try makeSolidPNGDataURI(width: 100, height: 200)
        let tallPayload = try XCTUnwrap(tallURI.split(separator: ",", maxSplits: 1).last)
        let images: [CreativeImage] = [
            .mock(light: wideURI, dark: wideURI),
            .mock(light: wideURI, dark: wideURI),
            .mock(light: wideURI, dark: wideURI),
            .mock(light: tallURI, dark: tallURI),
            .mock(light: wideURI, dark: wideURI)
        ]
        let model = DataImageCarouselViewModel.mock(images: images, transition: .fadeInOut(0.05))
        var measuredHeight: CGFloat = 0
        let rootView = VStack(spacing: 0) {
            TestPlaceHolder(layout: LayoutSchemaViewModel.dataImageCarousel(model))
                .background(
                    GeometryReader { proxy in
                        Color.clear
                            .onAppear { measuredHeight = proxy.size.height }
                            .onChange(of: proxy.size.height) { measuredHeight = $0 }
                    }
                )
            Spacer(minLength: 0)
        }

        let host = UIHostingController(rootView: rootView)
        host.view.frame = CGRect(x: 0, y: 0, width: 200, height: 600)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 600))
        window.rootViewController = host
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        host.view.layoutIfNeeded()

        let deadline = Date().addingTimeInterval(3)
        while measuredHeight < 300 && Date() < deadline {
            host.view.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        let baselineHeight = measuredHeight
        XCTAssertGreaterThanOrEqual(baselineHeight, 350)
        XCTAssertNil(Base64Image.cachedDecodeResult(base64Payload: tallPayload))

        for progress in [2, 3, 4, 5, 1] {
            model.currentProgress = progress
            host.view.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 30_000_000)
            host.view.layoutIfNeeded()
            XCTAssertEqual(
                measuredHeight,
                baselineHeight,
                accuracy: 1.0,
                "Carousel height shifted at progress \(progress)"
            )
        }
        let decodeDeadline = Date().addingTimeInterval(3)
        while Base64Image.cachedDecodeResult(base64Payload: tallPayload) == nil && Date() < decodeDeadline {
            host.view.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertNotNil(Base64Image.cachedDecodeResult(base64Payload: tallPayload))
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
