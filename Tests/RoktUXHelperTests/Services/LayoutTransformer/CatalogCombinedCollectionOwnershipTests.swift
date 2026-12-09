import XCTest
@testable import RoktUXHelper
import DcuiSchema

/// A combined collection rebuilds when the active catalog item in the shared layout state changes.
/// Every slot writes that key, so the collection must only ever build its own offer's items: the
/// layout budget charged its template (and any image gallery inside it) against those, not against
/// another slot's. The nodes inside the template (gallery, dropdown) bind to the same offer.
@available(iOS 15, *)
final class CatalogCombinedCollectionOwnershipTests: XCTestCase {

    private struct UnexpectedViewModel: Error {}

    private let layoutState = LayoutState()
    private let eventService = MockEventService()

    private func collectionNode(templateChildren: [[String: Any]]) -> [String: Any] {
        [
            "type": "CatalogCombinedCollection",
            "node": ["template": ["type": "Column", "node": ["children": templateChildren]]]
        ]
    }

    private func transform(_ node: [String: Any], offer: OfferModel, offerIndex: Int?) throws -> LayoutSchemaViewModel {
        let layout = try JSONDecoder().decode(LayoutSchemaModel.self, from: JSONSerialization.data(withJSONObject: node))
        let transformer = LayoutTransformer(
            layoutPlugin: get_mock_layout_plugin(),
            layoutState: layoutState,
            eventService: eventService
        )
        return try transformer.transform(layout, context: .inner(.generic(offer, offerIndex: offerIndex)))
    }

    private func combinedCollection(
        for offer: OfferModel,
        offerIndex: Int? = nil,
        templateChildren: [[String: Any]] = [["type": "CatalogImageGallery", "node": [String: Any]()]]
    ) throws -> CatalogCombinedCollectionViewModel {
        let node = collectionNode(templateChildren: templateChildren)
        guard case .catalogCombinedCollection(let viewModel) = try transform(node, offer: offer, offerIndex: offerIndex) else {
            throw UnexpectedViewModel()
        }
        return viewModel
    }

    /// Delivers the shared active item to a collection the way its component does.
    @discardableResult
    private func deliverPublish(to collection: CatalogCombinedCollectionViewModel) throws -> Bool {
        let published = try XCTUnwrap(layoutState.items[LayoutState.activeCatalogItemKey] as? CatalogItem)
        return collection.activeCatalogItemDidChange(
            to: published,
            publishedBy: layoutState.items[LayoutState.activeCatalogItemScopeKey] as? String
        )
    }

    private func templateChildren(of collection: CatalogCombinedCollectionViewModel) -> [LayoutSchemaViewModel] {
        guard case .column(let column) = collection.children?.first else { return [] }
        return column.children ?? []
    }

    private func gallery(in collection: CatalogCombinedCollectionViewModel) -> CatalogImageGalleryViewModel? {
        for child in templateChildren(of: collection) {
            if case .catalogImageGallery(let gallery) = child { return gallery }
        }
        return nil
    }

    private func dropdown(in collection: CatalogCombinedCollectionViewModel) -> CatalogDropdownViewModel? {
        for child in templateChildren(of: collection) {
            if case .catalogDropdown(let dropdown) = child { return dropdown }
        }
        return nil
    }

    private func images(_ count: Int) -> [String: CreativeImage] {
        Dictionary(uniqueKeysWithValues: (0..<count).map {
            ("image\($0)", CreativeImage(light: "https://example.invalid/\($0).png", dark: nil, alt: nil, title: nil))
        })
    }

    func test_startsOnTheOffersFirstItem() throws {
        let offer = OfferModel.mock(catalogItems: [
            CatalogItem.mock(catalogItemId: "own-1"),
            CatalogItem.mock(catalogItemId: "own-2")
        ])

        let sut = try combinedCollection(for: offer)

        XCTAssertEqual(sut.activeCatalogItemId, "own-1")
        XCTAssertFalse(sut.activeCatalogItemDidChange(to: CatalogItem.mock(catalogItemId: "own-1")))
    }

    func test_appearing_reportsTheFirstItemOnce() throws {
        let offer = OfferModel.mock(catalogItems: [
            CatalogItem.mock(catalogItemId: "own-1"),
            CatalogItem.mock(catalogItemId: "own-2")
        ])
        let sut = try combinedCollection(for: offer)
        eventService.reset()

        sut.collectionDidAppear()
        sut.activeCatalogItemDidChange(to: CatalogItem.mock(catalogItemId: "own-1"))
        sut.collectionDidAppear()

        XCTAssertEqual(eventService.slotImpressionInstanceGuids, ["catalogInstanceGuid"])
        XCTAssertEqual(eventService.lastSlotImpressionJwtToken, "catalog1Token")
    }

