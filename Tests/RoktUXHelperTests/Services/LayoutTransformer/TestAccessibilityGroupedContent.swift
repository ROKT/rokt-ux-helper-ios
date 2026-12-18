import XCTest
import SwiftUI
@testable import RoktUXHelper
import DcuiSchema
import Darwin

/// Grouped text and images, and images hidden from screen readers. Uses the fixture helpers of
/// `TestLayoutTransformer`.
@available(iOS 15, *)
extension TestLayoutTransformer {

    private var groupJSON: String { """
    {
        "type": "AccessibilityGrouped",
        "node": {
            "child": {
                "type": "Row",
                "node": {
                    "children": [
                        { "type": "DataImage", "node": { "imageKey": "creativeImage", "accessibilityHidden": true } },
                        {
                            "type": "Column",
                            "node": {
                                "children": [
                                    { "type": "BasicText", "node": { "value": "Title" } },
                                    { "type": "StaticImage", "node": { "url": { "light": "https://example.com/badge.png" }, "alt": "Badge" } }
                                ]
                            }
                        }
                    ]
                }
            }
        }
    }
    """
    }

    func test_group_with_text_and_images_decodes_and_converts_to_layout_nodes() throws {
        let layout = try JSONDecoder().decode(LayoutSchemaModel.self, from: Data(groupJSON.utf8))
        guard case .accessibilityGrouped(let group) = layout, case .row(let row) = group.child else {
            return XCTFail("Expected a grouped row")
        }

        let children = row.children.map(\.layoutSchemaModel)
        XCTAssertEqual(children.count, 2)
        guard children.count == 2 else { return }

        guard case .dataImage(let logo) = children[0] else { return XCTFail("Expected a data image") }
        XCTAssertEqual(logo.accessibilityHidden, true)
        guard case .column(let column) = children[1] else { return XCTFail("Expected a column") }
        XCTAssertEqual(column.children.count, 2)
        guard column.children.count == 2 else { return }
        guard case .basicText = column.children[0] else { return XCTFail("Expected text") }
        guard case .staticImage = column.children[1] else { return XCTFail("Expected a static image") }
    }

