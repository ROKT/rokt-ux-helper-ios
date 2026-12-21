//
//  TestCatalogImageGalleryComponent.swift
//  RoktUXHelperTests
//
//  Licensed under the Rokt Software Development Kit (SDK) Terms of Use
//  Version 2.0 (the "License");
//
//  You may not use this file except in compliance with the License.
//
//  You may obtain a copy of the License at https://rokt.com/sdk-license-2-0/

import XCTest
import SwiftUI
import ViewInspector
import SnapshotTesting
@testable import RoktUXHelper
import DcuiSchema

// MARK: - Component Tests

final class TestCatalogImageGalleryComponent: XCTestCase {

    // MARK: - Rendering

    func test_catalogImageGallery_rendersWithCorrectImageCount() throws {
        let view = try TestPlaceHolder.make(
            layoutMaker: { layoutState, eventService in
                try LayoutSchemaViewModel.makeCatalogImageGallery(
                    layoutState: layoutState,
                    eventService: eventService
                )
            }
        )

        let component = try view.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(CatalogImageGalleryComponent.self)

        let sut = try component.actualView()

        XCTAssertEqual(sut.model.images.count, 3)
        XCTAssertEqual(sut.model.selectedIndex, 0)
    }

    // `imageCount: 0` drives the real transformer path with an empty (not nil) `images` array —
    // the offer has no images, rather than the gallery being reached from an unsupported context.
    // `mainImageArea` used to index `model.images[0]` unconditionally, which trapped here.
    @MainActor
    func test_withNoImagesRendersWithoutTrapping() throws {
        let vm = try makeCatalogImageGalleryViewModel(imageCount: 0)

        let component = CatalogImageGalleryComponent(
            model: vm,
            config: .init(parent: .column, position: 1),
            parentWidth: .constant(240),
            parentHeight: .constant(nil),
            styleState: .constant(.default),
            parentOverride: nil
        ).environmentObject(GlobalScreenSize())

        XCTAssertNoThrow(try component.inspect().vStack())
    }

    // A review finding on the above fix: guarding only the hidden sizing image left the page
    // view's gesture surface (and nav/indicator overlays) active over an empty gallery, so a tap
    // could still walk `page` out of bounds and fire a real scroll-interaction event. The whole
    // gallery body must be skipped, not just the sizing image.
    @MainActor
    func test_withNoImagesRendersNothingAndSendsNoEvent() throws {
        let mockEventService = MockEventService()
        let vm = try makeCatalogImageGalleryViewModel(imageCount: 0, mockEventService: mockEventService)

        let component = CatalogImageGalleryComponent(
            model: vm,
            config: .init(parent: .column, position: 1),
            parentWidth: .constant(240),
            parentHeight: .constant(nil),
            styleState: .constant(.default),
            parentOverride: nil
        ).environmentObject(GlobalScreenSize())

        XCTAssertThrowsError(try component.inspect().find(ViewType.ZStack.self))
        XCTAssertFalse(mockEventService.cartItemUserInteractionCalled)
    }

    private final class StubGalleryImageLoader: RoktUXImageLoader {
        private let image: UIImage

        init(image: UIImage) {
            self.image = image
        }

        func loadImage(urlString _: String, completion: @escaping (Result<UIImage?, Error>) -> Void) {
            DispatchQueue.main.async {
                completion(.success(self.image))
            }
        }
    }

