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