    func test_group_with_text_and_images_transforms_to_a_grouped_row() throws {
        let layout = try JSONDecoder().decode(LayoutSchemaModel.self, from: Data(groupJSON.utf8))
        let image = CreativeImage(light: "https://example.com/logo.png", dark: nil, alt: "Acme logo", title: nil)
        let offer = get_offer_with_images(["creativeImage": image])
        let transformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: []))

        let viewModel = try transformer.transform(layout, context: .inner(.generic(offer)))

        guard case .row(let row) = viewModel else { return XCTFail("Expected a row") }
        XCTAssertTrue(row.accessibilityGrouped)
        let rowChildren = try XCTUnwrap(row.children)
        XCTAssertEqual(rowChildren.count, 2)
        guard rowChildren.count == 2 else { return }
        // A nested container combines too, so its text stays in the group's single label.
        guard case .column(let column) = rowChildren[1] else { return XCTFail("Expected a nested column") }
        XCTAssertTrue(column.accessibilityGrouped)
    }

    func test_container_under_a_condition_in_a_group_is_grouped() throws {
        let json = """
        {
            "type": "AccessibilityGrouped",
            "node": {
                "child": {
                    "type": "Row",
                    "node": {
                        "children": [
                            {
                                "type": "When",
                                "node": {
                                    "predicates": [],
                                    "children": [
                                        {
                                            "type": "Column",
                                            "node": { "children": [ { "type": "BasicText", "node": { "value": "Title" } } ] }
                                        }
                                    ]
                                }
                            }
                        ]
                    }
                }
            }
        }
        """
        let layout = try JSONDecoder().decode(LayoutSchemaModel.self, from: Data(json.utf8))
        let transformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: []))

        let viewModel = try transformer.transform(layout, context: .inner(.generic(get_offer_with_images([:]))))

        guard case .row(let row) = viewModel, case .when(let condition) = row.children?.first else {
            return XCTFail("Expected a grouped row holding a condition")
        }
        guard case .column(let column) = condition.children?.first else { return XCTFail("Expected a column") }
        XCTAssertTrue(column.accessibilityGrouped)
    }

    func test_grouped_when_with_visual_hide_is_rejected() throws {
        let transformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: []))
        let offer = get_offer_with_images([:])
        for hide in ["functionally", "visually"] {
            let json = """
            {
                "type": "AccessibilityGrouped",
                "node": {
                    "child": {
                        "type": "Row",
                        "node": {
                            "children": [
                                {
                                    "type": "When",
                                    "node": {
                                        "hide": "\(hide)",
                                        "predicates": [],
                                        "children": [
                                            { "type": "BasicText", "node": { "value": "Title" } }
                                        ]
                                    }
                                }
                            ]
                        }
                    }
                }
            }
            """
            let layout = try JSONDecoder().decode(LayoutSchemaModel.self, from: Data(json.utf8))
            if hide == "functionally" {
                let viewModel = try transformer.transform(layout, context: .inner(.generic(offer)))
                guard case .row(let row) = viewModel,
                      case .when(let condition) = row.children?.first,
                      case .basicText = condition.children?.first else {
                    return XCTFail("Expected a grouped row preserving the conditional text")
                }
            } else {
                XCTAssertThrowsError(try transformer.transform(layout, context: .inner(.generic(offer)))) { error in
                    guard case LayoutTransformerError.unsupportedFeature = error else {
                        return XCTFail("Expected unsupportedFeature, got \(error)")
                    }
                }
            }
        }
    }

    func test_hidden_data_image_is_skipped_by_screen_readers() throws {
        let image = CreativeImage(light: "https://example.com/logo.png", dark: nil, alt: "Acme logo", title: nil)
        let offer = get_offer_with_images(["creativeImage": image])
        let transformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: []))

        let hidden = try transformer.getDataImage(
            DataImageModel<WhenPredicate>(styles: nil, imageKey: "creativeImage", accessibilityHidden: true),
            context: .inner(.generic(offer))
        )
        let shown = try transformer.getDataImage(
            DataImageModel<WhenPredicate>(styles: nil, imageKey: "creativeImage", accessibilityHidden: nil),
            context: .inner(.generic(offer))
        )

        XCTAssertTrue(hidden.accessibilityHidden)
        XCTAssertFalse(shown.accessibilityHidden)
    }

    // Static images carry the flag to the view, as data images do, rather than dropping their alt.
    func test_hidden_static_image_is_skipped_by_screen_readers() throws {
        let transformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: []))
        let url = StaticImageUrl(light: "https://example.com/logo.png", dark: nil)

        let hidden = try transformer.getStaticImage(
            StaticImageModel(styles: nil, alt: "Logo", title: nil, url: url, accessibilityHidden: true)
        )
        let shown = try transformer.getStaticImage(
            StaticImageModel(styles: nil, alt: "Logo", title: nil, url: url, accessibilityHidden: nil)
        )

        XCTAssertTrue(hidden.accessibilityHidden)
        XCTAssertFalse(shown.accessibilityHidden)
        XCTAssertEqual(shown.alt, "Logo")
    }

    // What VoiceOver gets, not just the flags: the real views in a window, walked the way an
    // assistive technology walks them. The group must read as one element whose label holds the
    // nested text and the badge, and the hidden logo must not be read at all.
    @MainActor
    func test_hosted_group_reads_as_one_element_without_the_hidden_logo() throws {
        let restoreAutomation = try Self.enableAccessibilityAutomation()
        defer { restoreAutomation() }
        let pixel = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC"
        let json = groupJSON.replacingOccurrences(of: "https://example.com/badge.png", with: pixel)
        let layout = try JSONDecoder().decode(LayoutSchemaModel.self, from: Data(json.utf8))
        let image = CreativeImage(light: pixel, dark: pixel, alt: "Acme logo", title: nil)
        let transformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: []))
        let viewModel = try transformer.transform(
            layout,
            context: .inner(.generic(get_offer_with_images(["creativeImage": image])))
        )

        let screen = GlobalScreenSize()
        screen.width = 320
        let root = LayoutSchemaComponent(config: .init(parent: .column, position: nil), layout: viewModel,
                                         parentWidth: .constant(320), parentHeight: .constant(nil),
                                         styleState: .constant(.default))
            .frame(width: 320, alignment: .topLeading)
            .environmentObject(screen)
        let host = UIHostingController(rootView: root)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 640))
        window.overrideUserInterfaceStyle = .light
        window.rootViewController = host
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        var labels: [String] = []
        let settled = expectation(for: NSPredicate { _, _ in
            window.layoutIfNeeded()
            labels = Self.accessibilityElementLabels(in: host.view)
            return labels.contains { $0.contains("Title") }
        }, evaluatedWith: nil)
        wait(for: [settled], timeout: 3)

        XCTAssertEqual(labels.count, 1, "Expected one element, got \(labels)")
        let label = try XCTUnwrap(labels.first)
        XCTAssertTrue(label.contains("Title"), label)
        XCTAssertTrue(label.contains("Badge"), label)
        XCTAssertFalse(label.contains("Acme logo"), label)
    }

    /// SwiftUI only builds its accessibility tree once an assistive technology is running, so on a
    /// fresh simulator (as on CI) the hosted views expose no elements. Turn on accessibility
    /// automation for the test process, as UI test runners and AccessibilitySnapshot do, and
    /// return a closure that restores the previous state.
    private static func enableAccessibilityAutomation() throws -> () -> Void {
        typealias GetEnabled = @convention(c) () -> UInt8
        typealias SetEnabled = @convention(c) (Bool) -> Void
        guard let handle = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW) else {
            throw XCTSkip("Accessibility automation is not available on this platform")
        }
        guard let getSymbol = dlsym(handle, "_AXSAutomationEnabled"),
              let setSymbol = dlsym(handle, "_AXSSetAutomationEnabled") else {
            dlclose(handle)
            throw XCTSkip("Accessibility automation is not available on this platform")
        }
        let getEnabled = unsafeBitCast(getSymbol, to: GetEnabled.self)
        let setEnabled = unsafeBitCast(setSymbol, to: SetEnabled.self)
        let previousEnabled = getEnabled() != 0
        setEnabled(true)
        return {
            setEnabled(previousEnabled)
            dlclose(handle)
        }
    }

    /// The labels of the elements an assistive technology would visit, in order.
    private static func accessibilityElementLabels(in object: NSObject) -> [String] {
        if object.isAccessibilityElement {
            return [object.accessibilityLabel ?? ""]
        }
        if object.accessibilityElementsHidden { return [] }
        var children: [NSObject] = (object.accessibilityElements as? [NSObject]) ?? []
        if children.isEmpty {
            let count = object.accessibilityElementCount()
            if count != NSNotFound, count > 0 {
                children = (0..<count).compactMap { object.accessibilityElement(at: $0) as? NSObject }
            }
        }
        if children.isEmpty, let view = object as? UIView {
            children = view.subviews.filter { !$0.isHidden }
        }
        return children.flatMap { accessibilityElementLabels(in: $0) }
    }
}