    private func makeSolidUIImage(width: Int, height: Int, seed: UInt8) throws -> UIImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for pixel in 0..<(width * height) {
            let offset = pixel * 4
            bytes[offset] = seed
            bytes[offset + 1] = UInt8(pixel & 0xFF)
            bytes[offset + 2] = UInt8((pixel >> 4) & 0xFF)
            bytes[offset + 3] = 255
        }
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
        return UIImage(cgImage: cgImage)
    }

    private func makeDistinctBase64PNGPayload(width: Int, height: Int, seed: UInt8) throws -> String {
        let image = try makeSolidUIImage(width: width, height: height, seed: seed)
        return try XCTUnwrap(image.pngData()).base64EncodedString()
    }

    private func makeLateSOFBase64JPEGPayload(width: Int, height: Int) throws -> String {
        let image = try makeSolidUIImage(width: width, height: height, seed: 90)
        let jpegData = try XCTUnwrap(image.jpegData(compressionQuality: 0.9))
        XCTAssertGreaterThan(jpegData.count, 2)
        XCTAssertEqual(jpegData[0], 0xFF)
        XCTAssertEqual(jpegData[1], 0xD8)

        // Insert a 52 KiB JPEG comment segment right after SOI so the SOF marker sits past the 64 KiB base64 probe.
        var padded = Data([0xFF, 0xD8, 0xFF, 0xFE, 0xD0, 0x00])
        padded.append(Data(repeating: 0x41, count: 0xD000 - 2))
        padded.append(jpegData.dropFirst(2))
        return padded.base64EncodedString()
    }

    @MainActor
    func test_catalogImageGallery_boundedInlineBase64RetentionReleasesOffWindowPages() async throws {
        Base64Image.clearDecodeCache()
        Base64Image.clearResidentDecodedImages()

        let payloads = try (0..<5).map { index in
            try makeDistinctBase64PNGPayload(width: 80, height: 80, seed: UInt8(40 + index * 30))
        }
        let sampleResult = Base64Image.decodeResult(base64String: payloads[0])
        let perImageBytes = Base64Image.bitmapByteCost(of: sampleResult)
        XCTAssertGreaterThan(perImageBytes, 0)
        Base64Image.clearDecodeCache()

        let byteLimit = perImageBytes * 2
        Base64Image.setResidentDecodedByteLimitForTesting(byteLimit)
        defer {
            Base64Image.clearDecodeCache()
            Base64Image.clearResidentDecodedImages()
            Base64Image.setResidentDecodedByteLimitForTesting(Base64Image.maxResidentDecodedBytes)
        }

        let layoutState = LayoutState()
        let imageViewModels = payloads.map { payload in
            let uri = "data:image/png;base64,\(payload)"
            return DataImageViewModel(
                image: CreativeImage(light: uri, dark: uri, alt: nil, title: nil),
                defaultStyle: nil,
                pressedStyle: nil,
                hoveredStyle: nil,
                disabledStyle: nil,
                layoutState: layoutState
            )
        }
        let vm = CatalogImageGalleryViewModel(
            images: imageViewModels,
            defaultStyle: nil,
            mainImageStyles: nil,
            controlButtonStyles: nil,
            indicatorStyle: nil,
            activeIndicatorStyle: nil,
            seenIndicatorStyle: nil,
            progressIndicatorContainer: nil,
            showIndicators: false,
            backwardImage: nil,
            forwardImage: nil,
            a11yLabel: nil,
            layoutState: layoutState,
            eventService: MockEventService()
        )

        let rootView = CatalogImageGalleryComponent(
            model: vm,
            config: .init(parent: .column, position: 1),
            parentWidth: .constant(300),
            parentHeight: .constant(300),
            styleState: .constant(.default),
            parentOverride: nil
        ).environmentObject(GlobalScreenSize())

        let host = UIHostingController(rootView: rootView)
        host.view.frame = CGRect(x: 0, y: 0, width: 300, height: 400)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 300, height: 400))
        window.rootViewController = host
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        host.view.layoutIfNeeded()

        let initialDeadline = Date().addingTimeInterval(5)
        while (Base64Image.cachedDecodeResult(base64Payload: payloads[0][...]) == nil
               || Base64Image.cachedDecodeResult(base64Payload: payloads[1][...]) == nil
               || Base64Image.residentDecodedBytes != perImageBytes * 2)
            && Date() < initialDeadline {
            host.view.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertNotNil(Base64Image.cachedDecodeResult(base64Payload: payloads[0][...]))
        XCTAssertNotNil(Base64Image.cachedDecodeResult(base64Payload: payloads[1][...]))
        XCTAssertEqual(Base64Image.residentDecodedBytes, perImageBytes * 2)
        XCTAssertLessThanOrEqual(Base64Image.residentDecodedBytes, byteLimit)
        XCTAssertNil(Base64Image.cachedDecodeResult(base64Payload: payloads[2][...]))
        XCTAssertNil(Base64Image.cachedDecodeResult(base64Payload: payloads[3][...]))
        XCTAssertNil(Base64Image.cachedDecodeResult(base64Payload: payloads[4][...]))

        Base64Image.clearDecodeCache()
        vm.selectImage(at: 2)
        let movedDeadline = Date().addingTimeInterval(5)
        while (Base64Image.cachedDecodeResult(base64Payload: payloads[2][...]) == nil
               || Base64Image.cachedDecodeResult(base64Payload: payloads[3][...]) == nil
               || Base64Image.residentDecodedBytes != perImageBytes * 2)
            && Date() < movedDeadline {
            host.view.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertNotNil(Base64Image.cachedDecodeResult(base64Payload: payloads[2][...]))
        XCTAssertNotNil(Base64Image.cachedDecodeResult(base64Payload: payloads[3][...]))
        XCTAssertNil(Base64Image.cachedDecodeResult(base64Payload: payloads[0][...]))
        XCTAssertNil(Base64Image.cachedDecodeResult(base64Payload: payloads[1][...]))
        XCTAssertNil(Base64Image.cachedDecodeResult(base64Payload: payloads[4][...]))
        XCTAssertEqual(Base64Image.residentDecodedBytes, perImageBytes * 2)
        XCTAssertLessThanOrEqual(Base64Image.residentDecodedBytes, byteLimit)
    }

    @MainActor
    func test_catalogImageGallery_firstImageUnsupportedBase64Format_reservesHeightViaImageLoader() async throws {
        Base64Image.clearDecodeCache()
        Base64Image.clearResidentDecodedImages()
        defer {
            Base64Image.clearDecodeCache()
            Base64Image.clearResidentDecodedImages()
        }

        let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"100\" height=\"180\"></svg>"
        let svgURI = "data:image/svg+xml;base64,\(Data(svg.utf8).base64EncodedString())"
        let otherURIs = try (0..<3).map { index in
            "data:image/png;base64,\(try makeDistinctBase64PNGPayload(width: 80, height: 80, seed: UInt8(50 + index * 30)))"
        }

        let imageLoader = StubGalleryImageLoader(image: try makeSolidUIImage(width: 100, height: 180, seed: 70))
        let layoutState = LayoutState(config: RoktUXConfig.Builder().imageLoader(imageLoader).build())
        let imageViewModels = ([svgURI] + otherURIs).map { uri in
            DataImageViewModel(
                image: CreativeImage(light: uri, dark: uri, alt: nil, title: nil),
                defaultStyle: nil,
                pressedStyle: nil,
                hoveredStyle: nil,
                disabledStyle: nil,
                layoutState: layoutState
            )
        }
        let vm = CatalogImageGalleryViewModel(
            images: imageViewModels,
            defaultStyle: nil,
            mainImageStyles: nil,
            controlButtonStyles: nil,
            indicatorStyle: nil,
            activeIndicatorStyle: nil,
            seenIndicatorStyle: nil,
            progressIndicatorContainer: nil,
            showIndicators: false,
            backwardImage: nil,
            forwardImage: nil,
            a11yLabel: nil,
            layoutState: layoutState,
            eventService: MockEventService()
        )

        var measuredHeight: CGFloat = 0
        let rootView = VStack(spacing: 0) {
            CatalogImageGalleryComponent(
                model: vm,
                config: .init(parent: .column, position: 1),
                parentWidth: .constant(200),
                parentHeight: .constant(400),
                styleState: .constant(.default),
                parentOverride: nil
            )
            .background(
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { measuredHeight = proxy.size.height }
                        .onChange(of: proxy.size.height) { measuredHeight = $0 }
                }
            )
            Spacer(minLength: 0)
        }
        .environmentObject(GlobalScreenSize())

        let host = UIHostingController(rootView: rootView)
        host.view.frame = CGRect(x: 0, y: 0, width: 200, height: 500)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 500))
        window.rootViewController = host
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        host.view.layoutIfNeeded()

        let deadline = Date().addingTimeInterval(5)
        while measuredHeight < 150 && Date() < deadline {
            host.view.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        let baselineHeight = measuredHeight
        XCTAssertGreaterThanOrEqual(baselineHeight, 150)

        Base64Image.clearDecodeCache()
        vm.selectImage(at: 2)
        for _ in 0..<5 {
            host.view.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(measuredHeight, baselineHeight, accuracy: 1.0)
    }

    @MainActor
    func test_catalogImageGallery_firstImageLateSOFJPEG_retainsReservedHeightAfterCacheEviction() async throws {
        Base64Image.clearDecodeCache()
        Base64Image.clearResidentDecodedImages()
        defer {
            Base64Image.clearDecodeCache()
            Base64Image.clearResidentDecodedImages()
        }

        let lateSOFPayload = try makeLateSOFBase64JPEGPayload(width: 100, height: 180)
        XCTAssertNil(Base64Image.headerPixelSize(base64Payload: lateSOFPayload[...]))
        let firstURI = "data:image/jpeg;base64,\(lateSOFPayload)"
        let otherURIs = try (0..<3).map { index in
            "data:image/png;base64,\(try makeDistinctBase64PNGPayload(width: 80, height: 80, seed: UInt8(20 + index * 30)))"
        }

        let layoutState = LayoutState()
        let imageViewModels = ([firstURI] + otherURIs).map { uri in
            DataImageViewModel(
                image: CreativeImage(light: uri, dark: uri, alt: nil, title: nil),
                defaultStyle: nil,
                pressedStyle: nil,
                hoveredStyle: nil,
                disabledStyle: nil,
                layoutState: layoutState
            )
        }
        let vm = CatalogImageGalleryViewModel(
            images: imageViewModels,
            defaultStyle: nil,
            mainImageStyles: nil,
            controlButtonStyles: nil,
            indicatorStyle: nil,
            activeIndicatorStyle: nil,
            seenIndicatorStyle: nil,
            progressIndicatorContainer: nil,
            showIndicators: false,
            backwardImage: nil,
            forwardImage: nil,
            a11yLabel: nil,
            layoutState: layoutState,
            eventService: MockEventService()
        )

        var measuredHeight: CGFloat = 0
        let rootView = VStack(spacing: 0) {
            CatalogImageGalleryComponent(
                model: vm,
                config: .init(parent: .column, position: 1),
                parentWidth: .constant(200),
                parentHeight: .constant(400),
                styleState: .constant(.default),
                parentOverride: nil
            )
            .background(
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { measuredHeight = proxy.size.height }
                        .onChange(of: proxy.size.height) { measuredHeight = $0 }
                }
            )
            Spacer(minLength: 0)
        }
        .environmentObject(GlobalScreenSize())

        let host = UIHostingController(rootView: rootView)
        host.view.frame = CGRect(x: 0, y: 0, width: 200, height: 500)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 500))
        window.rootViewController = host
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        host.view.layoutIfNeeded()

        let deadline = Date().addingTimeInterval(5)
        while measuredHeight < 150 && Date() < deadline {
            host.view.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        let baselineHeight = measuredHeight
        XCTAssertGreaterThanOrEqual(baselineHeight, 150)

        // Evict both decodeCache and headerSizeCache, then move off page 0 so page 0 is deferred.
        Base64Image.clearDecodeCache()
        vm.selectImage(at: 2)
        for _ in 0..<5 {
            host.view.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(measuredHeight, baselineHeight, accuracy: 1.0)
    }

    // MARK: - Snapshots

    func testSnapshot_fullFeatured() throws {
        let view = try TestPlaceHolder.make(
            layoutMaker: { layoutState, eventService in
                try LayoutSchemaViewModel.makeCatalogImageGalleryForSnapshot(
                    layoutState: layoutState,
                    eventService: eventService,
                    includeNavigationButtons: true
                )
            }
        )
        .frame(width: 390, height: 500)

        let hostingController = UIHostingController(rootView: view)
        assertSnapshot(
            of: hostingController,
            as: .image(on: snapshotDevice, precision: snapshotPrecision, perceptualPrecision: snapshotPerceptualPrecision)
        )
    }

    // MARK: - Image Navigation

    func test_goForward_advancesIndex() throws {
        let vm = try makeCatalogImageGalleryViewModel()

        XCTAssertEqual(vm.selectedIndex, 0)

        vm.goForward()
        XCTAssertEqual(vm.selectedIndex, 1)

        vm.goForward()
        XCTAssertEqual(vm.selectedIndex, 2)
    }

    func test_goForward_doesNotExceedLastIndex() throws {
        let vm = try makeCatalogImageGalleryViewModel()

        vm.goForward()
        vm.goForward()
        vm.goForward()

        XCTAssertEqual(vm.selectedIndex, 2)
    }

    func test_goBackward_decrementsIndex() throws {
        let vm = try makeCatalogImageGalleryViewModel()

        vm.goForward()
        vm.goForward()
        XCTAssertEqual(vm.selectedIndex, 2)

        vm.goBackward()
        XCTAssertEqual(vm.selectedIndex, 1)
    }

    func test_goBackward_doesNotGoBelowZero() throws {
        let vm = try makeCatalogImageGalleryViewModel()

        vm.goBackward()

        XCTAssertEqual(vm.selectedIndex, 0)
    }

    func test_selectImage_updatesIndex() throws {
        let vm = try makeCatalogImageGalleryViewModel()

        vm.selectImage(at: 2)
        XCTAssertEqual(vm.selectedIndex, 2)
        XCTAssertTrue(vm.selectedImage === vm.images[2])
    }

    func test_selectImage_ignoresOutOfBoundsIndex() throws {
        let vm = try makeCatalogImageGalleryViewModel()

        vm.selectImage(at: 10)
        XCTAssertEqual(vm.selectedIndex, 0)
    }

    func test_selectImage_ignoresSameIndex() throws {
        let vm = try makeCatalogImageGalleryViewModel()

        vm.selectImage(at: 0)
        XCTAssertEqual(vm.selectedIndex, 0)
    }

    // MARK: - canGoForward / canGoBackward

    func test_canGoForward_trueAtStart() throws {
        let vm = try makeCatalogImageGalleryViewModel()
        XCTAssertTrue(vm.canGoForward)
    }

    func test_canGoForward_falseAtEnd() throws {
        let vm = try makeCatalogImageGalleryViewModel()
        vm.selectImage(at: 2)
        XCTAssertFalse(vm.canGoForward)
    }

    func test_canGoBackward_falseAtStart() throws {
        let vm = try makeCatalogImageGalleryViewModel()
        XCTAssertFalse(vm.canGoBackward)
    }

    func test_canGoBackward_trueAfterAdvancing() throws {
        let vm = try makeCatalogImageGalleryViewModel()
        vm.goForward()
        XCTAssertTrue(vm.canGoBackward)
    }

    // MARK: - Indicators

    func test_showIndicators_defaultTrue() throws {
        let vm = try makeCatalogImageGalleryViewModel(showIndicators: nil)
        XCTAssertTrue(vm.showIndicators)
    }

    func test_showIndicators_respectsExplicitFalse() throws {
        let vm = try makeCatalogImageGalleryViewModel(showIndicators: false)
        XCTAssertFalse(vm.showIndicators)
    }

    @MainActor
    func test_indicatorOverlay_hiddenForASingleImage() throws {
        let vm = try makeCatalogImageGalleryViewModel(imageCount: 1, showIndicators: true)
        XCTAssertFalse(vm.showsDots)
        XCTAssertNil(vm.indicatorContainerViewModel(for: 0))

        let component = CatalogImageGalleryComponent(
            model: vm,
            config: .init(parent: .column, position: 1),
            parentWidth: .constant(240),
            parentHeight: .constant(nil),
            styleState: .constant(.default),
            parentOverride: nil
        ).environmentObject(GlobalScreenSize())

        XCTAssertEqual(try component.inspect().findAll(ViewType.View<RowComponent>.self).count, 0)
    }

    func test_indicatorOverlay_hiddenWithoutContainer() throws {
        let view = try TestPlaceHolder.make { layoutState, eventService in
            try LayoutSchemaViewModel.makeCatalogImageGallery(
                layoutState: layoutState,
                eventService: eventService,
                includeIndicatorContainer: false
            )
        }

        let component = try view.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(CatalogImageGalleryComponent.self)

        let rowComponents = component.findAll(ViewType.View<RowComponent>.self)
        XCTAssertEqual(rowComponents.count, 0)
    }

    // MARK: - Counter Indicator

    @MainActor
    func test_counter_showsPositionAndReadsItForScreenReaders() throws {
        let vm = try makeCatalogImageGalleryViewModel(imageCount: 3, indicatorType: .counter)

        XCTAssertTrue(vm.showsCounter)
        XCTAssertEqual(vm.counterText, "1/3")
        XCTAssertEqual(vm.counterAccessibilityLabel, "Image 1 of 3")
        XCTAssertEqual(try counterText(vm).accessibilityLabel().string(), "Image 1 of 3")

        var announcements: [String] = []
        let hosted = CatalogImageGalleryComponent(
            model: vm,
            config: .init(parent: .column, position: 1),
            parentWidth: .constant(240),
            parentHeight: .constant(nil),
            styleState: .constant(.default),
            parentOverride: nil,
            announceCounter: { announcements.append($0) }
        ).environmentObject(GlobalScreenSize())

        let host = UIHostingController(rootView: hosted)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 240, height: 240))
        window.rootViewController = host
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        host.view.layoutIfNeeded()

        vm.goForward()
        waitUntil { announcements == ["Image 2 of 3"] }

        XCTAssertEqual(vm.counterText, "2/3")
        XCTAssertEqual(vm.counterAccessibilityLabel, "Image 2 of 3")
        XCTAssertEqual(try counterText(vm).accessibilityLabel().string(), "Image 2 of 3")
        XCTAssertEqual(announcements, ["Image 2 of 3"])
    }

    func test_counter_hiddenForASingleImage() throws {
        let vm = try makeCatalogImageGalleryViewModel(imageCount: 1, indicatorType: .counter)
        XCTAssertFalse(vm.showsCounter)
    }

    func test_counter_hiddenWhenIndicatorsAreOff() throws {
        let vm = try makeCatalogImageGalleryViewModel(showIndicators: false, indicatorType: .counter)
        XCTAssertFalse(vm.showsCounter)
    }

    func test_counter_hiddenWhenShowIndicatorsIsOmitted() throws {
        let vm = try makeCatalogImageGalleryViewModel(showIndicators: nil, indicatorType: .counter)
        XCTAssertFalse(vm.showIndicators)
        XCTAssertFalse(vm.showsCounter)
    }

    func test_dotsAreTheDefaultIndicator() throws {
        let vm = try makeCatalogImageGalleryViewModel()
        XCTAssertEqual(vm.indicatorType, .dots)
        XCTAssertFalse(vm.showsCounter)
    }

    func test_counter_readsItsStyleFromTheLayout() throws {
        let vm = try makeCatalogImageGalleryViewModel(
            indicatorType: .counter,
            counterIndicator: [Self.counterStyleBlock(fontSize: 14)]
        )
        XCTAssertEqual(vm.counterStyle(for: 0)?.text?.fontSize, 14)
    }

    @MainActor
    func test_counter_appliesStateStyleOverrides() throws {
        let defaultBg = BackgroundStylingProperties(
            backgroundColor: ThemeColor(light: "#112233", dark: nil), backgroundImage: nil
        )
        let pressedBg = BackgroundStylingProperties(
            backgroundColor: ThemeColor(light: "#223344", dark: nil), backgroundImage: nil
        )
        let disabledBg = BackgroundStylingProperties(
            backgroundColor: ThemeColor(light: "#556677", dark: nil), backgroundImage: nil
        )
        let block = BasicStateStylingBlock(
            default: CatalogImageGalleryCounterIndicatorStyles(
                container: nil,
                background: defaultBg,
                border: nil,
                dimension: nil,
                spacing: nil,
                text: Self.counterStyleBlock(fontSize: 12).default.text
            ),
            pressed: CatalogImageGalleryCounterIndicatorStyles(
                container: nil, background: pressedBg, border: nil, dimension: nil, spacing: nil, text: nil
            ),
            hovered: nil,
            focussed: nil,
            disabled: CatalogImageGalleryCounterIndicatorStyles(
                container: nil, background: disabledBg, border: nil, dimension: nil, spacing: nil, text: nil
            )
        )
        let vm = try makeCatalogImageGalleryViewModel(
            imageCount: 3,
            indicatorType: .counter,
            counterIndicator: [block]
        )

        XCTAssertEqual(
            vm.resolvedCounterStyle(for: 0, styleState: .pressed).background?.backgroundColor?.light,
            "#223344"
        )
        XCTAssertEqual(
            vm.resolvedCounterStyle(for: 0, styleState: .disabled).background?.backgroundColor?.light,
            "#556677"
        )
        XCTAssertEqual(
            vm.resolvedCounterStyle(for: 0, styleState: .hovered).background?.backgroundColor?.light,
            "#112233"
        )

        let disabledCounter = try counterText(vm, styleState: .disabled)
        let renderedBg = try disabledCounter.modifier(BackgroundModifier.self).actualView().backgroundStyle
        XCTAssertEqual(renderedBg?.backgroundColor?.light, "#556677")
    }

    // The counter is text, so it has to follow the user's text size (WCAG 1.4.4) the way BasicText does.
    @MainActor
    func test_counter_textScalesWithDynamicType() throws {
        let counter = try counterText(try makeCatalogImageGalleryViewModel(imageCount: 3, indicatorType: .counter))

        let textStyle = try counter.modifier(ScaledFont.self).actualView().textStyle
        XCTAssertEqual(textStyle?.fontSize, 12)
        let pointSize = try XCTUnwrap(textStyle?.styledUIFont?.pointSize)
        XCTAssertEqual(pointSize, Float(12).getAsScaledFontSize(), accuracy: 0.01)
        XCTAssertGreaterThan(Float(12).getAsScaledFontSize(contentSize: .accessibilityExtraExtraExtraLarge), 12)
    }

    // With no style the counter is white text on a translucent black pill. Over a white image the
    // pill must still give the text 4.5:1 (WCAG 1.4.3).
    func test_counter_defaultBackgroundGivesTextEnoughContrastOverAWhiteImage() throws {
        let vm = try makeCatalogImageGalleryViewModel(imageCount: 3, indicatorType: .counter)
        let style = vm.resolvedCounterStyle(for: 0)

        let text = UIColor(hexString: try XCTUnwrap(style.text?.textColor?.light))
        let pill = UIColor(hexString: try XCTUnwrap(style.background?.backgroundColor?.light))

        XCTAssertGreaterThanOrEqual(Self.contrastRatio(text, over: pill, over: .white), 4.5)
    }

    // Everything in `counterIndicator` renders, through the same style pipeline other components use.
    @MainActor
    func test_counter_appliesEveryCounterIndicatorStyle() throws {
        let block = BasicStateStylingBlock(
            default: CatalogImageGalleryCounterIndicatorStyles(
                container: ContainerStylingProperties(
                    justifyContent: nil, alignItems: nil, shadow: nil, overflow: nil, gap: nil, blur: nil, opacity: 0.9
                ),
                background: BackgroundStylingProperties(
                    backgroundColor: ThemeColor(light: "#112233", dark: nil),
                    backgroundImage: BackgroundImage(
                        url: ThemeUrl(light: "https://example.com/pill.png", dark: nil), position: nil, scale: nil
                    )
                ),
                border: BorderStylingProperties(
                    borderRadius: 10, borderColor: ThemeColor(light: "#FF0000", dark: nil), borderWidth: "2", borderStyle: nil
                ),
                dimension: DimensionStylingProperties(
                    minWidth: nil, maxWidth: nil, width: .fixed(60), minHeight: nil, maxHeight: nil, height: .fixed(30),
                    rotateZ: nil
                ),
                spacing: SpacingStylingProperties(padding: "2 6", margin: "12", offset: nil),
                text: nil
            ),
            pressed: nil, hovered: nil, focussed: nil, disabled: nil
        )
        let counter = try counterText(
            try makeCatalogImageGalleryViewModel(imageCount: 3, indicatorType: .counter, counterIndicator: [block])
        )

        let border = try counter.modifier(BorderModifier.self).actualView()
        XCTAssertEqual(border.borderRadius, 10)
        XCTAssertEqual(border.borderColor, ThemeColor(light: "#FF0000", dark: nil))
        XCTAssertEqual(border.borderWidth, FrameAlignmentProperty(top: 2, right: 2, bottom: 2, left: 2))

        let background = try counter.modifier(BackgroundModifier.self).actualView().backgroundStyle
        XCTAssertEqual(background?.backgroundColor, ThemeColor(light: "#112233", dark: nil))
        XCTAssertEqual(background?.backgroundImage?.url.light, "https://example.com/pill.png")

        let frame = try counter.flexFrame()
        XCTAssertEqual(frame.minWidth, 60)
        XCTAssertEqual(frame.maxWidth, 60)
        XCTAssertEqual(frame.minHeight, 30)
        XCTAssertEqual(frame.maxHeight, 30)

        XCTAssertEqual(try counter.opacity(), 0.9, accuracy: 0.001)
        XCTAssertEqual(try counter.modifier(PaddingModifier.self).actualView().padding,
                       FrameAlignmentProperty(top: 2, right: 6, bottom: 2, left: 6))
    }

    // The pill only shows the position, so taps and swipes that start on it reach the pager.
    @MainActor
    func test_counter_letsTouchesThroughToThePager() throws {
        let counter = try counterText(try makeCatalogImageGalleryViewModel(imageCount: 3, indicatorType: .counter))
        XCTAssertFalse(try counter.allowsHitTesting())
    }

    // Two screen breakpoints and one counter style: the counter keeps that style on the wider screen.
    func test_counter_keepsItsLastStyleOnWiderBreakpoints() throws {
        let layoutState = Self.layoutStateWithTwoBreakpoints()
        let vm = try makeCatalogImageGalleryViewModel(
            indicatorType: .counter,
            counterIndicator: [Self.counterStyleBlock(fontSize: 14)],
            layoutState: layoutState
        )

        XCTAssertEqual(vm.counterBreakpointIndex(for: 250), 0)
        XCTAssertEqual(vm.resolvedCounterStyle(for: vm.counterBreakpointIndex(for: 250)).text?.fontSize, 14)
    }

    // The gallery has one style of its own and the counter has two: the counter's second style
    // still applies on the wider screen.
    func test_counter_usesItsOwnBreakpointsBeyondTheGallerysStyles() throws {
        let layoutState = Self.layoutStateWithTwoBreakpoints()
        let vm = try makeCatalogImageGalleryViewModel(
            indicatorType: .counter,
            counterIndicator: [Self.counterStyleBlock(fontSize: 14), Self.counterStyleBlock(fontSize: 18)],
            layoutState: layoutState
        )

        XCTAssertEqual(vm.updateBreakpointIndex(for: 150), 0)
        XCTAssertEqual(vm.resolvedCounterStyle(for: vm.counterBreakpointIndex(for: 50)).text?.fontSize, 14)
        XCTAssertEqual(vm.resolvedCounterStyle(for: vm.counterBreakpointIndex(for: 150)).text?.fontSize, 18)
    }

    // A wider breakpoint that changes only the font size keeps the colour, background and padding
    // the first breakpoint set, as every other element's styles do.
    func test_counter_widerBreakpointInheritsWhatItDoesNotOverride() throws {
        let first = BasicStateStylingBlock(
            default: CatalogImageGalleryCounterIndicatorStyles(
                container: nil,
                background: BackgroundStylingProperties(
                    backgroundColor: ThemeColor(light: "#112233", dark: nil), backgroundImage: nil
                ),
                border: nil,
                dimension: nil,
                spacing: SpacingStylingProperties(padding: "6 12", margin: nil, offset: nil),
                text: Self.counterStyleBlock(fontSize: 12, textColor: "#FFCC00").default.text
            ),
            pressed: nil, hovered: nil, focussed: nil, disabled: nil
        )
        let second = BasicStateStylingBlock(
            default: CatalogImageGalleryCounterIndicatorStyles(
                container: nil, background: nil, border: nil, dimension: nil, spacing: nil,
                text: TextStylingProperties(
                    textColor: nil, fontSize: 18, fontFamily: nil, fontWeight: nil, lineHeight: nil,
                    horizontalTextAlign: nil, baselineTextAlign: nil, fontStyle: nil, textTransform: nil,
                    letterSpacing: nil, textDecoration: nil, lineLimit: nil
                )
            ),
            pressed: nil, hovered: nil, focussed: nil, disabled: nil
        )
        let vm = try makeCatalogImageGalleryViewModel(
            indicatorType: .counter,
            counterIndicator: [first, second],
            layoutState: Self.layoutStateWithTwoBreakpoints()
        )

        let wide = vm.resolvedCounterStyle(for: 1)
        XCTAssertEqual(wide.text?.fontSize, 18)
        XCTAssertEqual(wide.text?.textColor?.light, "#FFCC00")
        XCTAssertEqual(wide.background?.backgroundColor?.light, "#112233")
        XCTAssertEqual(wide.spacing?.padding, "6 12")
    }

    // Decoration, letter spacing, line height and line limit reach the counter text, as they do BasicText.
    @MainActor
    func test_counter_appliesTheLayoutsTextProperties() throws {
        let text = TextStylingProperties(
            textColor: ThemeColor(light: "#FFFFFF", dark: nil),
            fontSize: 12,
            fontFamily: nil,
            fontWeight: nil,
            lineHeight: 30,
            horizontalTextAlign: nil,
            baselineTextAlign: nil,
            fontStyle: nil,
            textTransform: nil,
            letterSpacing: 1.5,
            textDecoration: .underline,
            lineLimit: 1
        )
        let block = BasicStateStylingBlock(
            default: CatalogImageGalleryCounterIndicatorStyles(
                container: nil, background: nil, border: nil, dimension: nil, spacing: nil, text: text
            ),
            pressed: nil, hovered: nil, focussed: nil, disabled: nil
        )
        let counter = try counterText(
            try makeCatalogImageGalleryViewModel(imageCount: 3, indicatorType: .counter, counterIndicator: [block])
        )

        XCTAssertTrue(try counter.attributes().isUnderline())
        XCTAssertEqual(try counter.attributes().tracking(), 1.5, accuracy: 0.001)
        XCTAssertEqual(try counter.lineLimit(), 1)
        XCTAssertGreaterThan(text.lineSpacing(), 0)
        XCTAssertEqual(try counter.lineSpacing(), text.lineSpacing(), accuracy: 0.001)
    }

    // In a counter wider than its text, the text's own alignment places the label, ahead of the
    // pill's justification and the centred default.
    @MainActor
    func test_counter_placesItsLabelByTheTextAlignment() throws {
        func alignment(text: FontJustification?, justify: FlexJustification?) throws -> HorizontalAlignment {
            let block = BasicStateStylingBlock(
                default: CatalogImageGalleryCounterIndicatorStyles(
                    container: ContainerStylingProperties(
                        justifyContent: justify, alignItems: nil, shadow: nil, overflow: nil, gap: nil, blur: nil,
                        opacity: nil
                    ),
                    background: nil,
                    border: nil,
                    dimension: DimensionStylingProperties(
                        minWidth: nil, maxWidth: nil, width: .fixed(120), minHeight: nil, maxHeight: nil, height: nil,
                        rotateZ: nil
                    ),
                    spacing: nil,
                    text: TextStylingProperties(
                        textColor: nil, fontSize: nil, fontFamily: nil, fontWeight: nil, lineHeight: nil,
                        horizontalTextAlign: text, baselineTextAlign: nil, fontStyle: nil, textTransform: nil,
                        letterSpacing: nil, textDecoration: nil, lineLimit: nil
                    )
                ),
                pressed: nil, hovered: nil, focussed: nil, disabled: nil
            )
            let counter = try counterText(
                try makeCatalogImageGalleryViewModel(imageCount: 3, indicatorType: .counter, counterIndicator: [block])
            )
            return try counter.flexFrame().alignment.horizontal
        }

        XCTAssertEqual(try alignment(text: .right, justify: nil), .trailing)
        XCTAssertEqual(try alignment(text: .left, justify: nil), .leading)
        XCTAssertEqual(try alignment(text: .right, justify: .flexStart), .trailing)
        XCTAssertEqual(try alignment(text: nil, justify: .flexEnd), .trailing)
        XCTAssertEqual(try alignment(text: nil, justify: nil), .center)
    }

    // A conditional counter style applies while its predicate holds, and goes when it stops holding.
    func test_counter_appliesItsConditionalStyleWhileThePredicateHolds() throws {
        let layoutState = LayoutState()
        let transitionStyle = CatalogImageGalleryCounterIndicatorStyles(
            container: nil,
            background: BackgroundStylingProperties(
                backgroundColor: ThemeColor(light: "#00FF00", dark: nil), backgroundImage: nil
            ),
            border: nil, dimension: nil, spacing: nil, text: nil
        )
        let transition = ConditionalStyleTransition<CatalogImageGalleryTransitions, WhenPredicate>(
            predicates: [.customState(CustomStatePredicate(key: "highlight", condition: .is, value: 1))],
            duration: 200,
            value: CatalogImageGalleryTransitions(
                own: nil, mainImage: nil, controlButton: nil, indicator: nil, activeIndicator: nil,
                seenIndicator: nil, progressIndicatorContainer: nil, counterIndicator: transitionStyle
            )
        )
        let vm = try makeCatalogImageGalleryViewModel(
            indicatorType: .counter,
            counterIndicator: [Self.counterStyleBlock(fontSize: 14)],
            counterTransition: transition,
            layoutState: layoutState
        )

        XCTAssertEqual(vm.counterTransition.transition?.duration ?? 0, 0.2, accuracy: 0.001)
        XCTAssertFalse(vm.counterTransition.animate)

        layoutState.setGlobalCustomState(key: "highlight", value: 1)
        waitUntil { vm.counterTransition.animate }

        let applied = vm.resolvedCounterStyle(for: 0, applyingTransition: vm.counterTransition.animate)
        XCTAssertEqual(applied.background?.backgroundColor?.light, "#00FF00")
        // The rest of the authored style stays.
        XCTAssertEqual(applied.text?.fontSize, 14)

        layoutState.resetGlobalCustomState(key: "highlight")
        waitUntil { !vm.counterTransition.animate }

        let restored = vm.resolvedCounterStyle(for: 0, applyingTransition: vm.counterTransition.animate)
        XCTAssertEqual(restored.background?.backgroundColor?.light,
                       CatalogImageGalleryViewModel.defaultCounterBackgroundColor)
    }

    private func waitUntil(timeout: TimeInterval = 2, _ condition: @escaping () -> Bool) {
        let done = expectation(description: "condition")
        var cancelled = false
        func poll() {
            guard !cancelled else { return }
            if condition() {
                done.fulfill()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.01, execute: poll)
            }
        }
        poll()
        wait(for: [done], timeout: timeout)
        cancelled = true
    }

    /// Breakpoints at 100 and 200 points: under 100 is index 0, 100 to 199 is 1, 200 and up is 2.
    static func layoutStateWithTwoBreakpoints() -> LayoutState {
        let layoutState = LayoutState()
        layoutState.items[LayoutState.breakPointsSharedKey] = ["0": Float(100), "1": Float(200)]
        return layoutState
    }

    @MainActor
    private func counterText(
        _ vm: CatalogImageGalleryViewModel,
        styleState: StyleState = .default
    ) throws -> InspectableView<ViewType.Text> {
        let component = CatalogImageGalleryComponent(
            model: vm,
            config: .init(parent: .column, position: 1),
            parentWidth: .constant(240),
            parentHeight: .constant(nil),
            styleState: .constant(styleState),
            parentOverride: nil
        ).environmentObject(GlobalScreenSize())
        return try component.inspect().find(text: vm.counterText)
    }

    /// WCAG contrast of `text` drawn on `pill`, with the pill composited over `backdrop`.
    static func contrastRatio(_ text: UIColor, over pill: UIColor, over backdrop: UIColor) -> Double {
        func rgba(_ color: UIColor) -> [Double] {
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            return [red, green, blue, alpha].map(Double.init)
        }
        func luminance(_ rgb: [Double]) -> Double {
            let linear = rgb.prefix(3).map { $0 <= 0.04045 ? $0/12.92 : pow(($0 + 0.055)/1.055, 2.4) }
            return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
        }
        let top = rgba(pill), bottom = rgba(backdrop)
        let composite = (0..<3).map { top[$0] * top[3] + bottom[$0] * (1 - top[3]) }
        let lighter = max(luminance(rgba(text)), luminance(composite))
        let darker = min(luminance(rgba(text)), luminance(composite))
        return (lighter + 0.05)/(darker + 0.05)
    }

    static func counterStyleBlock(
        fontSize: Float,
        textColor: String = "#FFFFFF"
    ) -> BasicStateStylingBlock<CatalogImageGalleryCounterIndicatorStyles> {
        BasicStateStylingBlock(
            default: CatalogImageGalleryCounterIndicatorStyles(
                container: nil,
                background: nil,
                border: nil,
                dimension: nil,
                spacing: nil,
                text: TextStylingProperties(
                    textColor: ThemeColor(light: textColor, dark: nil),
                    fontSize: fontSize,
                    fontFamily: nil,
                    fontWeight: nil,
                    lineHeight: nil,
                    horizontalTextAlign: nil,
                    baselineTextAlign: nil,
                    fontStyle: nil,
                    textTransform: nil,
                    letterSpacing: nil,
                    textDecoration: nil,
                    lineLimit: nil
                )
            ),
            pressed: nil,
            hovered: nil,
            focussed: nil,
            disabled: nil
        )
    }

    func test_indicatorAlignSelf_readsFromStyles() throws {
        let vm = try makeCatalogImageGalleryViewModel(indicatorAlignSelf: .flexEnd)
        XCTAssertEqual(vm.indicatorAlignSelf(for: 0), .flexEnd)
    }

    // MARK: - Navigation Images

    func test_backwardImage_isSet() throws {
        let vm = try makeCatalogImageGalleryViewModel(includeNavImages: true)
        XCTAssertNotNil(vm.backwardImage)
        XCTAssertEqual(vm.backwardImage?.light, "https://example.com/back-light.png")
    }

    func test_forwardImage_isSet() throws {
        let vm = try makeCatalogImageGalleryViewModel(includeNavImages: true)
        XCTAssertNotNil(vm.forwardImage)
        XCTAssertEqual(vm.forwardImage?.light, "https://example.com/fwd-light.png")
    }

    func test_navImages_nilByDefault() throws {
        let vm = try makeCatalogImageGalleryViewModel()
        XCTAssertNil(vm.backwardImage)
        XCTAssertNil(vm.forwardImage)
    }

    // MARK: - Event Tracking

    func test_handleSwipeForward_sendsEvent() throws {
        let context = try makeViewModelWithEventTracking()

        context.vm.handleSwipeForward()

        XCTAssertTrue(context.eventService.cartItemUserInteractionCalled)
    }

    func test_handleSwipeBackward_sendsEvent() throws {
        let context = try makeViewModelWithEventTracking()

        context.vm.handleSwipeBackward()

        XCTAssertTrue(context.eventService.cartItemUserInteractionCalled)
    }

    func test_handleNavButtonForward_sendsEvent() throws {
        let context = try makeViewModelWithEventTracking()

        context.vm.handleNavButtonForward()

        XCTAssertTrue(context.eventService.cartItemUserInteractionCalled)
    }

    func test_handleNavButtonBackward_sendsEvent() throws {
        let context = try makeViewModelWithEventTracking()

        context.vm.handleNavButtonBackward()

        XCTAssertTrue(context.eventService.cartItemUserInteractionCalled)
    }

    func test_handleIndicatorTap_sendsEvent() throws {
        let context = try makeViewModelWithEventTracking()

        context.vm.handleIndicatorTap()

        XCTAssertTrue(context.eventService.cartItemUserInteractionCalled)
    }

    // MARK: - Index Clamping

    func test_selectedIndex_clampsWhenImagesReduced() throws {
        let vm = try makeCatalogImageGalleryViewModel()

        vm.selectImage(at: 2)
        XCTAssertEqual(vm.selectedIndex, 2)

        vm.images = Array(vm.images.prefix(2))
        XCTAssertEqual(vm.selectedIndex, 1)
    }

    func test_selectedIndex_resetsToZeroWhenImagesEmpty() throws {
        let vm = try makeCatalogImageGalleryViewModel()

        vm.selectImage(at: 1)
        vm.images = []

        XCTAssertEqual(vm.selectedIndex, 0)
    }
}

