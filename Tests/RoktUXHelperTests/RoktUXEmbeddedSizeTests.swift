import DcuiSchema
import SwiftUI
import UIKit
import XCTest
@testable import RoktUXHelper

@available(iOS 15, *)
final class RoktUXEmbeddedSizeTests: XCTestCase {

    // MARK: - Fixtures

    /// Builds a v2 selection response embedding the given plugins JSON.
    private func makeExperienceResponse(pluginsJSON: String) -> String {
        """
        {
          "session_id": "test-session-id",
          "session_token": { "token": "session-token", "expires_at": 0 },
          "page_instance_guid": "test-page-instance-guid",
          "page_context": {
            "page_id": "test-page-id",
            "page_instance_guid": "test-page-instance-guid",
            "token": "context-token"
          },
          "plugins": \(pluginsJSON)
        }
        """
    }

    /// Extracts the plugins array (with a complete layout schema) from the
    /// embedded one-by-one fixture so the selection response renders.
    private func pluginsFromEmbeddedFixture() throws -> String {
        let data = ModelTestData.toData(jsonFilename: "embedded_onebyone")
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let plugins = try XCTUnwrap(json["plugins"])
        let pluginsData = try JSONSerialization.data(withJSONObject: plugins)
        return try XCTUnwrap(String(data: pluginsData, encoding: .utf8))
    }

    /// Renders an embedded layout into a mock loader and returns the loader once
    /// the size-change closure has been handed to it.
    private func loadEmbeddedLayout(
        onEmbeddedSizeChange: @escaping (String, CGFloat) -> Void
    ) throws -> MockLayoutLoader {
        let response = makeExperienceResponse(pluginsJSON: try pluginsFromEmbeddedFixture())
        let pageModel = try XCTUnwrap(RoktUX.parseExperience(response)?.pageModel)
        let layoutLoader = MockLayoutLoader()

        let loaderInvoked = expectation(description: "layout loader invoked")
        layoutLoader.onLoad = { loaderInvoked.fulfill() }

        RoktUX().loadLayout(
            pageModel: pageModel,
            defaultLayoutLoader: layoutLoader,
            onEmbeddedSizeChange: onEmbeddedSizeChange,
            onRoktUXEvent: { _ in },
            onRoktPlatformEvent: { _ in },
            onPluginViewStateChange: { _ in }
        )

        // Generous timeout: the first layout render on a cold simulator can be slow.
        wait(for: [loaderInvoked], timeout: 30)
        return layoutLoader
    }

    // MARK: - Embedded size rounding

    /// The height written to the embedded view's constraint and the height published to
    /// the host must be the same value. A host that constrains the view to the published
    /// height would otherwise conflict with our own constraint by a fraction of a point.
    func test_embeddedSizeChange_publishedHeightMatchesAppliedHeight() throws {
        var publishedHeights: [CGFloat] = []
        let layoutLoader = try loadEmbeddedLayout { _, height in publishedHeights.append(height) }
        let onSizeChanged = try XCTUnwrap(layoutLoader.capturedOnSizeChanged)

        for size in [163.5, 163.01, 99.999, 250, 0] as [CGFloat] {
            onSizeChanged(size)
        }

        XCTAssertEqual(layoutLoader.appliedHeights, publishedHeights)
    }

    /// Fractional heights round up, so the embedded content is never given less room
    /// than it measured.
    func test_embeddedSizeChange_roundsFractionalHeightsUp() throws {
        var publishedHeights: [CGFloat] = []
        let layoutLoader = try loadEmbeddedLayout { _, height in publishedHeights.append(height) }
        let onSizeChanged = try XCTUnwrap(layoutLoader.capturedOnSizeChanged)

        for size in [163.5, 163.01, 99.999, 250, 0] as [CGFloat] {
            onSizeChanged(size)
        }

        XCTAssertEqual(publishedHeights, [164, 164, 100, 250, 0])
    }

