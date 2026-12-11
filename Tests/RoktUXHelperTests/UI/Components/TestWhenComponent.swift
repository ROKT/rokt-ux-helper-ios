import DcuiSchema
import SwiftUI
import XCTest
@testable import RoktUXHelper

@available(iOS 15, *)
@MainActor
final class TestWhenComponent: XCTestCase {
    func test_initially_false_predicate_with_absent_or_zero_fade_out_does_not_mount_child() throws {
        let transitions: [WhenTransition?] = [
            nil,
            WhenTransition(inTransition: nil, outTransition: [.fadeOut(FadeOutTransitionSettings(duration: 0))])
        ]
        for transition in transitions {
            let scene = try mountWhen(width: 300, transition: transition)
            defer { scene.tearDown() }
            drainMainRunLoop(seconds: 0.05)
            scene.window.layoutIfNeeded()
            XCTAssertNil(scene.firstInline())
            scene.screen.width = 500
            waitForCondition(in: scene) { $0.firstInline() != nil }
            XCTAssertNotNil(scene.firstInline())
            scene.screen.width = 300
            waitForCondition(in: scene) { $0.firstInline() == nil }
            XCTAssertNil(scene.firstInline())
        }
    }

    func test_true_to_false_predicate_with_absent_or_zero_fade_out_unmounts_child() throws {
        let transitions: [WhenTransition?] = [
            nil,
            WhenTransition(inTransition: nil, outTransition: [.fadeOut(FadeOutTransitionSettings(duration: 0))])
        ]
        for transition in transitions {
            let scene = try mountWhen(width: 500, transition: transition)
            defer { scene.tearDown() }
            waitForCondition(in: scene) { $0.firstInline() != nil }
            scene.screen.width = 300
            waitForCondition(in: scene) { $0.firstInline() == nil }
            XCTAssertNil(scene.firstInline())
        }
    }

    func test_true_to_false_predicate_with_positive_fade_out_keeps_child_until_fade_completes() throws {
        let transition = WhenTransition(
            inTransition: nil,
            outTransition: [.fadeOut(FadeOutTransitionSettings(duration: 500))]
        )
        let scene = try mountWhen(width: 500, transition: transition)
        defer { scene.tearDown() }
        waitForCondition(in: scene) { $0.firstInline() != nil }
        scene.screen.width = 300
        drainMainRunLoop(seconds: 0.05)
        scene.window.layoutIfNeeded()
        XCTAssertNotNil(scene.firstInline())
        waitForCondition(in: scene) { $0.firstInline() == nil }
        XCTAssertNil(scene.firstInline())
    }

    func test_switching_zero_fade_branches_never_mounts_overlapping_children() throws {
        let transitions: [WhenTransition?] = [
            nil,
            WhenTransition(inTransition: nil, outTransition: [.fadeOut(FadeOutTransitionSettings(duration: 0))])
        ]
        for transition in transitions {
            let scene = try mountSwitchingBranches(
                width: 500,
                wideTransition: transition,
                narrowTransition: transition
            )
            defer { scene.tearDown() }
            waitForCondition(in: scene) { $0.mountedInlineTexts() == ["Wide"] }
            XCTAssertEqual(scene.maxMountedInlineCount, 1)

            scene.screen.width = 300
            scene.window.layoutIfNeeded()
            scene.recordSnapshot()
            waitForCondition(in: scene) { $0.mountedInlineTexts() == ["Narrow"] }
            XCTAssertEqual(scene.mountedInlineTexts(), ["Narrow"])
            XCTAssertEqual(scene.maxMountedInlineCount, 1)

            scene.screen.width = 500
            scene.window.layoutIfNeeded()
            scene.recordSnapshot()
            waitForCondition(in: scene) { $0.mountedInlineTexts() == ["Wide"] }
            XCTAssertEqual(scene.mountedInlineTexts(), ["Wide"])
            XCTAssertEqual(scene.maxMountedInlineCount, 1)
        }
    }

    func test_switching_positive_fade_branches_overlaps_until_fade_completes() throws {
        let positiveFade = WhenTransition(
            inTransition: nil,
            outTransition: [.fadeOut(FadeOutTransitionSettings(duration: 500))]
        )
        let scene = try mountSwitchingBranches(
            width: 500,
            wideTransition: positiveFade,
            narrowTransition: nil
        )
        defer { scene.tearDown() }
        waitForCondition(in: scene) { $0.mountedInlineTexts() == ["Wide"] }
        XCTAssertEqual(scene.maxMountedInlineCount, 1)

        scene.screen.width = 300
        drainMainRunLoop(seconds: 0.05)
        scene.window.layoutIfNeeded()
        scene.recordSnapshot()
        XCTAssertEqual(Set(scene.mountedInlineTexts()), ["Wide", "Narrow"])
        waitForCondition(in: scene) { $0.mountedInlineTexts() == ["Narrow"] }
        XCTAssertEqual(scene.mountedInlineTexts(), ["Narrow"])
        XCTAssertEqual(scene.maxMountedInlineCount, 2)
    }