// MARK: - GalleryGestureView Tests

final class GalleryGestureViewTests: XCTestCase {

    func test_coordinator_handleTap_callsOnTapClosure() {
        var capturedPoint: CGPoint?
        let coordinator = GalleryGestureView.Coordinator(onTap: { point in
            capturedPoint = point
        }, onPanChanged: nil, onPanEnded: nil)

        let mockView = UIView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        let expectedLocation = CGPoint(x: 75, y: 125)

        let mockGesture = MockTapGestureRecognizer(
            target: coordinator,
            action: #selector(GalleryGestureView.Coordinator.handleTap(_:))
        )
        mockGesture.mockLocation = expectedLocation
        mockGesture.mockView = mockView

        coordinator.handleTap(mockGesture)

        XCTAssertNotNil(capturedPoint)
        XCTAssertEqual(capturedPoint, expectedLocation)
    }

    func test_makeCoordinator_returnsCoordinator() {
        let sut = GalleryGestureView(onTap: { _ in }, onPanChanged: nil, onPanEnded: nil)

        let coordinator = sut.makeCoordinator()

        XCTAssertNotNil(coordinator)
        XCTAssertNotNil(coordinator)
    }

    func test_coordinator_horizontalPanLocksOutSimultaneousScroll() {
        let coordinator = GalleryGestureView.Coordinator(onTap: { _ in }, onPanChanged: nil, onPanEnded: nil)
        let pan = MockPanGestureRecognizer(
            target: coordinator,
            action: #selector(GalleryGestureView.Coordinator.handlePan(_:))
        )
        pan.mockTranslation = CGPoint(x: 40, y: 5)
        pan.mockVelocity = CGPoint(x: 300, y: 40)

        XCTAssertTrue(coordinator.gestureRecognizerShouldBegin(pan))
        XCTAssertFalse(coordinator.gestureRecognizer(pan, shouldRecognizeSimultaneouslyWith: UIPanGestureRecognizer()))
    }

