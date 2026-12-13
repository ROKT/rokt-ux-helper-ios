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

    // MARK: - Dropdowns outside the offer slot

    /// Colour x size variants: red-small, red-large, blue-small, blue-large.
    private func variantOffer(
        marker: String = "a",
        sparse: Bool = false,
        outOfStock: Set<String> = [],
        smallOnly: Bool = false,
        includeColor: Bool = true
    ) -> OfferModel {
        let variants = sparse ? ["red-small", "blue-large"] : ["red-small", "red-large", "blue-small", "blue-large"]
        let ids = smallOnly ? variants.filter { $0.hasSuffix("-small") } : variants
        func option(_ label: String, _ itemIds: [String]) -> CatalogItemGroupOption {
            CatalogItemGroupOption(label: label, catalogItemIds: itemIds.filter(ids.contains), metadata: nil)
        }
        let group = CatalogItemGroup(
            groupId: "variants",
            catalogItemIds: ids,
            attributes: (includeColor ? [
                CatalogItemGroupAttribute(
                    attributeId: "color",
                    label: "Color",
                    options: [option("Red", ["red-small", "red-large"]), option("Blue", ["blue-small", "blue-large"])],
                    metadata: nil
                )
            ] : []) + [
                CatalogItemGroupAttribute(
                    attributeId: "size",
                    label: "Size",
                    options: [option("Small", ["red-small", "blue-small"])] +
                        (smallOnly ? [] : [option("Large", ["red-large", "blue-large"])]),
                    metadata: nil
                )
            ],
            metadata: nil
        )
        return OfferModel(
            campaignId: "variants",
            creative: OfferModel.mock().creative,
            catalogItems: ids.map {
                CatalogItem.mock(catalogItemId: $0, inventoryStatus: outOfStock.contains($0) ? "OutOfStock" : "InStock",
                                 instanceGuid: "\(marker)-\($0)-guid", token: "\(marker)-\($0)-token")
            },
            catalogItemGroup: group,
            transactionData: nil
        )
    }

    private struct SplitPlacement {
        let distribution: OneByOneViewModel
        let trailingDropdowns: [CatalogDropdownViewModel]
        let leading: CatalogDropdownViewModel?

        var trailing: CatalogDropdownViewModel { trailingDropdowns[0] }
    }

    private let placementDropdownNode: [String: Any] = ["type": "CatalogDropdown", "node": [String: Any]()]
    private let oneByOneNode: [String: Any] = [
        "type": "OneByOneDistribution", "node": ["transition": ["type": "FadeInOut", "settings": ["duration": 200]]]
    ]

    /// Transforms `outerChildren` in a column around offer slots whose templates hold a gallery and a pay button.
    private func transformPlacement(
        _ offers: [OfferModel],
        outerChildren: [[String: Any]],
        eventService: EventDiagnosticServicing,
        includeLeadingSlotWithoutLayout: Bool = false,
        templateDropdownCounts: [Int: Int] = [:]
    ) throws -> LayoutSchemaViewModel {
        let template: [[String: Any]] = [
            ["type": "CatalogImageGallery", "node": [String: Any]()],
            ["type": "CatalogDevicePayButton", "node": ["provider": "Stripe", "children": [[String: Any]]()]]
        ]
        func decode(_ node: [String: Any]) throws -> LayoutSchemaModel {
            try JSONDecoder().decode(LayoutSchemaModel.self, from: JSONSerialization.data(withJSONObject: node))
        }
        var slots = try offers.enumerated().map { index, offer in
            let children = Array(repeating: placementDropdownNode, count: templateDropdownCounts[index, default: 1]) + template
            let layout = try decode(collectionNode(templateChildren: children))
            return SlotModel(instanceGuid: nil, offer: offer, layoutVariant: .init(layoutVariantSchema: layout, moduleName: nil),
                             jwtToken: "fixture")
        }
        if includeLeadingSlotWithoutLayout {
            slots.insert(SlotModel(instanceGuid: nil, offer: nil, layoutVariant: nil, jwtToken: "fixture"), at: 0)
        }
        let layout = try decode(["type": "Column", "node": ["children": outerChildren]])
        guard let result = try LayoutTransformer(
            layoutPlugin: get_mock_layout_plugin(layout: layout, slots: slots),
            layoutState: layoutState,
            eventService: eventService
        ).transform() else { throw UnexpectedViewModel() }
        return result
    }

    private func splitPlacement(
        _ offers: [OfferModel],
        eventService: EventDiagnosticServicing,
        includeLeadingSlotWithoutLayout: Bool = false,
        templateDropdownCounts: [Int: Int] = [:],
        includeLeadingDropdown: Bool = false,
        trailingDropdownCount: Int = 1
    ) throws -> SplitPlacement {
        let outerChildren = (includeLeadingDropdown ? [placementDropdownNode] : []) + [oneByOneNode] +
            Array(repeating: placementDropdownNode, count: trailingDropdownCount)
        let result = try transformPlacement(offers, outerChildren: outerChildren, eventService: eventService,
                                            includeLeadingSlotWithoutLayout: includeLeadingSlotWithoutLayout,
                                            templateDropdownCounts: templateDropdownCounts)
        let distributionIndex = includeLeadingDropdown ? 1 : 0
        guard case .column(let column) = result, let children = column.children,
              children.indices.contains(distributionIndex), case .oneByOne(let distribution) = children[distributionIndex] else {
            throw UnexpectedViewModel()
        }
        let leading: CatalogDropdownViewModel?
        if includeLeadingDropdown, case .catalogDropdown(let dropdown) = children.first {
            leading = dropdown
        } else {
            leading = nil
        }
        let trailing = try children.dropFirst(distributionIndex + 1).map { child in
            guard case .catalogDropdown(let dropdown) = child else { throw UnexpectedViewModel() }
            return dropdown
        }
        return SplitPlacement(distribution: distribution, trailingDropdowns: trailing, leading: leading)
    }

    private func collection(in distribution: OneByOneViewModel, at index: Int = 0) throws -> CatalogCombinedCollectionViewModel {
        guard let children = distribution.children, children.indices.contains(index),
              case .catalogCombinedCollection(let collection) = children[index] else {
            throw UnexpectedViewModel()
        }
        return collection
    }

    func test_placementLevelDropdown_combinesWithTheTemplatesSelection() throws {
        let placement = try splitPlacement([variantOffer()], eventService: eventService)
        let placementDropdown = placement.trailing
        let collection = try collection(in: placement.distribution)
        XCTAssertEqual(try XCTUnwrap(dropdown(in: collection)).attributeLabel, "Color")
        XCTAssertEqual(placementDropdown.attributeLabel, "Size")

        try XCTUnwrap(dropdown(in: collection)).selectItem(at: 1)
        XCTAssertTrue(try deliverPublish(to: collection))
        XCTAssertEqual(devicePayButton(in: collection)?.catalogItem.catalogItemId, "blue-small")

        placementDropdown.selectItem(at: 1)
        XCTAssertTrue(try deliverPublish(to: collection))

        XCTAssertEqual(collection.activeCatalogItemId, "blue-large")
        XCTAssertEqual(devicePayButton(in: collection)?.catalogItem.catalogItemId, "blue-large")
        XCTAssertEqual(eventService.lastUserInteractionItemId, "blue-large")
        XCTAssertEqual(dropdown(in: collection)?.persistedSelectedIndex, 1, "the template still shows Blue")
        XCTAssertEqual(placementDropdown.persistedSelectedIndex, 1)
    }

    func test_splitDropdowns_canSwitchBetweenPairsWhenOtherVariantsAreMissing() throws {
        try checkSwitchingPairs(offer: variantOffer(sparse: true))
    }

    func test_splitDropdowns_canSwitchBetweenPairsWhenOtherVariantsAreOutOfStock() throws {
        try checkSwitchingPairs(offer: variantOffer(outOfStock: ["red-large", "blue-small"]))
    }

    private func checkSwitchingPairs(offer: OfferModel) throws {
        let placement = try splitPlacement([offer], eventService: eventService)
        let size = placement.trailing
        let collection = try collection(in: placement.distribution)
        try XCTUnwrap(dropdown(in: collection)).selectItem(at: 0)
        size.selectItem(at: 0)
        XCTAssertFalse(try deliverPublish(to: collection))

        let color = try XCTUnwrap(dropdown(in: collection))
        XCTAssertFalse(color.isOptionDisabled(at: 1))
        color.selectItem(at: 1)
        XCTAssertTrue(try deliverPublish(to: collection))
        XCTAssertNil(size.persistedSelectedIndex, "Small conflicts with Blue")
        XCTAssertEqual(devicePayButton(in: collection)?.catalogItem.catalogItemId, "blue-large")

        size.selectItem(at: 1)
        XCTAssertEqual(dropdown(in: collection)?.persistedSelectedIndex, 1)
        size.selectItem(at: 0)
        XCTAssertTrue(try deliverPublish(to: collection))
        XCTAssertNil(dropdown(in: collection)?.persistedSelectedIndex, "Blue conflicts with Small")
        XCTAssertEqual(devicePayButton(in: collection)?.catalogItem.catalogItemId, "red-small")
    }

    func test_placementDropdownTracksVisibleOffersWithDifferentTemplates() throws {
        let offers = [variantOffer(marker: "a"), variantOffer(marker: "b")]
        let placement = try splitPlacement(offers, eventService: eventService, includeLeadingSlotWithoutLayout: true,
                                           templateDropdownCounts: [0: 0])
        let distribution = placement.distribution
        let placementDropdown = placement.trailing
        let first = try collection(in: distribution, at: 0)
        let second = try collection(in: distribution, at: 1)
        XCTAssertEqual(placementDropdown.attributeLabel, "Size")
        distribution.publishVisibleOfferIndexes(firstIndex: 0)
        placementDropdown.selectItem(at: 1)
        XCTAssertTrue(try deliverPublish(to: first))
        XCTAssertFalse(try deliverPublish(to: second))
        XCTAssertEqual(devicePayButton(in: first)?.catalogItem.instanceGuid, "a-red-large-guid")
        XCTAssertEqual(devicePayButton(in: second)?.catalogItem.instanceGuid, "b-red-small-guid")

        distribution.publishVisibleOfferIndexes(firstIndex: 1)
        XCTAssertEqual(placementDropdown.attributeLabel, "Size")
        XCTAssertNil(placementDropdown.persistedSelectedIndex)
        placementDropdown.selectItem(at: 1)
        XCTAssertFalse(try deliverPublish(to: first))
        XCTAssertTrue(try deliverPublish(to: second))
        XCTAssertEqual(devicePayButton(in: second)?.catalogItem.instanceGuid, "b-red-large-guid")

        distribution.publishVisibleOfferIndexes(firstIndex: 0)
        XCTAssertEqual(placementDropdown.persistedSelectedIndex, 1)
        XCTAssertEqual(devicePayButton(in: first)?.catalogItem.instanceGuid, "a-red-large-guid")
    }

    func test_placementDropdownSkipsVisibleOfferWithoutItsAttribute() throws {
        let firstItem = CatalogItem.mock(catalogItemId: "single")
        let offers = [OfferModel.mock(catalogItems: [firstItem]), variantOffer(marker: "b")]
        let placement = try splitPlacement(offers, eventService: eventService, templateDropdownCounts: [0: 0])
        let distribution = placement.distribution
        let size = placement.trailing
        let first = try collection(in: distribution, at: 0)
        let second = try collection(in: distribution, at: 1)
        XCTAssertTrue(size.options.isEmpty)

        distribution.publishVisibleOfferIndexes(firstIndex: 0, count: 2)
        XCTAssertEqual(size.options.map(\.label), ["Small", "Large"])
        size.selectItem(at: 1)

        XCTAssertFalse(try deliverPublish(to: first))
        XCTAssertTrue(try deliverPublish(to: second))
        XCTAssertEqual(devicePayButton(in: first)?.catalogItem.catalogItemId, "single")
        XCTAssertEqual(devicePayButton(in: second)?.catalogItem.instanceGuid, "b-red-large-guid")
    }

    func test_placementDropdownSkipsVisibleOfferWithOnlySoldOutOptions() throws {
        let soldOut = variantOffer(marker: "a", outOfStock: ["red-small", "red-large", "blue-small", "blue-large"])
        let inStock = variantOffer(marker: "b", outOfStock: ["red-small", "blue-small"])
        let placement = try splitPlacement([soldOut, inStock], eventService: eventService)
        let size = placement.trailing
        let first = try collection(in: placement.distribution)
        let second = try collection(in: placement.distribution, at: 1)

        XCTAssertEqual(size.disabledOptionIndices(), [0, 1])
        placement.distribution.publishVisibleOfferIndexes(firstIndex: 0, count: 2)
        XCTAssertEqual(size.disabledOptionIndices(), [0])
        size.selectItem(at: 1)

        XCTAssertFalse(try deliverPublish(to: first))
        XCTAssertTrue(try deliverPublish(to: second))
        XCTAssertEqual(eventService.lastUserInteractionItemId, "red-large")
        XCTAssertEqual(devicePayButton(in: first)?.catalogItem.instanceGuid, "a-red-small-guid")
        XCTAssertEqual(devicePayButton(in: second)?.catalogItem.instanceGuid, "b-red-large-guid")

        placement.distribution.publishVisibleOfferIndexes(firstIndex: 0)
        XCTAssertEqual(size.attributeLabel, "Size")
        XCTAssertEqual(size.disabledOptionIndices(), [0, 1])
        XCTAssertNil(size.persistedSelectedIndex)
    }

    func test_trailingPlacementDropdownKeepsSizeWhenLastTemplateHasNoDropdown() throws {
        let offers = [variantOffer(marker: "a"), variantOffer(marker: "b")]
        let placement = try splitPlacement(offers, eventService: eventService, templateDropdownCounts: [1: 0])
        let size = placement.trailing
        let first = try collection(in: placement.distribution)
        let second = try collection(in: placement.distribution, at: 1)
        let color = try XCTUnwrap(dropdown(in: first))
        XCTAssertNil(dropdown(in: second))
        XCTAssertEqual(color.attributeLabel, "Color")
        XCTAssertEqual(size.options.map(\.label), ["Small", "Large"])

        color.selectItem(at: 1)
        XCTAssertTrue(try deliverPublish(to: first))
        size.selectItem(at: 1)
        XCTAssertTrue(try deliverPublish(to: first))
        XCTAssertFalse(try deliverPublish(to: second))
        XCTAssertEqual(dropdown(in: first)?.persistedSelectedIndex, 1)
        XCTAssertEqual(devicePayButton(in: first)?.catalogItem.instanceGuid, "a-blue-large-guid")

        placement.distribution.publishVisibleOfferIndexes(firstIndex: 1)
        XCTAssertEqual(size.options.map(\.label), ["Small", "Large"])
        size.selectItem(at: 1)
        XCTAssertTrue(try deliverPublish(to: second))
        XCTAssertEqual(devicePayButton(in: second)?.catalogItem.instanceGuid, "b-red-large-guid")
    }

    func test_trailingDropdownShowsSizeOnOfferWithFewerTemplateDropdowns() throws {
        let offers = [variantOffer(marker: "a"), variantOffer(marker: "b")]
        let placement = try splitPlacement(offers, eventService: eventService, templateDropdownCounts: [0: 2])
        let first = try collection(in: placement.distribution)
        let second = try collection(in: placement.distribution, at: 1)
        XCTAssertTrue(placement.trailing.options.isEmpty)

        placement.distribution.publishVisibleOfferIndexes(firstIndex: 1)
        XCTAssertEqual(placement.trailing.attributeLabel, "Size")
        try XCTUnwrap(dropdown(in: second)).selectItem(at: 1)
        placement.trailing.selectItem(at: 1)
        XCTAssertFalse(try deliverPublish(to: first))
        XCTAssertTrue(try deliverPublish(to: second))
        XCTAssertEqual(devicePayButton(in: first)?.catalogItem.instanceGuid, "a-red-small-guid")
        XCTAssertEqual(devicePayButton(in: second)?.catalogItem.instanceGuid, "b-blue-large-guid")
    }

    func test_trailingDropdownShowsSizeOnOfferWithNoColorAttribute() throws {
        let offers = [variantOffer(marker: "a"), variantOffer(marker: "b", includeColor: false)]
        let placement = try splitPlacement(offers, eventService: eventService, templateDropdownCounts: [1: 0])
        let second = try collection(in: placement.distribution, at: 1)
        placement.distribution.publishVisibleOfferIndexes(firstIndex: 1)

        XCTAssertEqual(placement.trailing.attributeLabel, "Size")
        XCTAssertEqual(placement.trailing.options.map(\.label), ["Small", "Large"])
        placement.trailing.selectItem(at: 1)
        XCTAssertTrue(try deliverPublish(to: second))
        XCTAssertEqual(devicePayButton(in: second)?.catalogItem.instanceGuid, "b-red-large-guid")
    }

    func test_placementDropdownsShareTheOfferWithBothColorAndSizeChoices() throws {
        let offers = [variantOffer(marker: "a", smallOnly: true), variantOffer(marker: "b")]
        let placement = try splitPlacement(offers, eventService: eventService, templateDropdownCounts: [0: 0, 1: 0],
                                           includeLeadingDropdown: true)
        let first = try collection(in: placement.distribution)
        let second = try collection(in: placement.distribution, at: 1)
        let color = try XCTUnwrap(placement.leading)
        let size = placement.trailing
        XCTAssertEqual(color.attributeLabel, "Color")
        XCTAssertTrue(size.options.count < 2)

        placement.distribution.publishVisibleOfferIndexes(firstIndex: 0, count: 2)
        XCTAssertEqual(color.currentScopeId, size.currentScopeId)
        color.selectItem(at: 1)
        size.selectItem(at: 1)
        XCTAssertFalse(try deliverPublish(to: first))
        XCTAssertTrue(try deliverPublish(to: second))
        XCTAssertEqual(devicePayButton(in: second)?.catalogItem.instanceGuid, "b-blue-large-guid")
        XCTAssertEqual(color.persistedSelectedIndex, 1)
        XCTAssertEqual(size.persistedSelectedIndex, 1)

        placement.distribution.publishVisibleOfferIndexes(firstIndex: 0)
        XCTAssertNil(color.persistedSelectedIndex)
        color.selectItem(at: 1)
        XCTAssertTrue(try deliverPublish(to: first))
        XCTAssertEqual(devicePayButton(in: first)?.catalogItem.instanceGuid, "a-blue-small-guid")
    }

    func test_multipleTrailingDropdownsUseRemainingAttributesOnTheSameOffer() throws {
        let offers = [variantOffer(marker: "a"), variantOffer(marker: "b")]
        let placement = try splitPlacement(offers, eventService: eventService, templateDropdownCounts: [0: 2, 1: 0],
                                           trailingDropdownCount: 2)
        placement.distribution.publishVisibleOfferIndexes(firstIndex: 0, count: 2)

        XCTAssertEqual(placement.trailingDropdowns.map(\.attributeLabel), ["Color", "Size"])
        for dropdown in placement.trailingDropdowns {
            dropdown.selectItem(at: 1)
        }

        let second = try collection(in: placement.distribution, at: 1)
        XCTAssertTrue(try deliverPublish(to: second))
        XCTAssertEqual(devicePayButton(in: second)?.catalogItem.instanceGuid, "b-blue-large-guid")
    }

    func test_placementDropdownsOnEitherSideOfDistributionKeepDistinctAttributes() throws {
        let offers = [variantOffer(marker: "a"), variantOffer(marker: "b")]
        let placement = try splitPlacement(offers, eventService: eventService,
                                           templateDropdownCounts: [0: 0], includeLeadingDropdown: true)
        let size = placement.trailing
        let color = try XCTUnwrap(placement.leading)
        let first = try collection(in: placement.distribution)
        XCTAssertEqual(color.attributeLabel, "Color")
        XCTAssertEqual(size.attributeLabel, "Size")
        color.selectItem(at: 1)
        size.selectItem(at: 1)

        XCTAssertTrue(try deliverPublish(to: first))
        XCTAssertEqual(color.persistedSelectedIndex, 1)
        XCTAssertEqual(size.persistedSelectedIndex, 1)
        XCTAssertEqual(devicePayButton(in: first)?.catalogItem.instanceGuid, "a-blue-large-guid")
    }

    func test_placementDropdownsStayDistinctWhenNoOfferTemplateHasDropdowns() throws {
        let offers = [variantOffer(marker: "a"), variantOffer(marker: "b")]
        let placement = try splitPlacement(offers, eventService: eventService, templateDropdownCounts: [0: 0, 1: 0],
                                           includeLeadingDropdown: true)
        let color = try XCTUnwrap(placement.leading)
        let size = placement.trailing
        let first = try collection(in: placement.distribution)

        XCTAssertEqual(color.attributeLabel, "Color")
        XCTAssertEqual(size.attributeLabel, "Size")
        color.selectItem(at: 1)
        size.selectItem(at: 1)

        XCTAssertTrue(try deliverPublish(to: first))
        XCTAssertEqual(devicePayButton(in: first)?.catalogItem.instanceGuid, "a-blue-large-guid")
    }

    /// Collects placement dropdowns in tree order.
    private func placementDropdowns(in node: LayoutSchemaViewModel) -> [CatalogDropdownViewModel] {
        switch node {
        case .catalogDropdown(let dropdown): return [dropdown]
        case .column(let column): return (column.children ?? []).flatMap(placementDropdowns(in:))
        case .when(let when): return (when.children ?? []).flatMap(placementDropdowns(in:))
        default: return []
        }
    }

    private func whenNode(below: Bool, children: [[String: Any]]) -> [String: Any] {
        ["type": "When", "node": [
            "predicates": [["type": "Breakpoint", "predicate": ["condition": below ? "is-below" : "is-above", "value": "600"]]],
            "children": [["type": "Column", "node": ["children": children]]]
        ]]
    }

    func test_eachBreakpointsPlacementDropdownsResolveAgainstTheirOwnDistribution() throws {
        let offers = [variantOffer(marker: "a"), variantOffer(marker: "b")]
        let trailing = try transformPlacement(offers, outerChildren: [
            whenNode(below: true, children: [oneByOneNode, placementDropdownNode]),
            whenNode(below: false, children: [oneByOneNode, placementDropdownNode])
        ], eventService: eventService)
        XCTAssertEqual(placementDropdowns(in: trailing).map(\.attributeLabel), ["Size", "Size"])

        let leading = try transformPlacement(offers, outerChildren: [
            whenNode(below: true, children: [placementDropdownNode, oneByOneNode, placementDropdownNode]),
            whenNode(below: false, children: [placementDropdownNode, oneByOneNode, placementDropdownNode])
        ], eventService: eventService, templateDropdownCounts: [0: 0, 1: 0])
        XCTAssertEqual(placementDropdowns(in: leading).map(\.attributeLabel), ["Color", "Size", "Color", "Size"])
    }

    func test_trailingDropdownSkipsAFixedAttributeOnAnOfferWithoutTemplateDropdowns() throws {
        func option(_ label: String, _ ids: [String]) -> CatalogItemGroupOption {
            CatalogItemGroupOption(label: label, catalogItemIds: ids, metadata: nil)
        }
        let ids = ["small-regular", "large-regular"]
        let sizeAndFit = OfferModel(
            campaignId: "size-fit",
            creative: OfferModel.mock().creative,
            catalogItems: ids.map { CatalogItem.mock(catalogItemId: $0, instanceGuid: "b-\($0)-guid", token: "b-\($0)-token") },
            catalogItemGroup: CatalogItemGroup(groupId: "size-fit", catalogItemIds: ids, attributes: [
                CatalogItemGroupAttribute(attributeId: "size", label: "Size",
                                          options: [option("Small", ["small-regular"]), option("Large", ["large-regular"])],
                                          metadata: nil),
                CatalogItemGroupAttribute(attributeId: "fit", label: "Fit", options: [option("Regular", ids)], metadata: nil)
            ], metadata: nil),
            transactionData: nil
        )
        let placement = try splitPlacement([variantOffer(marker: "a"), sizeAndFit], eventService: eventService,
                                           templateDropdownCounts: [1: 0])
        let second = try collection(in: placement.distribution, at: 1)
        XCTAssertEqual(placement.trailing.attributeLabel, "Size")

        placement.distribution.publishVisibleOfferIndexes(firstIndex: 1)
        XCTAssertEqual(placement.trailing.attributeLabel, "Size")
        XCTAssertEqual(placement.trailing.options.map(\.label), ["Small", "Large"])
        placement.trailing.selectItem(at: 1)
        XCTAssertTrue(try deliverPublish(to: second))
        XCTAssertEqual(devicePayButton(in: second)?.catalogItem.instanceGuid, "b-large-regular-guid")
    }

    func test_interactionsUseTheVisibleOffersIdentityWhenItemIDsRepeat() throws {
        let offers = [variantOffer(marker: "a"), variantOffer(marker: "b")]
        var events: [RoktEventRequest] = []
        let service = get_mock_event_processor(catalogItems: offers.flatMap { $0.catalogItems ?? [] }) { events.append($0) }
        let placement = try splitPlacement(offers, eventService: service)
        let distribution = placement.distribution
        let size = placement.trailing
        let second = try collection(in: distribution, at: 1)
        distribution.publishVisibleOfferIndexes(firstIndex: 1)
        size.selectItem(at: 1)
        XCTAssertTrue(try deliverPublish(to: second))
        try XCTUnwrap(gallery(in: second)).handleIndicatorTap()
        try XCTUnwrap(devicePayButton(in: second)).handleTap()

        let interactions = events.filter { $0.eventType == .SignalUserInteraction }
        XCTAssertEqual(interactions.map(\.parentGuid), Array(repeating: "b-red-large-guid", count: 3))
        XCTAssertEqual(interactions.map(\.jwtToken), Array(repeating: "b-red-large-token", count: 3))
        XCTAssertEqual(events.last?.eventType, .SignalCartItemInstantPurchaseInitiated)
        XCTAssertEqual(events.last?.parentGuid, "b-red-large-guid")
    }

    func test_placementLevelDropdownWithoutACollection_keepsTheUnscopedSelection() throws {
        layoutState.items[LayoutState.fullOfferKey] = variantOffer()
        let placementDropdown = CatalogDropdownViewModel(
            ownStyles: nil,
            headStyles: nil,
            iconStyles: nil,
            optionListStyles: nil,
            optionStyles: nil,
            errorStyles: nil,
            placeholderValue: nil,
            unavailableValue: nil,
            validatorFieldConfig: nil,
            a11yLabel: nil,
            layoutState: layoutState,
            eventService: eventService
        )

        placementDropdown.selectItem(at: 1)

        XCTAssertEqual(layoutState.items[LayoutState.catalogDropdownSelectedIndexKey] as? [Int: Int], [0: 1])
        XCTAssertEqual((layoutState.items[LayoutState.activeCatalogItemKey] as? CatalogItem)?.catalogItemId, "blue-small")
        XCTAssertNil(layoutState.items[LayoutState.activeCatalogItemScopeKey] as? String)
    }

    func test_inStockItemIDs_returnsEmptyWhenOfferHasNoInStockItems() {
        let outOfStock = CatalogItem.mock(catalogItemId: "item-1", inventoryStatus: "OutOfStock")
        let offer = OfferModel(
            campaignId: "oos",
            creative: OfferModel.mock().creative,
            catalogItems: [outOfStock],
            catalogItemGroup: CatalogItemGroup(
                groupId: "g1",
                catalogItemIds: (0..<500).map { "item-\($0)" },
                attributes: nil,
                metadata: nil
            ),
            transactionData: nil
        )

        XCTAssertTrue(CatalogTemplateScope.inStockItemIDs(for: offer).isEmpty)
    }

    func test_multipleDistributionsWithDistinctDropdownLayouts_prepareAndResolveIndependently() throws {
        let offers = [variantOffer(marker: "a"), variantOffer(marker: "b")]
        let transformed = try transformPlacement(offers, outerChildren: [
            whenNode(below: true, children: [placementDropdownNode, oneByOneNode, placementDropdownNode]),
            whenNode(below: false, children: [oneByOneNode, placementDropdownNode])
        ], eventService: eventService, templateDropdownCounts: [0: 0, 1: 0])
        let dropdowns = placementDropdowns(in: transformed)
        XCTAssertEqual(dropdowns.map(\.attributeLabel), ["Color", "Size", "Color"])
        XCTAssertEqual(dropdowns.map { $0.options.map(\.label) }, [["Red", "Blue"], ["Small", "Large"], ["Red", "Blue"]])
    }
}
