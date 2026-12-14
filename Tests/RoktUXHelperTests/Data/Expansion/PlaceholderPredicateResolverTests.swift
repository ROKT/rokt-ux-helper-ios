import XCTest
import DcuiSchema
@testable import RoktUXHelper

@available(iOS 13, *)
final class PlaceholderPredicateResolverTests: XCTestCase {
    var sut: PlaceholderPredicateResolver!

    override func setUp() {
        super.setUp()
        sut = PlaceholderPredicateResolver()
    }

    override func tearDown() {
        sut = nil
        super.tearDown()
    }

    func test_resolveDecimal_catalogItemPrice() {
        let catalogItem = CatalogItem.mock(catalogItemId: "item1", images: nil)
        let context = PlaceholderResolutionContext(offers: [],
                                                   currentOfferIndex: 0,
                                                   activeCatalogItem: catalogItem)

        let resolved = sut.resolveDecimal(placeholder: "%^DATA.catalogItem.price^%", context: context)

        XCTAssertNotNil(resolved)
        XCTAssertEqual(resolved, Decimal(14.99))
    }

    func test_resolveString_catalogItemPrice() {
        let catalogItem = CatalogItem.mock(catalogItemId: "item1", images: nil)
        let context = PlaceholderResolutionContext(offers: [],
                                                   currentOfferIndex: 0,
                                                   activeCatalogItem: catalogItem)

        let resolved = sut.resolveString(placeholder: "%^DATA.catalogItem.price^%", context: context)

        XCTAssertNotNil(resolved)
        XCTAssertEqual(resolved, "14.99")
    }

    func test_resolveString_catalogItemImagePresent_returnsLeafLightURL() {
        // Verifies the DataReflector dict-of-struct recursion lands a real URL
        // when the placeholder targets a nested field on a struct dict value.
        let images: [String: CreativeImage] = [
            "catalogItemImage0": CreativeImage(light: "url0", dark: nil, alt: nil, title: nil),
            "catalogItemImage2": CreativeImage(light: "url2", dark: nil, alt: nil, title: nil)
        ]
        let catalogItem = CatalogItem.mock(catalogItemId: "item1", images: images)
        let context = PlaceholderResolutionContext(offers: [],
                                                   currentOfferIndex: 0,
                                                   activeCatalogItem: catalogItem)

        let resolved = sut.resolveString(
            placeholder: "%^DATA.catalogItem.images.catalogItemImage2.light^%",
            context: context
        )

        XCTAssertEqual(resolved, "url2")
    }

    func test_resolveString_catalogItemImageAbsent_returnsNil() {
        // Verifies that a missing dict key still surfaces as nil rather than
        // resolving to the wrong image (the original bug was the layout
        // falling back to a sibling image via a |-chain).
        let images: [String: CreativeImage] = [
            "catalogItemImage0": CreativeImage(light: "url0", dark: nil, alt: nil, title: nil)
        ]
        let catalogItem = CatalogItem.mock(catalogItemId: "item1", images: images)
        let context = PlaceholderResolutionContext(offers: [],
                                                   currentOfferIndex: 0,
                                                   activeCatalogItem: catalogItem)

        let resolved = sut.resolveString(
            placeholder: "%^DATA.catalogItem.images.catalogItemImage2.light^%",
            context: context
        )

        XCTAssertNil(resolved)
    }

    func test_resolveString_catalogItemImagePathToStruct_returnsEmptyString() {
        // When a placeholder stops at the struct level instead of a leaf field,
        // the extractor's coerce(String.self) fallback now returns "" instead
        // of crashing on `as! U`. Empty string makes Placeholder TextValue
        // `exists` evaluate to false (PredicateHandling treats empty as absent).
        let images: [String: CreativeImage] = [
            "catalogItemImage2": CreativeImage(light: "url2", dark: nil, alt: nil, title: nil)
        ]
        let catalogItem = CatalogItem.mock(catalogItemId: "item1", images: images)
        let context = PlaceholderResolutionContext(offers: [],
                                                   currentOfferIndex: 0,
                                                   activeCatalogItem: catalogItem)

        let resolved = sut.resolveString(
            placeholder: "%^DATA.catalogItem.images.catalogItemImage2^%",
            context: context
        )

        XCTAssertEqual(resolved, "")
    }