    func test_coordinator_verticalPanDoesNotBeginGalleryGesture() {
        let coordinator = GalleryGestureView.Coordinator(onTap: { _ in }, onPanChanged: nil, onPanEnded: nil)
        let pan = MockPanGestureRecognizer(
            target: coordinator,
            action: #selector(GalleryGestureView.Coordinator.handlePan(_:))
        )
        pan.mockTranslation = CGPoint(x: 5, y: 40)
        pan.mockVelocity = CGPoint(x: 40, y: 300)

        XCTAssertFalse(coordinator.gestureRecognizerShouldBegin(pan))
    }

    func test_coordinator_verticalDominantDiagonalPanDoesNotBeginGalleryGesture() {
        let coordinator = GalleryGestureView.Coordinator(onTap: { _ in }, onPanChanged: nil, onPanEnded: nil)
        let pan = MockPanGestureRecognizer(
            target: coordinator,
            action: #selector(GalleryGestureView.Coordinator.handlePan(_:))
        )
        pan.mockTranslation = CGPoint(x: 80, y: 100)
        pan.mockVelocity = CGPoint(x: 80, y: 100)

        XCTAssertFalse(coordinator.gestureRecognizerShouldBegin(pan))
        XCTAssertTrue(coordinator.gestureRecognizer(pan, shouldRecognizeSimultaneouslyWith: UIPanGestureRecognizer()))
    }
}