    /// A non-finite height must reach neither the embedded view's constraint nor the host:
    /// UIKit raises an exception for a non-finite constraint constant, which stops the app.
    func test_embeddedSizeChange_ignoresNonFiniteHeights() throws {
        var publishedHeights: [CGFloat] = []
        let layoutLoader = try loadEmbeddedLayout { _, height in publishedHeights.append(height) }
        let onSizeChanged = try XCTUnwrap(layoutLoader.capturedOnSizeChanged)

        for size in [.infinity, -.infinity, .nan, 120] as [CGFloat] {
            onSizeChanged(size)
        }

        XCTAssertEqual(publishedHeights, [120])
        XCTAssertEqual(layoutLoader.appliedHeights, [120])
    }

    func test_layoutUIView_updateEmbeddedSize_ignoresNonFiniteHeights() {
        let layoutView = RoktLayoutUIView(frame: .zero)
        layoutView.load(onSizeChanged: { _ in }, injectedView: { Text("Embedded") })
        layoutView.updateEmbeddedSize(120)

        for size in [.infinity, -.infinity, .nan] as [CGFloat] {
            layoutView.updateEmbeddedSize(size)
        }

        let heightConstraint = layoutView.constraints.first { $0.firstAttribute == .height && $0.secondItem == nil }
        XCTAssertEqual(heightConstraint?.constant, 120)
    }

