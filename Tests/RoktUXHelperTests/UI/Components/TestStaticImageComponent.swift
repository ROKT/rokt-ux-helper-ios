import XCTest
import SwiftUI
import ViewInspector
import DcuiSchema
@testable import RoktUXHelper
import SnapshotTesting

@available(iOS 15.0, *)
final class TestStaticImageComponent: XCTestCase {

    enum LayoutName {
        case staticImage, emptyUrl, withAlt
    }

    func test_static_image() throws {

        let view = TestPlaceHolder(layout: LayoutSchemaViewModel.staticImage(try get_model(.staticImage)))

        let imageView = try view.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(StaticImageViewComponent.self)
            .actualView()
            .inspect()
            .find(AsyncImageView.self)

        // test custom modifier class
        let paddingModifier = try imageView.modifier(PaddingModifier.self)
        XCTAssertEqual(try paddingModifier.actualView().padding, FrameAlignmentProperty(top: 18, right: 24, bottom: 0, left: 24))

        // test the effect of custom modifier
        let padding = try imageView.padding()
        XCTAssertEqual(padding, EdgeInsets(top: 18.0, leading: 24.0, bottom: 0.0, trailing: 24.0))

        let image = try imageView.asyncImage()

        XCTAssertEqual(try image.accessibilityLabel().string(), "")
        XCTAssertEqual(try image.accessibilityHidden(), true)
    }

    func test_static_image_empty() throws {

        let view = TestPlaceHolder(layout: LayoutSchemaViewModel.staticImage(try get_model(.emptyUrl)))

        let image = try view.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(StaticImageViewComponent.self)
            .actualView()

        // test custom modifiers are removed with image
        XCTAssertEqual(image.padding() as? EdgeInsets, nil)

    }

    func test_static_image_with_alt() throws {

        let view = TestPlaceHolder(layout: LayoutSchemaViewModel.staticImage(try get_model(.withAlt)))

        let image = try view.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(StaticImageViewComponent.self)
            .actualView()
            .inspect()
            .find(AsyncImageView.self)
            .asyncImage()

        XCTAssertEqual(try image.accessibilityLabel().string(), "image")
        XCTAssertEqual(try image.accessibilityHidden(), false)
    }

    // The layout marks the image decorative, so even a real description must not be read.
    func test_static_image_withAlt_markedHidden_isHiddenFromVoiceOver() throws {
        let model = StaticImageViewModel(
            url: StaticImageUrl(light: "https://example.com/logo.png", dark: nil),
            alt: "Acme logo",
            stylingProperties: nil,
            accessibilityHidden: true,
            layoutState: nil
        )

        let image = try TestPlaceHolder(layout: LayoutSchemaViewModel.staticImage(model))
            .inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(StaticImageViewComponent.self)
            .actualView()
            .inspect()
            .find(AsyncImageView.self)
            .asyncImage()

        XCTAssertEqual(try image.accessibilityLabel().string(), "")
        XCTAssertEqual(try image.accessibilityHidden(), true)
    }

    func test_staticImageScale_defaultsToFit() throws {
        XCTAssertEqual(try get_async_image_scale(for: nil), .fit)
    }

    func test_staticImageScale_usesConfiguredScale() throws {
        XCTAssertEqual(try get_async_image_scale(for: .fit), .fit)
        XCTAssertEqual(try get_async_image_scale(for: .fill), .fill)
        XCTAssertEqual(try get_async_image_scale(for: .crop), .crop)
    }

    func test_staticImageClipsToBounds_forFillScale() throws {
        XCTAssertTrue(try get_static_image_component(for: .fill).clipsToBounds)
    }

    func test_staticImageClipsToBounds_forBorderRadius() throws {
        XCTAssertTrue(try get_static_image_component(for: nil, borderRadius: 16).clipsToBounds)
    }

    func test_staticImageClipsToBounds_defaultsToFalse() throws {
        XCTAssertFalse(try get_static_image_component(for: nil).clipsToBounds)
    }

    func test_staticImageDefaultWidth_defaultsToWrapContentForFitScale() throws {
        XCTAssertEqual(try get_static_image_component(for: .fit).defaultWidth, .wrapContent)
    }

    func test_staticImageDefaultWidth_usesFitWidthForFillScale() throws {
        XCTAssertEqual(try get_static_image_component(for: .fill).defaultWidth, .fitWidth)
    }

    func test_staticImageDefaultWidth_usesFitWidthForCropScale() throws {
        XCTAssertEqual(try get_static_image_component(for: .crop).defaultWidth, .fitWidth)
    }

    func get_model(_ layoutName: LayoutName) throws -> StaticImageViewModel {
        let transformer = LayoutTransformer(layoutPlugin: get_mock_layout_plugin())

        switch layoutName {
        case .emptyUrl:
            return try transformer.getStaticImage(ModelTestData.StaticImageData.emptyURLImage())
        case .staticImage:
            return try transformer.getStaticImage(ModelTestData.StaticImageData.staticImage())
        case .withAlt:
            return try transformer.getStaticImage(ModelTestData.StaticImageData.withAlt())
        }
    }

    func get_async_image_scale(for scale: DcuiSchema.ImageScale?) throws -> ImageRenderScale? {
        try get_static_image_component(for: scale)
            .inspect()
            .find(AsyncImageView.self)
            .actualView()
            .scale
    }

    func get_static_image_component(
        for scale: DcuiSchema.ImageScale?,
        borderRadius: Float? = nil
    ) throws -> StaticImageViewComponent {
        let view = TestPlaceHolder(layout: LayoutSchemaViewModel.staticImage(
            get_model(scale: scale, borderRadius: borderRadius)
        ))

        return try view.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(StaticImageViewComponent.self)
            .actualView()
    }

    func get_model(scale: DcuiSchema.ImageScale?, borderRadius: Float? = nil) -> StaticImageViewModel {
        StaticImageViewModel(
            url: StaticImageUrl(
                light: "https://docs.rokt.com/assets/images/embedded-placement-1-5ab04a718fe7dda94ac24aa7b89aac92.png",
                dark: nil
            ),
            alt: "",
            stylingProperties: [
                BasicStateStylingBlock<BaseStyles>(
                    default: BaseStyles(
                        border: borderRadius.map {
                            BorderStylingProperties(borderRadius: $0,
                                                    borderColor: nil,
                                                    borderWidth: nil,
                                                    borderStyle: nil)
                        },
                        image: scale.map { ImageStylingProperties(scale: $0) }
                    ),
                    pressed: nil,
                    hovered: nil,
                    focussed: nil,
                    disabled: nil
                )
            ],
            layoutState: nil
        )
    }
}