// MARK: - GallerySwipePolicy Tests

final class GallerySwipePolicyTests: XCTestCase {

    func test_shortSwipe_doesNotChangePage() {
        let resolution = GallerySwipePolicy.targetPage(
            currentPage: 1,
            pages: 3,
            width: 390,
            translation: -30,
            velocity: -120
        )

        XCTAssertEqual(resolution.page, 1)
        XCTAssertNil(resolution.direction)
    }

    func test_naturalImageSwipe_advancesPage() {
        let resolution = GallerySwipePolicy.targetPage(
            currentPage: 0,
            pages: 3,
            width: 390,
            translation: -100,
            velocity: -120
        )

        XCTAssertEqual(resolution.page, 1)
        XCTAssertEqual(resolution.direction, .forward)
    }

    func test_fastFlick_advancesPageWithShortTranslation() {
        let resolution = GallerySwipePolicy.targetPage(
            currentPage: 0,
            pages: 3,
            width: 390,
            translation: -20,
            velocity: -650
        )

        XCTAssertEqual(resolution.page, 1)
        XCTAssertEqual(resolution.direction, .forward)
    }

    func test_swipeAtBounds_clampsPage() {
        let forwardAtEnd = GallerySwipePolicy.targetPage(
            currentPage: 2,
            pages: 3,
            width: 390,
            translation: -100,
            velocity: -120
        )
        let backwardAtStart = GallerySwipePolicy.targetPage(
            currentPage: 0,
            pages: 3,
            width: 390,
            translation: 100,
            velocity: 120
        )

        XCTAssertEqual(forwardAtEnd.page, 2)
        XCTAssertEqual(forwardAtEnd.direction, .forward)
        XCTAssertEqual(backwardAtStart.page, 0)
        XCTAssertEqual(backwardAtStart.direction, .backward)
    }