    func test_resolveString_catalogItemCollectionField_returnsEmptyString() {
        let images: [String: CreativeImage] = [
            "catalogItemImage2": CreativeImage(light: "url2", dark: nil, alt: nil, title: nil)
        ]
        let catalogItem = CatalogItem.mock(catalogItemId: "item1", images: images)
        let context = PlaceholderResolutionContext(offers: [],
                                                   currentOfferIndex: 0,
                                                   activeCatalogItem: catalogItem)

        let resolved = sut.resolveString(
            placeholder: "%^DATA.catalogItem.images^%",
            context: context
        )

        XCTAssertEqual(resolved, "")
    }

    func test_resolveExists_catalogItemCollectionField_nonEmptyAndEmpty() {
        let nonEmptyImages: [String: CreativeImage] = [
            "catalogItemImage0": CreativeImage(light: "url0", dark: nil, alt: nil, title: nil)
        ]
        let nonEmptyItem = CatalogItem.mock(
            catalogItemId: "item1",
            images: nonEmptyImages,
            copy: ["headline": "Featured"]
        )
        let nonEmptyContext = PlaceholderResolutionContext(
            offers: [],
            currentOfferIndex: 0,
            activeCatalogItem: nonEmptyItem
        )

        XCTAssertTrue(sut.resolveExists(placeholder: "%^DATA.catalogItem.images^%", context: nonEmptyContext))
        XCTAssertTrue(sut.resolveExists(placeholder: "%^DATA.catalogItem.copy^%", context: nonEmptyContext))
        XCTAssertFalse(
            sut.resolveExists(placeholder: "%^DATA.catalogItem.images.catalogItemImage0^%", context: nonEmptyContext)
        )

        let emptyItem = CatalogItem.mock(
            catalogItemId: "item2",
            images: [:],
            copy: [:]
        )
        let emptyContext = PlaceholderResolutionContext(
            offers: [],
            currentOfferIndex: 0,
            activeCatalogItem: emptyItem
        )

        XCTAssertFalse(sut.resolveExists(placeholder: "%^DATA.catalogItem.images^%", context: emptyContext))
        XCTAssertFalse(sut.resolveExists(placeholder: "%^DATA.catalogItem.copy^%", context: emptyContext))
    }

    @available(iOS 15, *)
    func test_whenPredicate_existsAndNotExists_onCollectionField() {
        let nonEmptyImages: [String: CreativeImage] = [
            "catalogItemImage0": CreativeImage(light: "url0", dark: nil, alt: nil, title: nil)
        ]
        let nonEmptyItem = CatalogItem.mock(
            catalogItemId: "item1",
            images: nonEmptyImages,
            copy: ["headline": "Featured"]
        )
        let emptyItem = CatalogItem.mock(
            catalogItemId: "item2",
            images: [:],
            copy: [:]
        )
        let uiState = get_mock_uistate(currentProgress: 0)

        let nonEmptyState = LayoutState()
        nonEmptyState.items[LayoutState.activeCatalogItemKey] = nonEmptyItem
        for placeholder in ["%^DATA.catalogItem.copy^%", "%^DATA.catalogItem.images^%"] {
            let existsModel = WhenViewModel(
                predicates: [.placeholder(.textValue(.init(condition: .exists, input: placeholder, value: "")))],
                transition: nil,
                offers: [],
                globalBreakPoints: nil,
                layoutState: nonEmptyState
            )
            let notExistsModel = WhenViewModel(
                predicates: [.placeholder(.textValue(.init(condition: .notExists, input: placeholder, value: "")))],
                transition: nil,
                offers: [],
                globalBreakPoints: nil,
                layoutState: nonEmptyState
            )
            XCTAssertTrue(existsModel.shouldApply(uiState), "Expected exists to match for non-empty \(placeholder)")
            XCTAssertFalse(notExistsModel.shouldApply(uiState), "Expected notExists not to match for non-empty \(placeholder)")
        }

        let emptyState = LayoutState()
        emptyState.items[LayoutState.activeCatalogItemKey] = emptyItem
        for placeholder in ["%^DATA.catalogItem.copy^%", "%^DATA.catalogItem.images^%"] {
            let existsModel = WhenViewModel(
                predicates: [.placeholder(.textValue(.init(condition: .exists, input: placeholder, value: "")))],
                transition: nil,
                offers: [],
                globalBreakPoints: nil,
                layoutState: emptyState
            )
            let notExistsModel = WhenViewModel(
                predicates: [.placeholder(.textValue(.init(condition: .notExists, input: placeholder, value: "")))],
                transition: nil,
                offers: [],
                globalBreakPoints: nil,
                layoutState: emptyState
            )
            XCTAssertFalse(existsModel.shouldApply(uiState), "Expected exists not to match for empty \(placeholder)")
            XCTAssertTrue(notExistsModel.shouldApply(uiState), "Expected notExists to match for empty \(placeholder)")
        }
    }