    func test_rebuildsAndRendersItsOwnItems() throws {
        let offer = OfferModel.mock(catalogItems: [
            CatalogItem.mock(catalogItemId: "own-1", images: images(1)),
            CatalogItem.mock(catalogItemId: "own-2", images: images(2))
        ])
        let sut = try combinedCollection(for: offer)
        XCTAssertEqual(gallery(in: sut)?.images.count, 1)

        XCTAssertTrue(sut.activeCatalogItemDidChange(to: CatalogItem.mock(catalogItemId: "own-2")))

        XCTAssertEqual(sut.activeCatalogItemId, "own-2")
        XCTAssertEqual(gallery(in: sut)?.images.count, 2)
    }

    func test_anotherOffersItemWithASharedId_rendersTheOwnedItem() throws {
        let offer = OfferModel.mock(catalogItems: [
            CatalogItem.mock(catalogItemId: "own-1", images: images(1)),
            CatalogItem.mock(catalogItemId: "shared", images: images(2))
        ])
        let sut = try combinedCollection(for: offer)

        XCTAssertTrue(sut.activeCatalogItemDidChange(to: CatalogItem.mock(catalogItemId: "shared", images: images(500))))

        XCTAssertEqual(gallery(in: sut)?.images.count, 2)
    }

    func test_refusesAnotherOffersItem() throws {
        let offer = OfferModel.mock(catalogItems: [CatalogItem.mock(catalogItemId: "own-1")])
        let sut = try combinedCollection(for: offer)
        let shownChildren = sut.children

        let rebuilt = sut.activeCatalogItemDidChange(
            to: CatalogItem.mock(catalogItemId: "other-slot", images: images(500))
        )

        XCTAssertFalse(rebuilt)
        XCTAssertEqual(sut.activeCatalogItemId, "own-1")
        XCTAssertEqual(sut.children, shownChildren)
    }

    func test_galleryReportsItsOwnItemAfterAnotherSlotPublishes() throws {
        let offer = OfferModel.mock(catalogItems: [CatalogItem.mock(catalogItemId: "own-1")])
        let sut = try combinedCollection(for: offer)
        let foreign = CatalogItem.mock(catalogItemId: "other-slot")
        layoutState.items[LayoutState.activeCatalogItemKey] = foreign
        sut.activeCatalogItemDidChange(to: foreign)

        gallery(in: sut)?.handleIndicatorTap()
        XCTAssertEqual(eventService.lastUserInteractionItemId, "own-1")
        gallery(in: sut)?.handleSwipeForward()
        XCTAssertEqual(eventService.lastUserInteractionItemId, "own-1")
    }

    func test_offerWithoutItems_buildsNothingAndRefusesEveryItem() throws {
        let sut = try combinedCollection(for: OfferModel.mock(catalogItems: []))

        XCTAssertNil(sut.activeCatalogItemId)
        XCTAssertEqual(sut.children, [])
        XCTAssertFalse(sut.activeCatalogItemDidChange(to: CatalogItem.mock(catalogItemId: "other-slot")))
    }

    // MARK: - Dropdowns across slots

    private func dropdownOffer(prefix: String, secondId: String? = nil) -> OfferModel {
        let first = CatalogItem.mock(catalogItemId: "\(prefix)-1", images: images(1))
        let second = CatalogItem.mock(catalogItemId: secondId ?? "\(prefix)-2", images: images(2))
        let group = CatalogItemGroup(
            groupId: "\(prefix)-group",
            catalogItemIds: [first.catalogItemId, second.catalogItemId],
            attributes: [
                CatalogItemGroupAttribute(
                    attributeId: "color",
                    label: "Color",
                    options: [
                        CatalogItemGroupOption(label: "\(prefix) Red", catalogItemIds: [first.catalogItemId], metadata: nil),
                        CatalogItemGroupOption(label: "\(prefix) Blue", catalogItemIds: [second.catalogItemId], metadata: nil)
                    ],
                    metadata: nil
                )
            ],
            metadata: nil
        )
        return OfferModel(
            campaignId: prefix,
            creative: OfferModel.mock().creative,
            catalogItems: [first, second],
            catalogItemGroup: group,
            transactionData: nil
        )
    }

    func test_eachSlotsDropdownSelectsAndRebuildsItsOwnOffer() throws {
        let dropdownTemplate: [[String: Any]] = [
            ["type": "CatalogDropdown", "node": [String: Any]()],
            ["type": "CatalogImageGallery", "node": [String: Any]()]
        ]
        let slotA = try combinedCollection(for: dropdownOffer(prefix: "a"), offerIndex: 0, templateChildren: dropdownTemplate)
        let slotB = try combinedCollection(for: dropdownOffer(prefix: "b"), offerIndex: 1, templateChildren: dropdownTemplate)
        let dropdownA = try XCTUnwrap(dropdown(in: slotA))
        let dropdownB = try XCTUnwrap(dropdown(in: slotB))

        XCTAssertEqual(dropdownA.options.map(\.label), ["a Red", "a Blue"])
        XCTAssertEqual(dropdownB.options.map(\.label), ["b Red", "b Blue"])

        dropdownA.selectItem(at: 1)

        XCTAssertEqual((layoutState.items[LayoutState.activeCatalogItemKey] as? CatalogItem)?.catalogItemId, "a-2")
        XCTAssertEqual(eventService.lastUserInteractionItemId, "a-2")
        XCTAssertTrue(try deliverPublish(to: slotA))
        XCTAssertFalse(try deliverPublish(to: slotB))
        XCTAssertEqual(slotA.activeCatalogItemId, "a-2")
        XCTAssertEqual(slotB.activeCatalogItemId, "b-1")
        XCTAssertEqual(gallery(in: slotA)?.images.count, 2)
        XCTAssertEqual(dropdown(in: slotA)?.persistedSelectedIndex, 1, "the rebuilt dropdown keeps the selection")
        XCTAssertNil(dropdownB.persistedSelectedIndex)
    }