    func test_horizontalDominantDiagonalPan_canBegin() {
        XCTAssertTrue(GallerySwipePolicy.shouldBeginPan(velocity: CGPoint(x: 120, y: 100)))
    }

    func test_verticalDominantDiagonalPan_doesNotBegin() {
        XCTAssertFalse(GallerySwipePolicy.shouldBeginPan(velocity: CGPoint(x: 80, y: 100)))
    }

    func test_equalDiagonalPan_prioritizesVerticalScroll() {
        XCTAssertFalse(GallerySwipePolicy.shouldBeginPan(velocity: CGPoint(x: 100, y: 100)))
    }

    func test_axisLock_usesInitialHorizontalTranslationBeforeVerticalVelocity() {
        let axis = GallerySwipePolicy.lockedAxis(
            translation: CGPoint(x: 40, y: 5),
            velocity: CGPoint(x: 20, y: 500)
        )

        XCTAssertEqual(axis, .horizontal)
    }

    func test_axisLock_usesInitialVerticalTranslationBeforeHorizontalVelocity() {
        let axis = GallerySwipePolicy.lockedAxis(
            translation: CGPoint(x: 5, y: 40),
            velocity: CGPoint(x: 500, y: 20)
        )

        XCTAssertEqual(axis, .vertical)
    }
}

// MARK: - Mock Helpers

private class MockTapGestureRecognizer: UITapGestureRecognizer {
    var mockLocation: CGPoint = .zero
    var mockView: UIView?

    override func location(in view: UIView?) -> CGPoint {
        return mockLocation
    }
}

private class MockPanGestureRecognizer: UIPanGestureRecognizer {
    var mockTranslation: CGPoint = .zero
    var mockVelocity: CGPoint = .zero

    override func translation(in view: UIView?) -> CGPoint {
        return mockTranslation
    }

    override func velocity(in view: UIView?) -> CGPoint {
        return mockVelocity
    }
}

// MARK: - Factory Helpers

private extension TestCatalogImageGalleryComponent {