    func test_resolveDecimal_skipsStringsOverMaxPlaceholderValueLength() {
        // Leading zeros keep the value representable as Decimal(1), proving the length guard rejected it.
        let oversizedDigits = String(repeating: "0", count: SelectDecodeLimits.maxPlaceholderValueLength) + "1"
        let images: [String: CreativeImage] = [
            "hero": CreativeImage(light: oversizedDigits, dark: nil, alt: nil, title: nil)
        ]
        let catalogItem = CatalogItem.mock(catalogItemId: "item1", images: images)
        let context = PlaceholderResolutionContext(offers: [],
                                                   currentOfferIndex: 0,
                                                   activeCatalogItem: catalogItem)

        let resolved = sut.resolveDecimal(
            placeholder: "%^DATA.catalogItem.images.hero.light^%",
            context: context
        )

        XCTAssertNil(resolved)
    }

    func test_resolveTextLength_preservesAcceptedInlineImagesAndRejectsOverImageLimit() {
        let inlineImageURI = "data:image/png;base64," + String(
            repeating: "A",
            count: SelectDecodeLimits.maxPlaceholderValueLength + 1_024
        )
        let oversizedURI = "data:image/png;base64," + String(
            repeating: "A",
            count: SelectDecodeLimits.maxImageDataURILength
        )
        let images: [String: CreativeImage] = [
            "hero": CreativeImage(light: inlineImageURI, dark: oversizedURI, alt: nil, title: nil)
        ]
        let catalogItem = CatalogItem.mock(catalogItemId: "item1", images: images)
        let context = PlaceholderResolutionContext(offers: [],
                                                   currentOfferIndex: 0,
                                                   activeCatalogItem: catalogItem)

        let resolvedAccepted = sut.resolveTextLength(
            placeholder: "%^DATA.catalogItem.images.hero.light^%",
            context: context
        )
        let resolvedOversized = sut.resolveTextLength(
            placeholder: "%^DATA.catalogItem.images.hero.dark^%",
            context: context
        )

        XCTAssertEqual(resolvedAccepted, inlineImageURI.count)
        XCTAssertNil(resolvedOversized)
    }

    func test_compareTextLength_preservesCharacterSemanticsForMultibyteInlineImages() {
        let multibyteInlineURI = "data:image/svg+xml," + String(
            repeating: "é",
            count: 40_000
        )
        let oversizedURI = "data:image/png;base64," + String(
            repeating: "A",
            count: SelectDecodeLimits.maxImageDataURILength
        )
        let images: [String: CreativeImage] = [
            "hero": CreativeImage(light: multibyteInlineURI, dark: oversizedURI, alt: nil, title: nil)
        ]
        let catalogItem = CatalogItem.mock(catalogItemId: "item1", images: images)
        let context = PlaceholderResolutionContext(offers: [],
                                                   currentOfferIndex: 0,
                                                   activeCatalogItem: catalogItem)

        XCTAssertGreaterThan(multibyteInlineURI.utf8.count, SelectDecodeLimits.maxPlaceholderValueLength)
        XCTAssertEqual(
            sut.compareTextLength(
                placeholder: "%^DATA.catalogItem.images.hero.light^%",
                context: context,
                against: 0
            ),
            .orderedDescending
        )
        XCTAssertEqual(
            sut.compareTextLength(
                placeholder: "%^DATA.catalogItem.images.hero.light^%",
                context: context,
                against: 50_000
            ),
            .orderedAscending
        )
        XCTAssertEqual(
            sut.compareTextLength(
                placeholder: "%^DATA.catalogItem.images.hero.light^%",
                context: context,
                against: multibyteInlineURI.count
            ),
            .orderedSame
        )
        XCTAssertNil(
            sut.compareTextLength(
                placeholder: "%^DATA.catalogItem.images.hero.dark^%",
                context: context,
                against: 0
            )
        )
    }
}
