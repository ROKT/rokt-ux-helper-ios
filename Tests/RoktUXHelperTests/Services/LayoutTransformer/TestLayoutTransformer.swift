import XCTest
@testable import RoktUXHelper
import DcuiSchema

@available(iOS 15, *)
final class TestLayoutTransformer: XCTestCase {

    func test_creative_response_includes_positive_response_option() throws {
        // Arrange
        guard let model = ModelTestData.CreativeResponseData.positive() else {
            XCTFail("Could not load the json")
            return
        }
        let responseOption = RoktUXResponseOption(
            id: "",
            action: .url,
            instanceGuid: "",
            signalType: .signalGatedResponse,
            shortLabel: "Yes please",
            longLabel: "Yes please",
            shortSuccessLabel: "",
            isPositive: true,
            url: "",
            responseJWTToken: "response-jwt"
        )
        let slot = get_slot(responseOptionList: ResponseOptionList(positive: responseOption,
                                                                   negative: nil))

        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: [slot]))

        // Act
        guard case .creativeResponse(let transformedCreativeResponse) = try layoutTransformer.getCreativeResponse(
            model: model,
            context: .inner(.generic(slot.offer))
        ) else {
            XCTFail("Expected the selected positive response")
            return
        }

        // Assert
        XCTAssertEqual(transformedCreativeResponse.responseOptions, responseOption)
        guard case .basicText(let label) = transformedCreativeResponse.children?.first else {
            XCTFail("Expected the response label")
            return
        }
        XCTAssertEqual(label.boundValue, "Yes please")
    }

    func test_creative_response_includes_positive_response_option_with_external_action() throws {
        // Arrange
        guard let model = ModelTestData.CreativeResponseData.positive() else {
            XCTFail("Could not load the json")
            return
        }
        let responseOption = RoktUXResponseOption(
            id: "",
            action: .external,
            instanceGuid: "",
            signalType: .signalGatedResponse,
            shortLabel: "Yes please",
            longLabel: "Yes please",
            shortSuccessLabel: "",
            isPositive: true,
            url: "",
            responseJWTToken: "response-jwt"
        )
        let slot = get_slot(responseOptionList: ResponseOptionList(positive: responseOption,
                                                                   negative: nil))

        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: [slot]))

        // Act
        let transformedCreativeResponse = try layoutTransformer.getCreativeResponseUIModel(
            responseKey: model.responseKey,
            openLinks: nil,
            styles: model.styles,
            children: layoutTransformer.transformChildren(model.children, context: .inner(.positive(slot.offer!))),
            offer: slot.offer!
        )

        // Assert
        XCTAssertEqual(transformedCreativeResponse.responseOptions, responseOption)
    }

    func test_creative_response_includes_negative_response_option() throws {
        // Arrange
        guard let model = ModelTestData.CreativeResponseData.negative() else {
            XCTFail("Could not load the json")
            return
        }
        let responseOption = RoktUXResponseOption(
            id: "",
            action: .url,
            instanceGuid: "",
            signalType: .signalResponse,
            shortLabel: "No Thanks",
            longLabel: "No Thanks",
            shortSuccessLabel: "",
            isPositive: false,
            url: "",
            responseJWTToken: "response-token"
        )
        let slot = get_slot(responseOptionList: ResponseOptionList(positive: nil,
                                                                   negative: responseOption))

        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: [slot]))

        // Act
        let transformedCreativeResponse = try layoutTransformer.getCreativeResponseUIModel(
            responseKey: model.responseKey,
            openLinks: nil,
            styles: model.styles,
            children: layoutTransformer.transformChildren(model.children, context: .inner(.negative(slot.offer!))),
            offer: slot.offer!
        )

        // Assert
        XCTAssertEqual(transformedCreativeResponse.responseOptions, responseOption)
    }

    func test_creative_response_includes_negative_response_option_with_external_action() throws {
        // Arrange
        guard let model = ModelTestData.CreativeResponseData.negative() else {
            XCTFail("Could not load the json")
            return
        }
        let responseOption = RoktUXResponseOption(
            id: "",
            action: .external,
            instanceGuid: "",
            signalType: .signalResponse,
            shortLabel: "No Thanks",
            longLabel: "No Thanks",
            shortSuccessLabel: "",
            isPositive: false,
            url: "",
            responseJWTToken: "response-token"
        )
        let slot = get_slot(responseOptionList: ResponseOptionList(positive: nil,
                                                                   negative: responseOption))

        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: [slot]))

        // Act
        let transformedCreativeResponse = try layoutTransformer.getCreativeResponseUIModel(
            responseKey: model.responseKey,
            openLinks: nil,
            styles: model.styles,
            children: layoutTransformer.transformChildren(model.children, context: .inner(.negative(slot.offer!))),
            offer: slot.offer!
        )

        // Assert
        XCTAssertEqual(transformedCreativeResponse.responseOptions, responseOption)
    }

    func test_creative_response_includes_negative_response_option_with_breakpoint() throws {
        // Arrange
        guard let model = ModelTestData.CreativeResponseData.negative() else {
            XCTFail("Could not load the json")
            return
        }
        let responseOption = RoktUXResponseOption(
            id: "",
            action: .url,
            instanceGuid: "",
            signalType: .signalResponse,
            shortLabel: "No Thanks",
            longLabel: "No Thanks",
            shortSuccessLabel: "",
            isPositive: false,
            url: "",
            responseJWTToken: "response-token"
        )
        let slot = get_slot(responseOptionList: ResponseOptionList(positive: nil,
                                                                   negative: responseOption))

        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: [slot]))

        // Act
        let transformedCreativeResponse = try layoutTransformer.getCreativeResponseUIModel(
            responseKey: model.responseKey,
            openLinks: nil,
            styles: model.styles,
            children: layoutTransformer.transformChildren(model.children, context: .inner(.negative(slot.offer!))),
            offer: slot.offer!
        )

        // Assert

        // first breakpoint default
        XCTAssertEqual(transformedCreativeResponse.defaultStyle?[0].spacing?.margin, "10 0 0 0")
        XCTAssertEqual(transformedCreativeResponse.defaultStyle?[0].spacing?.padding, "10 10 10 10")
        XCTAssertEqual(transformedCreativeResponse.defaultStyle?[0].spacing?.padding, "10 10 10 10")
        XCTAssertEqual(transformedCreativeResponse.defaultStyle?[0].dimension?.width, .fit(.fitWidth))
        XCTAssertEqual(transformedCreativeResponse.defaultStyle?[0].container?.justifyContent, .center)
        XCTAssertEqual(transformedCreativeResponse.defaultStyle?[0].border?.borderRadius, 0)
        XCTAssertEqual(transformedCreativeResponse.defaultStyle?[0].border?.borderWidth, "2")
        // first breakpoint pressed
        XCTAssertEqual(transformedCreativeResponse.pressedStyle?[0].spacing?.margin, "10 0 0 0")
        XCTAssertEqual(transformedCreativeResponse.pressedStyle?[0].spacing?.padding, "10 10 10 10")
        XCTAssertEqual(transformedCreativeResponse.pressedStyle?[0].dimension?.width, .fit(.fitWidth))
        XCTAssertEqual(transformedCreativeResponse.pressedStyle?[0].container?.justifyContent, .center)
        XCTAssertEqual(transformedCreativeResponse.pressedStyle?[0].border?.borderRadius, 0)
        XCTAssertEqual(transformedCreativeResponse.pressedStyle?[0].border?.borderWidth, "2")
        // second breakpoint default
        XCTAssertEqual(transformedCreativeResponse.defaultStyle?[1].spacing?.margin, "10 0 0 0")
        XCTAssertEqual(transformedCreativeResponse.defaultStyle?[1].spacing?.padding, "10 10 10 10")
        XCTAssertEqual(transformedCreativeResponse.defaultStyle?[1].dimension?.width, .fit(.fitWidth))
        XCTAssertEqual(transformedCreativeResponse.defaultStyle?[1].dimension?.height, .fit(.fitHeight))
        XCTAssertEqual(transformedCreativeResponse.defaultStyle?[1].container?.justifyContent, .center)
        XCTAssertEqual(transformedCreativeResponse.defaultStyle?[1].border?.borderRadius, 0)
        XCTAssertEqual(transformedCreativeResponse.defaultStyle?[1].border?.borderWidth, "2")
        // second breakpoint pressed
        XCTAssertEqual(transformedCreativeResponse.pressedStyle?[1].spacing?.margin, "10 0 0 0")
        XCTAssertEqual(transformedCreativeResponse.pressedStyle?[1].spacing?.padding, "10 10 10 10")
        XCTAssertEqual(transformedCreativeResponse.pressedStyle?[1].dimension?.width, .fit(.fitWidth))
        XCTAssertEqual(transformedCreativeResponse.pressedStyle?[1].dimension?.height, .fit(.fitHeight))
        XCTAssertEqual(transformedCreativeResponse.pressedStyle?[1].container?.justifyContent, .center)
        XCTAssertEqual(transformedCreativeResponse.pressedStyle?[1].border?.borderRadius, 10)
        XCTAssertEqual(transformedCreativeResponse.pressedStyle?[1].border?.borderWidth, "4")

    }

    func test_creative_response_negative_not_presented() throws {
        // Arrange
        guard let model = ModelTestData.CreativeResponseData.negative() else {
            XCTFail("Could not load the json")
            return
        }
        let slot = get_slot(responseOptionList: nil)

        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: [slot]))

        // Act
        let transformedCreativeResponse = try layoutTransformer.getCreativeResponse(
            model: model,
            context: .inner(.generic(slot.offer!))
        )

        // Assert
        XCTAssertEqual(transformedCreativeResponse, .empty)
    }

    func test_creative_response_neutral_not_presented() throws {
        // Arrange
        guard let model = ModelTestData.CreativeResponseData.neutral() else {
            XCTFail("Could not load the json")
            return
        }
        let positiveResponseOption = RoktUXResponseOption(
            id: "",
            action: .url,
            instanceGuid: "",
            signalType: .signalGatedResponse,
            shortLabel: "Yes please",
            longLabel: "Yes please",
            shortSuccessLabel: "",
            isPositive: true,
            url: "",
            responseJWTToken: "response-token"
        )
        let negativeResponseOption = RoktUXResponseOption(
            id: "",
            action: .url,
            instanceGuid: "",
            signalType: .signalResponse,
            shortLabel: "No Thanks",
            longLabel: "No Thanks",
            shortSuccessLabel: "",
            isPositive: false,
            url: "",
            responseJWTToken: "response-token"
        )
        let slot = get_slot(responseOptionList: ResponseOptionList(positive: positiveResponseOption,
                                                                   negative: negativeResponseOption))

        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: [slot]))

        // Act
        let transformedCreativeResponse = try layoutTransformer.getCreativeResponse(
            model: model,
            context: .inner(.generic(slot.offer!))
        )

        // Assert
        XCTAssertEqual(transformedCreativeResponse, .empty)
    }

    // MARK: - ProgressIndicatorTests

    func test_progressIndicator_withSingleDataExpansion_parsesUnexpandedData() throws {
        let model = ModelTestData.ProgressIndicatorData.progressIndicator()
        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: []))

        let layoutSchemaUIModel = try layoutTransformer.getProgressIndicatorUIModel(model, context: .inner(.generic(nil)))
        XCTAssertEqual(layoutSchemaUIModel.indicator, "%^STATE.IndicatorPosition^%")
        guard case let .state(stateLabel) = layoutSchemaUIModel.dataBinding else {
            XCTFail("Failed to get indicator state")
            return
        }
        XCTAssertEqual(stateLabel, "IndicatorPosition")
    }

    func test_progressIndicator_outerLayer_withSingleDataExpansion_parsesUnexpandedData() throws {
        let model = ModelTestData.ProgressIndicatorData.progressIndicator()
        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: []))

        let layoutSchemaUIModel = try layoutTransformer.getProgressIndicatorUIModel(model, context: .outer([]))
        XCTAssertEqual(layoutSchemaUIModel.indicator, "%^STATE.IndicatorPosition^%")
        guard case let .state(stateLabel) = layoutSchemaUIModel.dataBinding else {
            XCTFail("Failed to get indicator state")
            return
        }
        XCTAssertEqual(stateLabel, "IndicatorPosition")
    }

    func test_progressIndicator_withValidChainOfDataExpansion_parsesUnexpandedData() throws {
        let model = ModelTestData.ProgressIndicatorData.chainOfvaluesDataExpansion()
        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: []))

        let layoutSchemaUIModel = try layoutTransformer.getProgressIndicatorUIModel(model, context: .inner(.generic(nil)))
        XCTAssertEqual(layoutSchemaUIModel.indicator, "%^STATE.InitialWrongValue | STATE.IndicatorPosition^%")
    }

    func test_progressIndicator_withInvalidDataExpansion_shouldReturnEmpty() throws {
        let model = ModelTestData.ProgressIndicatorData.invalidDataExpansion()
        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: []))

        let layoutSchemaUIModel = try layoutTransformer.getProgressIndicatorUIModel(model, context: .inner(.generic(nil)))

        XCTAssertEqual(layoutSchemaUIModel.indicator, "%^STATE.SomeValueThatDoesNotWork^%")
    }

    // MARK: Onebyone

    func test_transform_onebyone() throws {
        // Arrange
        guard let model = ModelTestData.OneByOneData.oneByOne(),
              let response = ModelTestData.CreativeResponseData.negative() else {
            XCTFail("Could not load the json")
            return
        }
        let responseOption = RoktUXResponseOption(
            id: "",
            action: .url,
            instanceGuid: "",
            signalType: .signalResponse,
            shortLabel: "No Thanks",
            longLabel: "No Thanks",
            shortSuccessLabel: "",
            isPositive: false,
            url: "",
            responseJWTToken: "response-token"
        )
        let slot = get_slot(responseOptionList: ResponseOptionList(positive: nil,
                                                                   negative: responseOption),
                            layoutVariant: response)

        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(
            layout: .oneByOneDistribution(model),
            slots: [slot]
        ))

        // Act
        let transformedOneByOne = try layoutTransformer.getOneByOne(oneByOneModel: model, context: .outer([slot.offer]))

        // Assert

        // oneByOne loaded with children from slot
        XCTAssertEqual(transformedOneByOne.children?.count, 1)
        // loaded styles in the breakpoint
        XCTAssertEqual(transformedOneByOne.defaultStyle?[0].background?.backgroundColor?.light, "#000000")
        XCTAssertEqual(transformedOneByOne.defaultStyle?[0].spacing?.padding, "3 4 5 6")
        XCTAssertEqual(transformedOneByOne.defaultStyle?[0].dimension?.width, .fit(.fitWidth))
        XCTAssertEqual(transformedOneByOne.defaultStyle?[0].container?.justifyContent, .center)
        // second breakpoint
        XCTAssertEqual(transformedOneByOne.defaultStyle?[1].background?.backgroundColor?.light, "#000000")
        XCTAssertEqual(transformedOneByOne.defaultStyle?[1].spacing?.padding, "5 5 5 5")
        XCTAssertEqual(transformedOneByOne.defaultStyle?[1].spacing?.margin, "10")
        XCTAssertEqual(transformedOneByOne.defaultStyle?[1].dimension?.width, .fit(.fitWidth))
        XCTAssertEqual(transformedOneByOne.defaultStyle?[1].container?.justifyContent, .center)
    }

    // MARK: Column

    func test_column_breakpoint() throws {
        // Arrange
        let model = ModelTestData.ColumnData.columnWithBasicText()

        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: []))

        // Act
        let transformedColumn = try layoutTransformer.getColumn(model.styles, children: nil)

        // Assert
        XCTAssertEqual(transformedColumn.defaultStyle?[0].background?.backgroundColor?.light, "#F5C1C4")
        XCTAssertEqual(transformedColumn.defaultStyle?[1].background?.backgroundColor?.light, "#999999")
    }

    // MARK: ToggleButtonStateTrigger

    func test_toggleButton_transformed() throws {
        // Arrange
        let model = ModelTestData.ToggleButtonData.basicToggleButton()

        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: []))

        // Act
        let transformedToggleButton = try layoutTransformer.getToggleButton(
            customStateKey: model.customStateKey,
            styles: model.styles,
            children: nil
        )

        // Assert
        XCTAssertEqual(transformedToggleButton.customStateKey, "stateKey")
        XCTAssertEqual(transformedToggleButton.defaultStyle?[0].background?.backgroundColor?.light, "#FFFFFF")
        XCTAssertEqual(transformedToggleButton.pressedStyle?[0].background?.backgroundColor?.light, "#F5C1C4")
        XCTAssertEqual(transformedToggleButton.defaultStyle?[1].background?.backgroundColor?.light, "#F2A7AB")
    }

    func test_toggleButton_transformedWithEventService() throws {
        // Arrange
        let model = ModelTestData.ToggleButtonData.basicToggleButton()
        let eventService = MockEventService()
        let layoutTransformer = LayoutTransformer(
            layoutPlugin: get_layout_plugin(layout: nil, slots: []),
            eventService: eventService
        )

        // Act
        let transformedToggleButton = try layoutTransformer.getToggleButton(
            customStateKey: model.customStateKey,
            styles: model.styles,
            children: nil
        )

        // Assert
        XCTAssertTrue(transformedToggleButton.eventService === eventService)
    }

    func test_expand_withValidBNF_updatesNestedValues() throws {
        let bnfPageModel = ModelTestData.PageModelData.withBNF()

        let layoutTransformer = LayoutTransformer(layoutPlugin: (bnfPageModel.layoutPlugins?.first!)!)

        let transformedUIModel = try layoutTransformer.transform()

        guard case let .overlay(outerVM) = transformedUIModel else {
            XCTFail("Could not get outer layout")
            return
        }

        guard case .oneByOne(let oneByOneVM) = outerVM.children?[1] else {
            XCTFail("Could not get outer layout")
            return
        }

        guard case .column(let colVM) = oneByOneVM.children?.first else {
            XCTFail("Could not get outer layout")
            return
        }

        if case .basicText(let textModel) = colVM.children?[0] {
            XCTAssertEqual(textModel.boundValue, "my_t_and_cs_link ")
        } else {
            XCTFail("Could not parse BNF layouts test data")
        }

        // chain of offer descriptions
        if case .richText(let textModel) = colVM.children?[1] {
            XCTAssertEqual(textModel.boundValue, "My Offer TitleOffer description goes heremy_t_and_cs_link")
        } else {
            XCTFail("Could not parse BNF layouts test data")
        }
    }

    // MARK: - GetDataImage

    func test_getDataImage_withSingleKey_returnsImage() throws {
        // Arrange
        let image = CreativeImage(light: "https://rokt.com/image.png", dark: nil, alt: "alt", title: nil)
        let offer = get_offer_with_images(["creativeImage": image])
        let model = DataImageModel<WhenPredicate>(styles: nil, imageKey: "creativeImage", accessibilityHidden: nil)
        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: []))

        // Act
        let dataImageViewModel = try layoutTransformer.getDataImage(model, context: .inner(.generic(offer)))

        // Assert
        XCTAssertEqual(dataImageViewModel.image, image)
    }

    func test_getDataImage_withSingleKey_and_addToCart_context_returnsImage() throws {
        // Arrange
        let image = CreativeImage(light: "https://rokt.com/image.png", dark: nil, alt: "alt", title: nil)
        let catalogItem = get_catalog_item(image: image)
        let model = DataImageModel<WhenPredicate>(styles: nil, imageKey: "creativeImage", accessibilityHidden: nil)
        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: []))

        // Act
        let dataImageViewModel = try layoutTransformer.getDataImage(model, context: .inner(.addToCart(catalogItem)))

        // Assert
        XCTAssertEqual(dataImageViewModel.image, image)
    }

    func test_getDataImage_withMultipleKeys_firstKeyValid_returnsImage() throws {
        // Arrange
        let image1 = CreativeImage(light: "https://rokt.com/image1.png", dark: nil, alt: "alt1", title: nil)
        let image2 = CreativeImage(light: "https://rokt.com/image2.png", dark: nil, alt: "alt2", title: nil)
        let offer = get_offer_with_images(["image1": image1, "image2": image2])
        let model = DataImageModel<WhenPredicate>(styles: nil, imageKey: "image1|image2", accessibilityHidden: nil)
        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: []))

        // Act
        let dataImageViewModel = try layoutTransformer.getDataImage(model, context: .inner(.generic(offer)))

        // Assert
        XCTAssertEqual(dataImageViewModel.image, image1)
    }

    func test_getDataImage_withMultipleKeys_secondKeyValid_returnsImage() throws {
        // Arrange
        let image2 = CreativeImage(light: "https://rokt.com/image2.png", dark: nil, alt: "alt2", title: nil)
        let offer = get_offer_with_images(["image2": image2])
        let model = DataImageModel<WhenPredicate>(styles: nil, imageKey: "invalidKey|image2", accessibilityHidden: nil)
        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: []))

        // Act
        let dataImageViewModel = try layoutTransformer.getDataImage(model, context: .inner(.generic(offer)))

        // Assert
        XCTAssertEqual(dataImageViewModel.image, image2)
    }

    func test_getDataImage_withMultipleKeys_withSpaces_returnsImage() throws {
        // Arrange
        let image2 = CreativeImage(light: "https://rokt.com/image2.png", dark: nil, alt: "alt2", title: nil)
        let offer = get_offer_with_images(["image2": image2])
        let model = DataImageModel<WhenPredicate>(styles: nil, imageKey: "invalidKey | image2", accessibilityHidden: nil)
        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: []))

        // Act
        let dataImageViewModel = try layoutTransformer.getDataImage(model, context: .inner(.generic(offer)))

        // Assert
        XCTAssertEqual(dataImageViewModel.image, image2)
    }

    func test_getDataImage_withNoValidKeys_returnsNil() throws {
        // Arrange
        let offer = get_offer_with_images([:])
        let model = DataImageModel<WhenPredicate>(styles: nil, imageKey: "invalidKey|anotherInvalidKey", accessibilityHidden: nil)
        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: []))

        // Act
        let dataImageViewModel = try layoutTransformer.getDataImage(model, context: .inner(.generic(offer)))

        // Assert
        XCTAssertNil(dataImageViewModel.image)
    }

    // MARK: - GetDataImageCarousel

    func test_getDataImageCarousel_usesSameMinimumIntervalForCarouselAndIndicator() throws {
        let offer = get_offer_with_images(["carousel.1": .mock(), "carousel.2": .mock()])
        let model = DataImageCarouselModel<WhenPredicate>(
            styles: nil,
            indicators: nil,
            transition: nil,
            imageKey: "carousel",
            duration: 499,
            a11yLabel: nil
        )
        let transformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: []))

        let carousel = try transformer.getDataImageCarousel(model, context: .inner(.generic(offer)))

        XCTAssertEqual(carousel.duration, 500)
        let indicator = try XCTUnwrap(carousel.indicatorViewModel?.rowViewModels.first)
        let animations = (indicator.children ?? []).compactMap { branch -> (OrderableWhenCondition, AnimationStyle)? in
            guard case .when(let state) = branch,
                  case .customState(let predicate)? = state.predicates?.first,
                  predicate.key == CustomStateIdentifiable.Keys.imageCarouselPosition.rawValue,
                  case .row(let row)? = state.children?.first,
                  case .row(let progress)? = row.children?.first,
                  let animation = progress.animatableStyle else { return nil }
            return (predicate.condition, animation)
        }
        XCTAssertEqual(animations.count, 1)
        let (condition, animation) = try XCTUnwrap(animations.first)
        XCTAssertEqual(condition, .is, "Only the active position should animate")
        XCTAssertEqual(animation.duration, TimeInterval(carousel.duration)/1000.0)
    }

    func test_getDataImageCarousel_withSingleKey_returnsMatchingImages() throws {
        // Arrange
        let image1 = CreativeImage(light: "https://rokt.com/carousel_1.png", dark: nil, alt: "alt1", title: nil)
        let image2 = CreativeImage(light: "https://rokt.com/carousel_2.png", dark: nil, alt: "alt2", title: nil)
        let otherImage = CreativeImage(light: "https://rokt.com/other.png", dark: nil, alt: "alt other", title: nil)
        let offer = get_offer_with_images([
            "carousel.1": image1,
            "carousel.2": image2,
            "other_1": otherImage
        ])
        let model = DataImageCarouselModel<WhenPredicate>(
            styles: nil,
            indicators: nil,
            transition: nil,
            imageKey: "carousel",
            duration: 5000,
            a11yLabel: nil
        )
        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: []))

        // Act
        let viewModel = try layoutTransformer.getDataImageCarousel(model, context: .inner(.generic(offer)))

        // Assert
        XCTAssertEqual(viewModel.images.count, 2)
        XCTAssertEqual(viewModel.images, [image1, image2])
    }

    func test_getDataImageCarousel_withMultipleKeys_returnsMatchingImages() throws {
        // Arrange
        let image1 = CreativeImage(light: "https://rokt.com/image1.png", dark: nil, alt: "alt1", title: nil)
        let image2 = CreativeImage(light: "https://rokt.com/image2.png", dark: nil, alt: "alt2", title: nil)
        let image3 = CreativeImage(light: "https://rokt.com/image3.png", dark: nil, alt: "alt3", title: nil)
        let offer = get_offer_with_images(["carousel1.1": image1, "carousel2.1": image2, "carousel3.1": image3])
        let model = DataImageCarouselModel<WhenPredicate>(
            styles: nil,
            indicators: nil,
            transition: nil,
            imageKey: "invalidKey|carousel2",
            duration: 5000,
            a11yLabel: nil
        )
        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: []))

        // Act
        let dataImageCarouselViewModel = try layoutTransformer.getDataImageCarousel(model, context: .inner(.generic(offer)))

        // Assert
        XCTAssertEqual(dataImageCarouselViewModel.images.count, 1)
        XCTAssertEqual(dataImageCarouselViewModel.images[0], image2)
    }

    func test_getDataImageCarousel_withMultipleKeysAndSpaces_returnsMatchingImages() throws {
        // Arrange
        let image1 = CreativeImage(light: "https://rokt.com/image1.png", dark: nil, alt: "alt1", title: nil)
        let image2 = CreativeImage(light: "https://rokt.com/image2.png", dark: nil, alt: "alt2", title: nil)
        let image3 = CreativeImage(light: "https://rokt.com/image3.png", dark: nil, alt: "alt3", title: nil)
        let offer = get_offer_with_images(["carousel1.1": image1, "carousel1.2": image2, "carousel3.1": image3])
        let model = DataImageCarouselModel<WhenPredicate>(
            styles: nil,
            indicators: nil,
            transition: nil,
            imageKey: "invalidKey | carousel1",
            duration: 5000,
            a11yLabel: nil
        )
        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: []))

        // Act
        let dataImageCarouselViewModel = try layoutTransformer.getDataImageCarousel(model, context: .inner(.generic(offer)))

        // Assert
        XCTAssertEqual(dataImageCarouselViewModel.images.count, 2)
        XCTAssertEqual(dataImageCarouselViewModel.images[0], image1)
        XCTAssertEqual(dataImageCarouselViewModel.images[1], image2)
    }

    func test_getDataImageCarousel_withNoMatchingKeys_returnsEmptyArray() throws {
        // Arrange
        let image1 = CreativeImage(light: "https://rokt.com/image1.png", dark: nil, alt: "alt1", title: nil)
        let offer = get_offer_with_images(["carousel1.1": image1])
        let model = DataImageCarouselModel<WhenPredicate>(
            styles: nil,
            indicators: nil,
            transition: nil,
            imageKey: "carousel2|carousel3",
            duration: 5000,
            a11yLabel: nil
        )
        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: []))

        // Act
        let dataImageCarouselViewModel = try layoutTransformer.getDataImageCarousel(model, context: .inner(.generic(offer)))

        // Assert
        XCTAssertEqual(dataImageCarouselViewModel.images.count, 0)
    }

    func test_getCatalogDevicePayButton_throwsInvalidMapping_whenContextIsNotAddToCart() {
        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: []))
        let model = ModelTestData.CatalogDevicePayButtonData.catalogDevicePayButton()

        XCTAssertThrowsError(
            try layoutTransformer.getCatalogDevicePayButton(
                model: model,
                children: nil,
                context: .inner(.generic(nil))
            )
        ) { error in
            guard case LayoutTransformerError.InvalidMapping = error else {
                return XCTFail("expected InvalidMapping, got \(error)")
            }
        }
    }

    // A context this getter doesn't recognize (no catalog item is reachable from it) previously
    // fell through to `default: break`, silently returning an empty `images` array rather than
    // failing the node — the same shape of bug `getDataImage`'s own `default:` already guards
    // against by throwing `missingData`, which `transformWithFallback` turns into `.empty`.
    func test_getCatalogImageGallery_throwsMissingData_whenContextHasNoCatalogItem() {
        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: []))
        let model = CatalogImageGalleryModel<WhenPredicate>(
            styles: nil,
            showIndicators: true,
            indicatorType: nil,
            backwardImage: nil,
            forwardImage: nil,
            a11yLabel: nil
        )

        XCTAssertThrowsError(
            try layoutTransformer.getCatalogImageGallery(model: model, context: .inner(.generic(nil)))
        ) { error in
            guard case LayoutTransformerError.missingData = error else {
                return XCTFail("expected missingData, got \(error)")
            }
        }
    }

    // MARK: Distribution nodes reached from inside a slot variant

    // These three node types are documented as outer-layout-only (they recurse over
    // `layoutPlugin.slots` themselves, ignoring whatever context they were given). Reached from
    // inside a slot's own layout tree (context `.inner`, not the top-level `.outer` every real
    // usage has), one would re-expand every slot again, and if that nested copy also contained a
    // distribution node, the pattern repeats until `LayoutDepthCounter` trips — a confusing
    // `layoutTooDeep` failure for what is really just an invalid layout. Each getter now rejects
    // a non-outer context outright instead.

    func test_getOneByOne_throwsInvalidMapping_whenReachedFromInsideASlotVariant() throws {
        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: []))
        let model = try XCTUnwrap(ModelTestData.OneByOneData.oneByOne())

        XCTAssertThrowsError(
            try layoutTransformer.getOneByOne(oneByOneModel: model, context: .inner(.generic(nil)))
        ) { error in
            guard case LayoutTransformerError.InvalidMapping = error else {
                return XCTFail("expected InvalidMapping, got \(error)")
            }
        }
    }

    func test_getCarousel_throwsInvalidMapping_whenReachedFromInsideASlotVariant() throws {
        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: []))
        let model = try XCTUnwrap(ModelTestData.CarouselData.carousel())

        XCTAssertThrowsError(
            try layoutTransformer.getCarousel(carouselModel: model, context: .inner(.generic(nil)))
        ) { error in
            guard case LayoutTransformerError.InvalidMapping = error else {
                return XCTFail("expected InvalidMapping, got \(error)")
            }
        }
    }

    func test_getGroupedDistribution_throwsInvalidMapping_whenReachedFromInsideASlotVariant() throws {
        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: []))
        let model = try XCTUnwrap(ModelTestData.GroupedDistributionData.groupedDistribution())

        XCTAssertThrowsError(
            try layoutTransformer.getGroupedDistribution(groupedModel: model, context: .inner(.generic(nil)))
        ) { error in
            guard case LayoutTransformerError.InvalidMapping = error else {
                return XCTFail("expected InvalidMapping, got \(error)")
            }
        }
    }

    /// Every catalog collection writes layout state while the tree is built. Publishing each write
    /// would re-run every view model built so far once per collection, so the transform must
    /// notify subscribers once, however many collections the layout holds.
    func test_transform_publishes_layout_state_once_regardless_of_catalog_collection_count() throws {
        let nodeCount = 50
        let text: [String: Any] = ["type": "BasicText", "node": ["value": "Example"]]
        let collection: [String: Any] = [
            "type": "CatalogCombinedCollection",
            "node": ["template": ["type": "Column", "node": ["children": [text]]]]
        ]
        let slotLayout = try decodeLayout([
            "type": "Column",
            "node": ["children": Array(repeating: text, count: nodeCount) + Array(repeating: collection, count: nodeCount)]
        ])
        let outerLayout = try decodeLayout([
            "type": "OneByOneDistribution",
            "node": ["transition": ["type": "FadeInOut", "settings": ["duration": 0]]]
        ])
        let slot = SlotModel(
            instanceGuid: "",
            offer: .mock(catalogItems: [.mock()]),
            layoutVariant: LayoutVariantModel(layoutVariantSchema: slotLayout, moduleName: ""),
            jwtToken: ""
        )
        let layoutState = LayoutState()
        var published: [[String: Any]] = []
        let subscription = layoutState.itemsPublisher.dropFirst().sink { published.append($0) }
        defer { subscription.cancel() }

        _ = try LayoutTransformer(
            layoutPlugin: get_layout_plugin(layout: outerLayout, slots: [slot]),
            layoutState: layoutState
        ).transform()

        XCTAssertEqual(published.count, 1, "layout state published \(published.count) times during one transform")
        XCTAssertNotNil(published.last?[LayoutState.fullOfferKey] as? OfferModel)
    }

    private func decodeLayout(_ json: [String: Any]) throws -> LayoutSchemaModel {
        try JSONDecoder().decode(LayoutSchemaModel.self, from: JSONSerialization.data(withJSONObject: json))
    }

    // MARK: mock objects

    func get_layout_plugin(layout: LayoutSchemaModel?, slots: [SlotModel]) -> LayoutPlugin {
        return get_mock_layout_plugin(layout: layout, slots: slots)
    }

    func get_slot(responseOptionList: ResponseOptionList?,
                  layoutVariant: CreativeResponseModel<LayoutSchemaModel, WhenPredicate>? = nil,
                  campaignId: String = "") -> SlotModel {
        SlotModel(
            instanceGuid: "",
            offer: .mock(campaignId: campaignId, responseOptionList: responseOptionList, token: "creative-token"),
            layoutVariant: layoutVariant == nil ? nil : LayoutVariantModel(
                layoutVariantSchema: .creativeResponse(layoutVariant!), moduleName: ""
            ),
            jwtToken: "slot-token"
        )
    }

    func get_offer_with_images(_ images: [String: CreativeImage]?) -> OfferModel {
        let creative = CreativeModel(
            referralCreativeId: "referralCreativeId",
            instanceGuid: "instanceGuid",
            copy: [:],
            images: images,
            links: nil,
            responseOptionsMap: nil,
            jwtToken: "token"
        )
        return OfferModel(
            campaignId: "campaignId",
            creative: creative,
            catalogItems: nil,
            catalogItemGroup: nil,
            transactionData: nil
        )
    }

    func get_catalog_item(image: CreativeImage) -> CatalogItem {
        return CatalogItem(
            images: ["creativeImage": image],
            catalogItemId: "catalogItemId",
            cartItemId: "cartItemId",
            instanceGuid: "instanceGuid",
            title: "title",
            description: "description",
            price: nil,
            priceFormatted: nil,
            originalPrice: nil,
            originalPriceFormatted: nil,
            currency: "USD",
            signalType: nil,
            url: nil,
            minItemCount: nil,
            maxItemCount: nil,
            preSelectedQuantity: nil,
            providerData: "{}",
            urlBehavior: nil,
            positiveResponseText: "Add to cart",
            negativeResponseText: "No thanks",
            addOns: nil,
            copy: nil,
            inventoryStatus: nil,
            linkedProductId: nil,
            token: "token"
        )
    }

    func test_getRow_and_getWhenNode_receive_hoisted_slot_offers() throws {
        let campaignIds = ["test-campaign-1", "test-campaign-2"]
        let slots = campaignIds.map { get_slot(responseOptionList: nil, campaignId: $0) }
        let layoutTransformer = LayoutTransformer(layoutPlugin: get_layout_plugin(layout: nil, slots: slots))

        let row = try layoutTransformer.getRow(nil, children: nil)
        let whenNode = layoutTransformer.getWhenNode(children: nil, predicates: [], transition: nil)

        let expectedCampaignIds = campaignIds.map { Optional($0) }
        XCTAssertEqual(row.offers.map(\.?.campaignId), expectedCampaignIds)
        XCTAssertEqual(whenNode.offers.map(\.?.campaignId), expectedCampaignIds)
    }
}