    func makeCatalogImageGalleryViewModel(
        imageCount: Int = 3,
        showIndicators: Bool? = true,
        includeIndicatorContainer: Bool = true,
        indicatorAlignSelf: FlexAlignment? = nil,
        includeNavImages: Bool = false,
        indicatorType: CatalogImageGalleryIndicatorType? = nil,
        counterIndicator: [BasicStateStylingBlock<CatalogImageGalleryCounterIndicatorStyles>]? = nil,
        counterTransition: ConditionalStyleTransition<CatalogImageGalleryTransitions, WhenPredicate>? = nil,
        layoutState callerLayoutState: LayoutState? = nil,
        mockEventService: MockEventService? = nil
    ) throws -> CatalogImageGalleryViewModel {
        let catalogItem = CatalogItem.mock(
            images: makeMockImages(count: imageCount)
        )

        // The view model holds the layout state weakly, so a test that needs it later passes its own.
        let layoutState = callerLayoutState ?? LayoutState()
        layoutState.items[LayoutState.activeCatalogItemKey] = catalogItem

        let transformer = LayoutTransformer(
            layoutPlugin: get_mock_layout_plugin(),
            layoutState: layoutState,
            eventService: get_mock_event_processor()
        )

        let indicatorContainer: [BasicStateStylingBlock<CatalogImageGalleryIndicatorStyles>]?
        if includeIndicatorContainer {
            indicatorContainer = [BasicStateStylingBlock<CatalogImageGalleryIndicatorStyles>(
                default: CatalogImageGalleryIndicatorStyles(
                    container: ContainerStylingProperties(
                        justifyContent: .center,
                        alignItems: .center,
                        shadow: nil,
                        overflow: nil,
                        gap: 4,
                        blur: nil, opacity: nil
                    ),
                    background: nil,
                    border: nil,
                    dimension: nil,
                    flexChild: indicatorAlignSelf.map {
                        FlexChildStylingProperties(weight: nil, order: nil, alignSelf: $0)
                    },
                    spacing: nil
                ),
                pressed: nil,
                hovered: nil,
                focussed: nil,
                disabled: nil
            )]
        } else {
            indicatorContainer = nil
        }

        let galleryStyles = CatalogImageGalleryStyles(
            container: nil,
            background: nil,
            border: nil,
            dimension: nil,
            flexChild: nil,
            spacing: nil,
            text: nil
        )

        let elements = CatalogImageGalleryElements(
            own: [
                BasicStateStylingBlock(
                    default: galleryStyles,
                    pressed: nil,
                    hovered: nil,
                    focussed: nil,
                    disabled: nil
                )
            ],
            mainImage: nil,
            controlButton: nil,
            indicator: nil,
            activeIndicator: nil,
            seenIndicator: nil,
            progressIndicatorContainer: indicatorContainer,
            counterIndicator: counterIndicator
        )

        let backwardImage: CatalogImageGalleryThemedImageUrl? = includeNavImages
            ? CatalogImageGalleryThemedImageUrl(
                light: "https://example.com/back-light.png",
                dark: "https://example.com/back-dark.png"
            )
            : nil
        let forwardImage: CatalogImageGalleryThemedImageUrl? = includeNavImages
            ? CatalogImageGalleryThemedImageUrl(
                light: "https://example.com/fwd-light.png",
                dark: "https://example.com/fwd-dark.png"
            )
            : nil

        let galleryModel = CatalogImageGalleryModel<WhenPredicate>(
            styles: LayoutStyle(elements: elements, conditionalTransitions: counterTransition),
            showIndicators: showIndicators,
            indicatorType: indicatorType,
            backwardImage: backwardImage,
            forwardImage: forwardImage,
            a11yLabel: nil
        )

        let vm = try transformer.getCatalogImageGallery(
            model: galleryModel,
            context: .inner(.addToCart(catalogItem))
        )

        if let mockEventService {
            vm.eventService = mockEventService
        }

        return vm
    }

    struct EventTrackingContext {
        let vm: CatalogImageGalleryViewModel
        let eventService: MockEventService
        let layoutState: LayoutState
    }

    func makeViewModelWithEventTracking() throws -> EventTrackingContext {
        let mockEventService = MockEventService()
        let catalogItem = CatalogItem.mock(
            images: makeMockImages(count: 3)
        )

        let layoutState = LayoutState()
        layoutState.items[LayoutState.activeCatalogItemKey] = catalogItem

        let images = catalogItem.images
            .sorted { $0.key < $1.key }
            .compactMap { DataImageViewModel(
                image: $0.value,
                defaultStyle: nil,
                pressedStyle: nil,
                hoveredStyle: nil,
                disabledStyle: nil,
                layoutState: layoutState
            ) }

        let vm = CatalogImageGalleryViewModel(
            images: images,
            defaultStyle: nil,
            mainImageStyles: nil,
            controlButtonStyles: nil,
            indicatorStyle: nil,
            activeIndicatorStyle: nil,
            seenIndicatorStyle: nil,
            progressIndicatorContainer: nil,
            showIndicators: true,
            backwardImage: nil,
            forwardImage: nil,
            a11yLabel: nil,
            layoutState: layoutState,
            eventService: mockEventService
        )

        return EventTrackingContext(vm: vm, eventService: mockEventService, layoutState: layoutState)
    }

    func makeMockImages(count: Int) -> [String: CreativeImage] {
        var images: [String: CreativeImage] = [:]
        for i in 0..<count {
            images["catalogItemImage\(i)"] = CreativeImage(
                light: "https://example.com/gallery-\(i).png",
                dark: nil,
                alt: "Gallery \(i)",
                title: nil
            )
        }
        return images
    }
}

// MARK: - LayoutSchemaViewModel Factory

extension LayoutSchemaViewModel {
    static func makeCatalogImageGallery(
        layoutState: LayoutState,
        eventService: EventService,
        includeIndicatorContainer: Bool = true,
        indicatorAlignSelf: FlexAlignment? = nil,
        indicatorType: CatalogImageGalleryIndicatorType? = nil,
        counterIndicator: [BasicStateStylingBlock<CatalogImageGalleryCounterIndicatorStyles>]? = nil
    ) throws -> Self {
        let catalogItem = CatalogItem.mock(
            images: [
                "catalogItemImage0": CreativeImage(
                    light: "https://example.com/gallery-0.png",
                    dark: nil,
                    alt: "Gallery 0",
                    title: nil
                ),
                "catalogItemImage1": CreativeImage(
                    light: "https://example.com/gallery-1.png",
                    dark: nil,
                    alt: "Gallery 1",
                    title: nil
                ),
                "catalogItemImage2": CreativeImage(
                    light: "https://example.com/gallery-2.png",
                    dark: nil,
                    alt: "Gallery 2",
                    title: nil
                )
            ]
        )

        layoutState.items[LayoutState.activeCatalogItemKey] = catalogItem

        let transformer = LayoutTransformer(
            layoutPlugin: get_mock_layout_plugin(),
            layoutState: layoutState,
            eventService: eventService
        )

        let indicatorContainer: [BasicStateStylingBlock<CatalogImageGalleryIndicatorStyles>]?
        if includeIndicatorContainer {
            indicatorContainer = [BasicStateStylingBlock<CatalogImageGalleryIndicatorStyles>(
                default: CatalogImageGalleryIndicatorStyles(
                    container: ContainerStylingProperties(
                        justifyContent: .center,
                        alignItems: .center,
                        shadow: nil,
                        overflow: nil,
                        gap: 4,
                        blur: nil, opacity: nil
                    ),
                    background: nil,
                    border: nil,
                    dimension: nil,
                    flexChild: indicatorAlignSelf.map {
                        FlexChildStylingProperties(weight: nil, order: nil, alignSelf: $0)
                    },
                    spacing: nil
                ),
                pressed: nil,
                hovered: nil,
                focussed: nil,
                disabled: nil
            )]
        } else {
            indicatorContainer = nil
        }

        let galleryStyles = CatalogImageGalleryStyles(
            container: nil,
            background: nil,
            border: nil,
            dimension: nil,
            flexChild: nil,
            spacing: nil,
            text: nil
        )

        let elements = CatalogImageGalleryElements(
            own: [
                BasicStateStylingBlock(
                    default: galleryStyles,
                    pressed: nil,
                    hovered: nil,
                    focussed: nil,
                    disabled: nil
                )
            ],
            mainImage: nil,
            controlButton: nil,
            indicator: nil,
            activeIndicator: nil,
            seenIndicator: nil,
            progressIndicatorContainer: indicatorContainer,
            counterIndicator: counterIndicator
        )

        let galleryModel = CatalogImageGalleryModel<WhenPredicate>(
            styles: LayoutStyle(elements: elements, conditionalTransitions: nil),
            showIndicators: true,
            indicatorType: indicatorType,
            backwardImage: nil,
            forwardImage: nil,
            a11yLabel: nil
        )

        return LayoutSchemaViewModel.catalogImageGallery(
            try transformer.getCatalogImageGallery(
                model: galleryModel,
                context: .inner(.addToCart(catalogItem))
            )
        )
    }

    // MARK: - Snapshot Data URIs

    private static let redPNG =
        "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAADIAAAAyCAIAAACRXR/mAAAAQ0lEQVR4nO3OQQ0AIAwAsZlCAv4NTAwyuEeTCujsuUHzfaClpaWlpdWgpaVVoKWlVaClpVWgpaVVoKWlVaClpVUQbT3M8Aycbkr8QgAAAABJRU5ErkJggg=="
    private static let greenPNG =
        "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAADIAAAAyCAIAAACRXR/mAAAAQklEQVR4nO3OQQ0AIAwAscnBCFpnExnco0kFdM7eoPk+0NLS0tLSatDS0irQ0tIq0NLSKtDS0irQ0tIq0NLSKoi2HnBBh+eymnQ8AAAAAElFTkSuQmCC"
    private static let bluePNG =
        "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAADIAAAAyCAIAAACRXR/mAAAARElEQVR4nO3OMQ0AMAwDsPIu+I7A/uSwZACe2WuUH2hpaWlpaXXID7S0tLS0tDrkB1paWlpaWh3yAy0tLS0trQ75wc8Dq3ZsO5dwNeUAAAAASUVORK5CYII="
    private static let leftArrowPNG =
        "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAABgAAAAYCAYAAADgdz34AAAAaUlEQVR4nM3PQQoAIAhE0e5/6WoZYaXjF5qt8B+2Bq3PUS0zXgb0ZaVxHNjjKGDFMeAUR4BbPA284inAE5cBb1wCIvEwEI3/94GCSEAEkQEvkgI8SBp4IQhwQzDghKCAheDAjpQAK2LdBgy8nX9MqQgaAAAAAElFTkSuQmCC"
    private static let rightArrowPNG =
        "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAABgAAAAYCAYAAADgdz34AAAAaklEQVR4nM3PMQoAIAxDUe9/6ergIGK1aVIwa+E/2pozG/NuktlcOVCG2LZyQI6cACniATLkBkiQF0AjEYBCokAaQYAUggIw8tUHcBwBUvEokI5HACr+Auj4DZDEPUAWPwHS+A7I4yvAdjqikJ1/9GT7CgAAAABJRU5ErkJggg=="

