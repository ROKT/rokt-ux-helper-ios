import XCTest
import DcuiSchema
@testable import RoktUXHelper

@available(iOS 15, *)
final class CatalogItemPredicateContextTests: XCTestCase {
    func test_cardPredicatesIgnoreTheSharedActiveItemAndOfferIndex() throws {
        let slots = try CatalogProductFixture.slots()
        let first = try XCTUnwrap(CatalogItemContext(slots: slots, offerIndex: 1, itemIndex: 0))
        let second = try XCTUnwrap(CatalogItemContext(slots: slots, offerIndex: 1, itemIndex: 1))
        let state = LayoutState()
        state.items[LayoutState.activeCatalogItemKey] = second.catalogItem
        let predicates: [WhenPredicate] = [
            .placeholder(.textValue(.init(condition: .is, input: "%^DATA.catalogItem.productCartAttribute1^%", value: "title"))),
            .placeholder(.textValue(.init(condition: .is, input: "%^DATA.creativeCopy.title^%", value: "Product offer"))),
            .creativeCopy(.init(condition: .exists, value: "firstCardOnly")),
            .creativeCopy(.init(condition: .exists, value: "parentOnly")),
            .creativeCopy(.init(condition: .notExists, value: "otherOfferOnly"))
        ]
        let firstModel = makeModel(predicates: predicates, slots: slots, state: state, context: first)
        let secondModel = makeModel(predicates: predicates, slots: slots, state: state, context: second)
        let uiState = get_mock_uistate(currentProgress: 0)

        XCTAssertTrue(firstModel.shouldApply(uiState))
        XCTAssertFalse(secondModel.shouldApply(uiState))
        state.items[LayoutState.activeCatalogItemKey] = first.catalogItem
        XCTAssertTrue(firstModel.shouldApply(uiState))
        XCTAssertFalse(secondModel.shouldApply(uiState))
        XCTAssertEqual((state.items[LayoutState.activeCatalogItemKey] as? CatalogItem)?.catalogItemId,
                       first.catalogItem.catalogItemId)
    }

    func test_nilContextKeepsLegacyActiveItemAndCurrentOfferLookup() throws {
        let slots = try CatalogProductFixture.slots()
        let first = try XCTUnwrap(CatalogItemContext(slots: slots, offerIndex: 1, itemIndex: 0))
        let second = try XCTUnwrap(CatalogItemContext(slots: slots, offerIndex: 1, itemIndex: 1))
        let state = LayoutState()
        state.items[LayoutState.activeCatalogItemKey] = first.catalogItem
        let predicates: [WhenPredicate] = [
            .placeholder(.textValue(.init(condition: .is, input: "%^DATA.catalogItem.productCartAttribute1^%", value: "title"))),
            .creativeCopy(.init(condition: .exists, value: "parentOnly"))
        ]
        let model = makeModel(predicates: predicates, slots: slots, state: state)

        XCTAssertNil(model.catalogItemContext)
        XCTAssertTrue(model.shouldApply(get_mock_uistate(currentProgress: 1)))
        XCTAssertFalse(model.shouldApply(get_mock_uistate(currentProgress: 0)))
        state.items[LayoutState.activeCatalogItemKey] = second.catalogItem
        XCTAssertFalse(model.shouldApply(get_mock_uistate(currentProgress: 1)))
    }

    func test_cardContextDoesNotReplaceOuterProgressionPredicates() throws {
        let slots = try CatalogProductFixture.slots()
        let card = try XCTUnwrap(CatalogItemContext(slots: slots, offerIndex: 1, itemIndex: 0))
        let state = LayoutState()
        let model = makeModel(predicates: [.progression(.init(condition: .is, value: "1"))],
                              slots: slots, state: state, context: card)

        XCTAssertTrue(model.shouldApply(get_mock_uistate(currentProgress: 1)))
        XCTAssertFalse(model.shouldApply(get_mock_uistate(currentProgress: 0)))
        XCTAssertNil(state.items[LayoutState.activeCatalogItemKey])
    }

    func test_rowStylePredicatesCanUseTheSameCardContext() throws {
        let slots = try CatalogProductFixture.slots()
        let card = try XCTUnwrap(CatalogItemContext(slots: slots, offerIndex: 1, itemIndex: 0))
        let state = LayoutState()
        let row = RowViewModel(children: [], stylingProperties: nil, animatableStyle: nil,
                               accessibilityGrouped: false, layoutState: state,
                               predicates: [.creativeCopy(.init(condition: .exists, value: "firstCardOnly"))],
                               globalBreakPoints: nil, offers: slots.map(\.offer), catalogItemContext: card)

        XCTAssertTrue(row.shouldApply(get_mock_uistate(currentProgress: 0)))
        XCTAssertNil(state.items[LayoutState.activeCatalogItemKey])
    }