    private func makeWhenModel(
        text: String,
        predicate: BreakpointPredicate,
        transition: WhenTransition?,
        state: LayoutState
    ) throws -> WhenViewModel {
        let transformer = ProductCarouselIntegrationFixture.transformer(slots: [], state: state)
        let schema = try JSONDecoder().decode(
            InlineContainerModel<InlineChildren, WhenPredicate>.self,
            from: Data(#"{"children":[{"type":"BasicText","node":{"value":"\#(text)"}}]}"#.utf8)
        )
        let inline = try transformer.getInlineContainer(schema, context: .outer([]))
        return WhenViewModel(
            children: [.inlineContainer(inline)],
            predicates: [.breakpoint(predicate)],
            transition: transition,
            offers: [],
            globalBreakPoints: ["wide": 400],
            layoutState: state
        )
    }

    private func mountWhen(width: CGFloat, transition: WhenTransition?) throws -> Scene {
        let state = LayoutState()
        let whenModel = try makeWhenModel(
            text: "Branch",
            predicate: BreakpointPredicate(condition: .isAbove, value: "wide"),
            transition: transition,
            state: state
        )
        return mount(width: width, models: [whenModel])
    }

    private func mountSwitchingBranches(
        width: CGFloat,
        wideTransition: WhenTransition?,
        narrowTransition: WhenTransition?
    ) throws -> Scene {
        let state = LayoutState()
        let wideModel = try makeWhenModel(
            text: "Wide",
            predicate: BreakpointPredicate(condition: .isAbove, value: "wide"),
            transition: wideTransition,
            state: state
        )
        let narrowModel = try makeWhenModel(
            text: "Narrow",
            predicate: BreakpointPredicate(condition: .isBelow, value: "wide"),
            transition: narrowTransition,
            state: state
        )
        return mount(width: width, models: [wideModel, narrowModel])
    }

    private func mount(width: CGFloat, models: [WhenViewModel]) -> Scene {
        let screen = GlobalScreenSize()
        screen.width = width
        screen.height = 900
        let mounted = expectation(description: "When component mounted")
        let root = VStack {
            ForEach(models) { whenModel in
                LayoutSchemaComponent(
                    config: .init(parent: .column, position: nil),
                    layout: .when(whenModel),
                    parentWidth: .constant(width),
                    parentHeight: .constant(nil),
                    styleState: .constant(.default)
                )
            }
        }
            .frame(width: width, alignment: .topLeading)
            .environmentObject(screen)
            .onAppear { DispatchQueue.main.async { mounted.fulfill() } }
        let host = ObservingHostingController(rootView: AnyView(root))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 900))
        let scene = Scene(window: window, screen: screen)
        host.onLayout = { [weak scene] in
            scene?.recordSnapshot()
        }
        window.rootViewController = host
        window.isHidden = false
        host.view.layoutIfNeeded()
        wait(for: [mounted], timeout: 3)
        window.layoutIfNeeded()
        scene.recordSnapshot()
        return scene
    }

    private func waitForCondition(in scene: Scene, matching condition: @escaping (Scene) -> Bool) {
        let ready = expectation(for: NSPredicate { _, _ in
            scene.window.layoutIfNeeded()
            scene.recordSnapshot()
            return condition(scene)
        }, evaluatedWith: nil)
        wait(for: [ready], timeout: 3)
    }

    private func drainMainRunLoop(seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    @MainActor
    private final class ObservingHostingController: UIHostingController<AnyView> {
        var onLayout: (() -> Void)?

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            onLayout?()
        }
    }

    @MainActor
    private final class Scene {
        let window: UIWindow
        let screen: GlobalScreenSize
        private(set) var maxMountedInlineCount = 0

        init(window: UIWindow, screen: GlobalScreenSize) {
            self.window = window
            self.screen = screen
        }

        func firstInline() -> InlineTextView? {
            allInlines().first
        }

        func allInlines() -> [InlineTextView] {
            var result: [InlineTextView] = []
            func collect(_ view: UIView) {
                if let inline = view as? InlineTextView {
                    result.append(inline)
                }
                for subview in view.subviews {
                    collect(subview)
                }
            }
            collect(window)
            return result
        }

        func mountedInlineTexts() -> [String] {
            allInlines().map { $0.text ?? "" }
        }

        func recordSnapshot() {
            let count = allInlines().count
            if count > maxMountedInlineCount {
                maxMountedInlineCount = count
            }
        }

        func tearDown() {
            (window.rootViewController as? ObservingHostingController)?.onLayout = nil
            window.isHidden = true
            window.rootViewController = nil
        }
    }
}