    @MainActor
    func test_layoutUIView_clipsToBoundsByDefaultAndOnLoad() throws {
        let frameView = RoktLayoutUIView(frame: .zero)
        XCTAssertTrue(frameView.clipsToBounds)

        let convenienceView = RoktLayoutUIView(
            experienceResponse: "",
            location: "slot",
            onUXEvent: nil,
            onPlatformEvent: nil
        )
        XCTAssertTrue(convenienceView.clipsToBounds)

        let container = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 400))
        frameView.translatesAutoresizingMaskIntoConstraints = false
        frameView.clipsToBounds = false
        container.addSubview(frameView)
        NSLayoutConstraint.activate([
            frameView.topAnchor.constraint(equalTo: container.topAnchor),
            frameView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            frameView.trailingAnchor.constraint(equalTo: container.trailingAnchor)
        ])

        frameView.load(onSizeChanged: { _ in }, injectedView: { Text("Embedded") })
        let hostedView = try XCTUnwrap(frameView.roktEmbeddedSwiftUIView)

        XCTAssertTrue(frameView.clipsToBounds)
        XCTAssertTrue(hostedView.clipsToBounds)

        for size in [CGSize(width: 320, height: 120), CGSize(width: 240, height: 80)] {
            container.frame.size.width = size.width
            frameView.updateEmbeddedSize(size.height)
            container.layoutIfNeeded()

            XCTAssertEqual(frameView.bounds.size, size)
            XCTAssertEqual(hostedView.frame, frameView.bounds)
            XCTAssertTrue(frameView.clipsToBounds)
            XCTAssertTrue(hostedView.clipsToBounds)
            XCTAssertNil(frameView.hitTest(CGPoint(x: size.width + 20, y: size.height + 20), with: nil))
            XCTAssertNotNil(frameView.hitTest(CGPoint(x: size.width/2, y: size.height/2), with: nil))
        }
    }

    func test_clippedVisibilityBounds_intersectsScreenWithEmbeddedSlot() {
        let screen = CGRect(x: 0, y: 0, width: 390, height: 844)
        let slot = CGRect(x: 0, y: 100, width: 390, height: 120)

        XCTAssertEqual(screen.clippedVisibilityBounds(slotBounds: nil), screen)

        let visibleBounds = screen.clippedVisibilityBounds(slotBounds: slot)
        XCTAssertEqual(visibleBounds, slot)

        let shiftedOffer = CGRect(x: 0, y: 200, width: 390, height: 120)
        XCTAssertEqual(visibleBounds.intersectPercent(of: shiftedOffer), 20.0/120.0, accuracy: 0.0001)

        let fullyDisplacedOffer = CGRect(x: 0, y: 300, width: 390, height: 120)
        XCTAssertEqual(visibleBounds.intersectPercent(of: fullyDisplacedOffer), 0)

        let partiallyOffscreenSlot = CGRect(x: 0, y: 780, width: 390, height: 120)
        XCTAssertEqual(
            screen.clippedVisibilityBounds(slotBounds: partiallyOffscreenSlot),
            CGRect(x: 0, y: 780, width: 390, height: 64)
        )
    }

    @MainActor
    func test_becomingViewed_suppressesVisibilityWhenOfferOffsetMovesOutsideClippedSlot() {
        let slot = CGRect(x: 0, y: 0, width: 320, height: 120)

        func renderAndMeasureViewed(offset: String?, waitDuration: TimeInterval) -> Bool {
            var appeared = false
            var viewed = false
            let content = Color.clear
                .frame(width: 320, height: 120)
                .applyLayoutModifier(
                    verticalAlignmentProperty: .top,
                    horizontalAlignmentProperty: .start,
                    spacing: SpacingStylingProperties(padding: nil, margin: nil, offset: offset),
                    dimension: nil,
                    flex: nil,
                    border: nil,
                    background: nil,
                    parent: .column,
                    parentWidth: .constant(320),
                    parentHeight: .constant(120),
                    parentOverride: nil,
                    defaultHeight: .wrapContent,
                    defaultWidth: .wrapContent,
                    imageLoader: nil
                )
                .onAppear { appeared = true }
                .onBecomingViewed { visibilityInfo in
                    if visibilityInfo.isInViewAndCorrectSize {
                        viewed = true
                    }
                }
                .frame(width: 320, height: 120)
                .clipped()
                .environment(\.embeddedSlotClipBounds, slot)

            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 400))
            window.rootViewController = UIHostingController(rootView: VStack(spacing: 0) {
                content
                Spacer(minLength: 0)
            }
            .ignoresSafeArea())
            window.makeKeyAndVisible()
            defer {
                window.isHidden = true
                window.rootViewController = nil
            }

            let appearDeadline = Date().addingTimeInterval(2.0)
            while !appeared, Date() < appearDeadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            }
            XCTAssertTrue(appeared)

            let deadline = Date().addingTimeInterval(waitDuration)
            while !viewed, Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            }
            return viewed
        }

        XCTAssertTrue(renderAndMeasureViewed(offset: nil, waitDuration: 5.0))
        XCTAssertTrue(renderAndMeasureViewed(offset: "0 10", waitDuration: 5.0))
        XCTAssertFalse(renderAndMeasureViewed(offset: "0 70", waitDuration: 1.5))
        XCTAssertFalse(renderAndMeasureViewed(offset: "0 300", waitDuration: 1.5))
    }

    @MainActor
    func test_becomingViewed_marksPartiallyOffscreenEmbeddedWrapperObscured() {
        let screenWidth = UIScreen.main.bounds.width
        let slot = CGRect(x: 0, y: 0, width: screenWidth, height: 120)
        var appeared = false
        var viewed = false

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: screenWidth, height: 400))
        window.rootViewController = UIHostingController(rootView: VStack(spacing: 0) {
            HStack(spacing: 0) {
                Color.clear.frame(width: screenWidth - 180, height: 120)
                Color.clear
                    .frame(width: 320, height: 120)
                    .onAppear { appeared = true }
                    .onBecomingViewed { visibilityInfo in
                        if visibilityInfo.isInViewAndCorrectSize {
                            viewed = true
                        }
                    }
            }
            .frame(width: screenWidth, height: 120, alignment: .leading)
            .clipped()
            .environment(\.embeddedSlotClipBounds, slot)
            Spacer(minLength: 0)
        }
        .ignoresSafeArea())
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        let appearDeadline = Date().addingTimeInterval(2.0)
        while !appeared, Date() < appearDeadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertTrue(appeared)

        let deadline = Date().addingTimeInterval(1.5)
        while !viewed, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertFalse(viewed)
    }

    @MainActor
    func test_embeddedComponent_clipsOverflowingInteractiveControlsToSlotBounds() {
        func makeOverflowingLayout(
            margin: String?,
            offset: String?,
            layoutState: LayoutState,
            eventService: MockEventService
        ) -> LayoutSchemaViewModel {
            let label = LayoutSchemaViewModel.basicText(
                BasicTextViewModel(
                    value: "Offer CTA",
                    defaultStyle: nil,
                    pressedStyle: nil,
                    hoveredStyle: nil,
                    disabledStyle: nil,
                    layoutState: layoutState,
                    diagnosticService: nil
                )
            )
            let style = CreativeResponseStyles(
                container: nil,
                background: nil,
                border: nil,
                dimension: DimensionStylingProperties(
                    minWidth: nil,
                    maxWidth: nil,
                    width: .fixed(320),
                    minHeight: nil,
                    maxHeight: nil,
                    height: .fixed(80),
                    rotateZ: nil
                ),
                flexChild: nil,
                spacing: SpacingStylingProperties(padding: nil, margin: margin, offset: offset)
            )
            let responseOption = RoktUXResponseOption(
                id: "response-1",
                action: nil,
                instanceGuid: "instance-1",
                signalType: .signalResponse,
                shortLabel: "Continue",
                longLabel: nil,
                shortSuccessLabel: nil,
                isPositive: true,
                url: nil,
                responseJWTToken: "jwt-token"
            )
            let responseModel = CreativeResponseViewModel(
                children: [label],
                responseKey: .positive,
                responseOptions: responseOption,
                openLinks: nil,
                layoutState: layoutState,
                eventService: eventService,
                defaultStyle: [style],
                pressedStyle: nil,
                hoveredStyle: nil,
                disabledStyle: nil
            )
            return .creativeResponse(responseModel)
        }

        func assertOutsideTapReachesAdjacentHost(margin: String?, offset: String?) {
            let adjacentButton = UIButton(type: .custom)
            var adjacentTapCount = 0
            adjacentButton.addAction(UIAction { _ in adjacentTapCount += 1 }, for: .touchUpInside)

            let layoutState = LayoutState()
            let eventService = MockEventService()
            let layout = makeOverflowingLayout(
                margin: margin,
                offset: offset,
                layoutState: layoutState,
                eventService: eventService
            )

            var loaded = false
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 300))
            window.rootViewController = UIHostingController(rootView: VStack(spacing: 0) {
                HostButtonRepresentable(button: adjacentButton)
                    .frame(width: 320, height: 80)
                EmbeddedComponent(
                    layout: layout,
                    layoutState: layoutState,
                    eventService: eventService,
                    onLoad: { loaded = true },
                    onSizeChange: nil
                )
                .frame(width: 320, height: 80, alignment: .top)
                Spacer(minLength: 0)
            }
            .ignoresSafeArea())
            window.makeKeyAndVisible()
            defer {
                window.isHidden = true
                window.rootViewController = nil
            }

            let loadDeadline = Date().addingTimeInterval(5.0)
            while !loaded, Date() < loadDeadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            }
            XCTAssertTrue(loaded)
            window.layoutIfNeeded()

            let outsideHit = window.hitTest(CGPoint(x: 160, y: 40), with: nil)
            XCTAssertTrue(outsideHit === adjacentButton)
            (outsideHit as? UIControl)?.sendActions(for: .touchUpInside)
            XCTAssertEqual(adjacentTapCount, 1)
            XCTAssertFalse(eventService.signalActivationEventCalled)
            XCTAssertFalse(eventService.signalResponseEventCalled)

            let insideHit = window.hitTest(CGPoint(x: 160, y: 90), with: nil)
            XCTAssertNotNil(insideHit)
            XCTAssertFalse(insideHit === adjacentButton)
        }

        assertOutsideTapReachesAdjacentHost(margin: nil, offset: "0 -60")
        assertOutsideTapReachesAdjacentHost(margin: "-60 0 0 0", offset: nil)
    }
}

@available(iOS 15, *)
private struct HostButtonRepresentable: UIViewRepresentable {
    let button: UIButton

    func makeUIView(context: Context) -> UIButton {
        button
    }

    func updateUIView(_ uiView: UIButton, context: Context) {}
}

@available(iOS 15, *)
private final class MockLayoutLoader: LayoutLoader {
    var onLoad: (() -> Void)?
    private(set) var capturedOnSizeChanged: ((CGFloat) -> Void)?
    private(set) var appliedHeights: [CGFloat] = []

    func load<Content: View>(
        onSizeChanged: @escaping ((CGFloat) -> Void),
        @ViewBuilder injectedView: @escaping () -> Content
    ) {
        capturedOnSizeChanged = onSizeChanged
        onLoad?()
    }

    func updateEmbeddedSize(_ size: CGFloat) {
        appliedHeights.append(size)
    }

    func closeEmbedded() {}
}