    func test_galleryCounterStylePredicatesUseTheGallerysCard() throws {
        let slots = try CatalogProductFixture.slots()
        let card = try XCTUnwrap(CatalogItemContext(slots: slots, offerIndex: 1, itemIndex: 0))
        let transition = CatalogImageGalleryCounterTransition(
            duration: 0,
            style: CatalogImageGalleryCounterIndicatorStyles(
                container: nil, background: nil, border: nil, dimension: nil, spacing: nil, text: nil
            ),
            predicates: [.creativeCopy(.init(condition: .exists, value: "firstCardOnly"))]
        )
        func counter(_ context: CatalogItemContext?) -> GalleryCounterTransitionViewModel {
            GalleryCounterTransitionViewModel(transition: transition, layoutState: LayoutState(),
                                              globalBreakPoints: nil, offers: slots.map(\.offer),
                                              catalogItemContext: context, predicateOfferIndex: context?.offerIndex)
        }

        XCTAssertTrue(counter(card).animate)
        XCTAssertFalse(counter(nil).animate)
    }

    func test_counterWithoutTransitionDoesNotKeepPredicateInputs() throws {
        let slots = try CatalogProductFixture.slots()
        let card = try XCTUnwrap(CatalogItemContext(slots: slots, offerIndex: 1, itemIndex: 0))
        let counter = GalleryCounterTransitionViewModel(
            transition: nil,
            layoutState: LayoutState(),
            globalBreakPoints: nil,
            offers: slots.map(\.offer),
            catalogItemContext: card,
            predicateOfferIndex: card.offerIndex
        )

        XCTAssertTrue(counter.offers.isEmpty)
        XCTAssertNil(counter.catalogItemContext)
        XCTAssertNil(counter.predicateOfferIndex)
        XCTAssertFalse(counter.animate)
    }

    // A gallery made for one catalog item reads that item for its counter's style predicates, even
    // while another item is the layout's active one.
    func test_transformedGalleryCounterReadsTheItemItShows() throws {
        let first = galleryItem("first", copy: ["firstCardOnly": "shown"])
        let second = galleryItem("second")
        let offer = OfferModel.mock(catalogItems: [first, second])
        let slot = SlotModel(instanceGuid: nil, offer: offer, layoutVariant: nil, jwtToken: "")
        let state = LayoutState()
        state.items[LayoutState.activeCatalogItemKey] = second
        let transformer = LayoutTransformer(
            layoutPlugin: get_mock_layout_plugin(slots: [slot]),
            layoutState: state,
            eventService: get_mock_event_processor()
        )
        func gallery(for item: CatalogItem, indicator: CatalogImageGalleryIndicatorType = .counter,
                     showIndicators: Bool = true, hasTransition: Bool = true) throws -> CatalogImageGalleryViewModel {
            let model = makeGalleryModel(indicator: indicator, showIndicators: showIndicators, hasTransition: hasTransition)
            return try transformer.getCatalogImageGallery(model: model, context: .inner(.addToCart(item)))
        }

        let firstGallery = try gallery(for: first)
        XCTAssertTrue(firstGallery.showsCounter)
        XCTAssertTrue(firstGallery.counterTransition.animate)
        XCTAssertEqual(firstGallery.counterTransition.catalogItemContext?.offerIndex, 0)
        XCTAssertEqual(firstGallery.counterTransition.catalogItemContext?.itemIndex, 0)
        XCTAssertFalse(try gallery(for: second).counterTransition.animate)
        state.items[LayoutState.activeCatalogItemKey] = first
        XCTAssertFalse(try gallery(for: second).counterTransition.animate)

        let inactiveGalleries = [
            try gallery(for: first, indicator: .dots),
            try gallery(for: first, showIndicators: false),
            try gallery(for: first, hasTransition: false)
        ]
        let imageURLs: [String?] = ["https://example.com/first.png", "https://example.com/second.png"]
        for inactiveGallery in inactiveGalleries {
            XCTAssertEqual(inactiveGallery.images.map { $0.image?.light }, imageURLs)
            XCTAssertNil(inactiveGallery.counterTransition.transition)
            XCTAssertNil(inactiveGallery.counterTransition.catalogItemContext)
            XCTAssertTrue(inactiveGallery.counterTransition.offers.isEmpty)
        }
    }

