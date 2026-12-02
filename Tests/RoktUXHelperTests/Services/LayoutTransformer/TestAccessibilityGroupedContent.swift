import XCTest
@testable import RoktUXHelper
import DcuiSchema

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

        guard case .dataImage(let logo) = children[0] else { return XCTFail("Expected a data image") }
        XCTAssertEqual(logo.accessibilityHidden, true)
        guard case .column(let column) = children[1] else { return XCTFail("Expected a column") }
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
        XCTAssertEqual(row.children?.count, 2)
        // A nested container combines too, so its text stays in the group's single label.
        guard case .column(let column) = row.children?[1] else { return XCTFail("Expected a nested column") }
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

    func test_hidden_static_image_has_no_alt_text() throws {
        let transformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: []))
        let url = StaticImageUrl(light: "https://example.com/logo.png", dark: nil)

        let hidden = try transformer.getStaticImage(
            StaticImageModel(styles: nil, alt: "Logo", title: nil, url: url, accessibilityHidden: true)
        )
        let shown = try transformer.getStaticImage(
            StaticImageModel(styles: nil, alt: "Logo", title: nil, url: url, accessibilityHidden: nil)
        )

        XCTAssertNil(hidden.alt)
        XCTAssertEqual(shown.alt, "Logo")
    }
}