    func test_anotherSlotsSelectionOfASharedVariant_leavesThisSlotAlone() throws {
        let dropdownTemplate: [[String: Any]] = [["type": "CatalogDropdown", "node": [String: Any]()]]
        let slotA = try combinedCollection(
            for: dropdownOffer(prefix: "a", secondId: "shared"),
            offerIndex: 0,
            templateChildren: dropdownTemplate
        )
        let slotB = try combinedCollection(
            for: dropdownOffer(prefix: "b", secondId: "shared"),
            offerIndex: 1,
            templateChildren: dropdownTemplate
        )

        try XCTUnwrap(dropdown(in: slotA)).selectItem(at: 1)

        XCTAssertTrue(try deliverPublish(to: slotA))
        XCTAssertFalse(try deliverPublish(to: slotB))
        XCTAssertEqual(slotA.activeCatalogItemId, "shared")
        XCTAssertEqual(slotB.activeCatalogItemId, "b-1", "B's dropdown still shows its own selection")
        XCTAssertNil(dropdown(in: slotB)?.persistedSelectedIndex)
    }

    func test_aDropdownBesideTheCollection_selectsItsOwnSlotsItems() throws {
        let offerA = dropdownOffer(prefix: "a")
        let root = try transform(
            [
                "type": "Column",
                "node": ["children": [
                    ["type": "CatalogDropdown", "node": [String: Any]()],
                    collectionNode(templateChildren: [["type": "CatalogImageGallery", "node": [String: Any]()]])
                ]]
            ],
            offer: offerA,
            offerIndex: 0
        )
        _ = try combinedCollection(for: dropdownOffer(prefix: "b"), offerIndex: 1)
        guard case .column(let column) = root,
              case .catalogDropdown(let besideDropdown) = column.children?.first,
              case .catalogCombinedCollection(let slotA) = column.children?.last else {
            throw UnexpectedViewModel()
        }

        XCTAssertEqual(besideDropdown.options.map(\.label), ["a Red", "a Blue"])
        besideDropdown.selectItem(at: 1)

        XCTAssertTrue(try deliverPublish(to: slotA))
        XCTAssertEqual(slotA.activeCatalogItemId, "a-2")
        XCTAssertEqual(gallery(in: slotA)?.images.count, 2)
    }

    // MARK: - Payment data across slots

    private func paymentOffer(prefix: String) -> OfferModel {
        OfferModel(
            campaignId: prefix,
            creative: OfferModel.mock().creative,
            catalogItems: [CatalogItem.mock(catalogItemId: "\(prefix)-1"), CatalogItem.mock(catalogItemId: "\(prefix)-2")],
            catalogItemGroup: nil,
            transactionData: TransactionData(
                shippingAddress: nil,
                billingAddress: nil,
                paymentType: nil,
                supportedPaymentMethods: nil,
                isPartnerManagedPurchase: false,
                partnerPaymentReference: "\(prefix)-payment",
                confirmationRef: nil,
                metadata: [:]
            )
        )
    }

    private func devicePayButton(in collection: CatalogCombinedCollectionViewModel) -> CatalogDevicePayButtonViewModel? {
        for child in templateChildren(of: collection) {
            if case .catalogDevicePayButton(let button) = child { return button }
        }
        return nil
    }

    func test_eachSlotsDevicePayButtonKeepsItsOwnOffersTransactionData() throws {
        let payTemplate: [[String: Any]] = [
            ["type": "CatalogDevicePayButton", "node": ["provider": "Stripe", "children": [[String: Any]]()]]
        ]
        let slotA = try combinedCollection(for: paymentOffer(prefix: "a"), offerIndex: 0, templateChildren: payTemplate)
        let slotB = try combinedCollection(for: paymentOffer(prefix: "b"), offerIndex: 1, templateChildren: payTemplate)

        XCTAssertEqual(devicePayButton(in: slotA)?.transactionData?.partnerPaymentReference, "a-payment")
        XCTAssertEqual(devicePayButton(in: slotB)?.transactionData?.partnerPaymentReference, "b-payment")

        // B was transformed last, so a render-time rebuild of A must not borrow B's payment data.
        XCTAssertTrue(slotA.activeCatalogItemDidChange(to: CatalogItem.mock(catalogItemId: "a-2")))

        XCTAssertEqual(devicePayButton(in: slotA)?.catalogItem.catalogItemId, "a-2")
        XCTAssertEqual(devicePayButton(in: slotA)?.transactionData?.partnerPaymentReference, "a-payment")
    }
}