    private static func snapshotImages(count: Int) -> [String: CreativeImage] {
        let allImages = [
            ("catalogItemImage0", redPNG, "Red"),
            ("catalogItemImage1", greenPNG, "Green"),
            ("catalogItemImage2", bluePNG, "Blue")
        ]
        var images: [String: CreativeImage] = [:]
        for i in 0..<min(count, allImages.count) {
            let (key, uri, alt) = allImages[i]
            images[key] = CreativeImage(light: uri, dark: uri, alt: alt, title: nil)
        }
        return images
    }

    // swiftlint:disable function_body_length
    static func makeCatalogImageGalleryForSnapshot(
        layoutState: LayoutState,
        eventService: EventService,
        imageCount: Int = 3,
        showIndicators: Bool = true,
        includeNavigationButtons: Bool = false,
        indicatorAlignSelf: FlexAlignment = .flexEnd,
        galleryBorderRadius: Float? = nil,
        galleryPadding: String? = nil,
        indicatorType: CatalogImageGalleryIndicatorType? = nil,
        counterIndicator: [BasicStateStylingBlock<CatalogImageGalleryCounterIndicatorStyles>]? = nil
    ) throws -> Self {
        let catalogItem = CatalogItem.mock(images: snapshotImages(count: imageCount))
        layoutState.items[LayoutState.activeCatalogItemKey] = catalogItem

        let transformer = LayoutTransformer(
            layoutPlugin: get_mock_layout_plugin(),
            layoutState: layoutState,
            eventService: eventService
        )

        // Indicator container
        let indicatorContainer: [BasicStateStylingBlock<CatalogImageGalleryIndicatorStyles>]? = showIndicators
            ? [BasicStateStylingBlock(
                default: CatalogImageGalleryIndicatorStyles(
                    container: ContainerStylingProperties(
                        justifyContent: .center, alignItems: .center,
                        shadow: nil, overflow: nil, gap: 8, blur: nil, opacity: nil
                    ),
                    background: BackgroundStylingProperties(
                        backgroundColor: ThemeColor(light: "#99000000", dark: "#99FFFFFF"), backgroundImage: nil
                    ),
                    border: BorderStylingProperties(borderRadius: 50, borderColor: nil, borderWidth: nil, borderStyle: nil),
                    dimension: nil,
                    flexChild: FlexChildStylingProperties(weight: nil, order: nil, alignSelf: indicatorAlignSelf),
                    spacing: SpacingStylingProperties(padding: "6px 12px", margin: "0px 0px 12px 0px", offset: nil)
                ),
                pressed: nil, hovered: nil, focussed: nil, disabled: nil
            )]
            : nil

        // Dot styles
        let indicatorDotStyle: [BasicStateStylingBlock<CatalogImageGalleryIndicatorStyles>]? = showIndicators
            ? [BasicStateStylingBlock(
                default: CatalogImageGalleryIndicatorStyles(
                    container: nil,
                    background: BackgroundStylingProperties(
                        backgroundColor: ThemeColor(light: "#99FFFFFF", dark: "#99555555"), backgroundImage: nil
                    ),
                    border: BorderStylingProperties(borderRadius: 50, borderColor: nil, borderWidth: nil, borderStyle: nil),
                    dimension: DimensionStylingProperties(
                        minWidth: nil, maxWidth: nil, width: .fixed(8),
                        minHeight: nil, maxHeight: nil, height: .fixed(8), rotateZ: nil
                    ),
                    flexChild: nil, spacing: nil
                ),
                pressed: nil, hovered: nil, focussed: nil, disabled: nil
            )]
            : nil

        let activeDotStyle: [BasicStateStylingBlock<CatalogImageGalleryIndicatorStyles>]? = showIndicators
            ? [BasicStateStylingBlock(
                default: CatalogImageGalleryIndicatorStyles(
                    container: nil,
                    background: BackgroundStylingProperties(
                        backgroundColor: ThemeColor(light: "#FFFFFF", dark: "#000000"), backgroundImage: nil
                    ),
                    border: BorderStylingProperties(borderRadius: 50, borderColor: nil, borderWidth: nil, borderStyle: nil),
                    dimension: DimensionStylingProperties(
                        minWidth: nil, maxWidth: nil, width: .fixed(10),
                        minHeight: nil, maxHeight: nil, height: .fixed(10), rotateZ: nil
                    ),
                    flexChild: nil, spacing: nil
                ),
                pressed: nil, hovered: nil, focussed: nil, disabled: nil
            )]
            : nil

        // Control button styles (for nav buttons)
        let controlButton: [BasicStateStylingBlock<CatalogImageGalleryStyles>]? = includeNavigationButtons
            ? [BasicStateStylingBlock(
                default: CatalogImageGalleryStyles(
                    container: nil,
                    background: BackgroundStylingProperties(
                        backgroundColor: ThemeColor(light: "#00000080", dark: "#FFFFFF80"), backgroundImage: nil
                    ),
                    border: BorderStylingProperties(borderRadius: 20, borderColor: nil, borderWidth: nil, borderStyle: nil),
                    dimension: nil, flexChild: nil,
                    spacing: SpacingStylingProperties(padding: "8px", margin: nil, offset: nil),
                    text: TextStylingProperties(
                        textColor: nil,
                        fontSize: 20,
                        fontFamily: nil,
                        fontWeight: nil,
                        lineHeight: nil,
                        horizontalTextAlign: nil,
                        baselineTextAlign: nil,
                        fontStyle: nil,
                        textTransform: nil,
                        letterSpacing: nil,
                        textDecoration: nil,
                        lineLimit: nil
                    )
                ),
                pressed: nil, hovered: nil, focussed: nil, disabled: nil
            )]
            : nil

        // Gallery own styles
        let borderStyle: BorderStylingProperties? = galleryBorderRadius.map {
            BorderStylingProperties(
                borderRadius: $0,
                borderColor: ThemeColor(light: "#DDDDDD", dark: "#444444"),
                borderWidth: "1",
                borderStyle: nil
            )
        }
        let spacingStyle: SpacingStylingProperties? = galleryPadding.map {
            SpacingStylingProperties(padding: $0, margin: nil, offset: nil)
        }

        let galleryStyles = CatalogImageGalleryStyles(
            container: nil,
            background: BackgroundStylingProperties(
                backgroundColor: ThemeColor(light: "#F5F5F5", dark: "#1A1A1A"), backgroundImage: nil
            ),
            border: borderStyle,
            dimension: nil, flexChild: nil,
            spacing: spacingStyle,
            text: nil
        )

        let elements = CatalogImageGalleryElements(
            own: [BasicStateStylingBlock(default: galleryStyles, pressed: nil, hovered: nil, focussed: nil, disabled: nil)],
            mainImage: nil,
            controlButton: controlButton,
            indicator: indicatorDotStyle,
            activeIndicator: activeDotStyle,
            seenIndicator: nil,
            progressIndicatorContainer: indicatorContainer,
            counterIndicator: counterIndicator
        )

        let backwardImage: CatalogImageGalleryThemedImageUrl? = includeNavigationButtons
            ? CatalogImageGalleryThemedImageUrl(light: leftArrowPNG, dark: leftArrowPNG)
            : nil
        let forwardImage: CatalogImageGalleryThemedImageUrl? = includeNavigationButtons
            ? CatalogImageGalleryThemedImageUrl(light: rightArrowPNG, dark: rightArrowPNG)
            : nil

        let galleryModel = CatalogImageGalleryModel<WhenPredicate>(
            styles: LayoutStyle(elements: elements, conditionalTransitions: nil),
            showIndicators: showIndicators,
            indicatorType: indicatorType,
            backwardImage: backwardImage,
            forwardImage: forwardImage,
            a11yLabel: "Product gallery"
        )

        return LayoutSchemaViewModel.catalogImageGallery(
            try transformer.getCatalogImageGallery(
                model: galleryModel,
                context: .inner(.addToCart(catalogItem))
            )
        )
    }
    // swiftlint:enable function_body_length
}