    func test_hiddenCounterDoesNotKeepPredicateContext() throws {
        let id = "gallery-item"
        let offer = OfferModel.mock(catalogItems: [galleryItem(id)])
        let slot = SlotModel(instanceGuid: nil, offer: offer, layoutVariant: nil, jwtToken: "")
        let transformer = LayoutTransformer(layoutPlugin: get_mock_layout_plugin(slots: [slot]))
        let singleImage = CreativeImage(light: "https://example.com/first.png", dark: nil, alt: nil, title: nil)
        let imageSets: [[String: CreativeImage]] = [[:], ["catalogItemImage0": singleImage]]
        let model = makeGalleryModel()
        for images in imageSets {
            let item = CatalogItem.mock(catalogItemId: id, images: images)
            let gallery = try transformer.getCatalogImageGallery(model: model, context: .inner(.addToCart(item)))
            XCTAssertEqual(gallery.images.count, images.count)
            XCTAssertFalse(gallery.showsCounter)
            XCTAssertNil(gallery.counterTransition.transition)
            XCTAssertNil(gallery.counterTransition.catalogItemContext)
            XCTAssertTrue(gallery.counterTransition.offers.isEmpty)
        }
    }

    func test_galleryItemLookupKeepsTheFirstMatchAndRespectsTheOfferIndex() throws {
        let repeated = galleryItem("repeated")
        let last = galleryItem("last")
        let firstOffer = OfferModel.mock(catalogItems: [.mock(catalogItemId: "first"), repeated, repeated])
        let secondOffer = OfferModel.mock(catalogItems: [last, repeated])
        let slots = [firstOffer, secondOffer].map {
            SlotModel(instanceGuid: nil, offer: $0, layoutVariant: nil, jwtToken: "")
        }
        let transformer = LayoutTransformer(layoutPlugin: get_mock_layout_plugin(slots: slots))
        let model = makeGalleryModel()

        let lastGallery = try transformer.getCatalogImageGallery(model: model, context: .inner(.addToCart(last)))
        XCTAssertEqual(lastGallery.counterTransition.catalogItemContext?.offerIndex, 1)
        let firstMatch = try transformer.getCatalogImageGallery(model: model, context: .inner(.addToCart(repeated)))
        XCTAssertEqual(firstMatch.counterTransition.catalogItemContext?.offerIndex, 0)
        XCTAssertEqual(firstMatch.counterTransition.catalogItemContext?.itemIndex, 1)

        let scopedOffer = OfferModel.mock(catalogItems: [repeated])
        let scopedMatch = try transformer.getCatalogImageGallery(
            model: model,
            context: .inner(.generic(scopedOffer, offerIndex: 1))
        )
        XCTAssertEqual(scopedMatch.counterTransition.catalogItemContext?.offerIndex, 1)
        XCTAssertEqual(scopedMatch.counterTransition.catalogItemContext?.itemIndex, 1)
    }

    private func galleryItem(_ id: String, copy: [String: String] = [:]) -> CatalogItem {
        let images = [
            "catalogItemImage1": CreativeImage(light: "https://example.com/second.png", dark: nil, alt: nil, title: nil),
            "catalogItemImage0": CreativeImage(light: "https://example.com/first.png", dark: nil, alt: nil, title: nil)
        ]
        return CatalogItem.mock(catalogItemId: id, images: images, copy: copy)
    }

    private func makeGalleryModel(
        indicator: CatalogImageGalleryIndicatorType = .counter,
        showIndicators: Bool = true,
        hasTransition: Bool = true
    ) -> CatalogImageGalleryModel<WhenPredicate> {
        let transition = ConditionalStyleTransition<CatalogImageGalleryTransitions, WhenPredicate>(
            predicates: [.creativeCopy(.init(condition: .exists, value: "firstCardOnly"))],
            duration: 0,
            value: CatalogImageGalleryTransitions(
                own: nil, mainImage: nil, controlButton: nil, indicator: nil, activeIndicator: nil,
                seenIndicator: nil, progressIndicatorContainer: nil,
                counterIndicator: CatalogImageGalleryCounterIndicatorStyles(
                    container: nil, background: nil, border: nil, dimension: nil, spacing: nil, text: nil
                )
            )
        )
        return CatalogImageGalleryModel<WhenPredicate>(
            styles: LayoutStyle(elements: nil, conditionalTransitions: hasTransition ? transition : nil),
            showIndicators: showIndicators,
            indicatorType: indicator,
            backwardImage: nil,
            forwardImage: nil,
            a11yLabel: nil
        )
    }

    private func makeModel(predicates: [WhenPredicate], slots: [SlotModel], state: LayoutState,
                           context: CatalogItemContext? = nil) -> WhenViewModel {
        WhenViewModel(predicates: predicates, transition: nil, offers: slots.map(\.offer),
                      globalBreakPoints: nil, layoutState: state, catalogItemContext: context)
    }
}
