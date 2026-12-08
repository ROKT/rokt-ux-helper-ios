import XCTest
@testable import RoktUXHelper

@available(iOS 13, *)
final class SelectResponseTests: XCTestCase {

    private let decoder = JSONDecoder()

    func test_decodes_a_fully_populated_selection_response() throws {
        let response = try decoder.decode(SelectResponse.self, from: Self.fullPayload)

        XCTAssertEqual(response.sessionId, "session-1")
        XCTAssertEqual(response.sessionToken.token, "token-1")
        XCTAssertEqual(response.sessionToken.expiresAt, 1_711_038_600_000)
        XCTAssertEqual(response.pageInstanceGuid, "page-instance-1")
        XCTAssertEqual(response.pageContext?.roktTagId, "tag-1")
        XCTAssertEqual(response.pageContext?.pageId, "page-1")
        XCTAssertEqual(response.pageContext?.pageType, "checkout")
        XCTAssertEqual(response.pageContext?.language, "en")
        XCTAssertEqual(response.pageContext?.isPageDetected, true)
        XCTAssertEqual(response.pageContext?.pageVariantName, "variant-a")
        XCTAssertEqual(response.pageContext?.partnerContentTemplate, "template-1")

        let plugin = try XCTUnwrap(response.plugins?.first?.plugin)
        XCTAssertEqual(plugin.id, "plugin-1")
        XCTAssertEqual(plugin.name, "Layout")
        XCTAssertEqual(plugin.targetElementSelector, "#target")

        let config = try XCTUnwrap(plugin.config)
        XCTAssertEqual(config.instanceGuid, "plugin-instance-1")
        // Typed layout schemas are parsed by the renderer's schema models (covered by
        // the render-model tests); this fixture omits them, so they decode as nil.
        XCTAssertNil(config.outerLayoutSchema)

        let slot = try XCTUnwrap(config.slots.first)
        XCTAssertEqual(slot.instanceGuid, "slot-1")
        XCTAssertEqual(slot.layoutVariant?.layoutVariantId, "variant-1")
        XCTAssertEqual(slot.layoutVariant?.moduleName, "module-1")
        XCTAssertNil(slot.layoutVariant?.layoutVariantSchema)

        let offer = try XCTUnwrap(slot.offer)
        XCTAssertEqual(offer.campaignId, "campaign-1")
        XCTAssertEqual(offer.catalogItems?.count, 1)
        // The consumed catalog fields are typed; unmodelled campaign-specific keys
        // in the payload are ignored.
        let catalogItem = try XCTUnwrap(offer.catalogItems?.first)
        XCTAssertEqual(catalogItem.instanceGuid, "catalog-instance-1")
        XCTAssertEqual(catalogItem.title, "Catalog title")
        XCTAssertEqual(catalogItem.price, 9.99)

        let creative = try XCTUnwrap(offer.creative)
        XCTAssertEqual(creative.referralCreativeId, "creative-1")
        XCTAssertEqual(creative.copy?["title"], "Hello")
        XCTAssertEqual(creative.images?["hero"]?.light, "https://example.com/light.png")
        XCTAssertEqual(creative.images?["hero"]?.dark, "https://example.com/dark.png")
        XCTAssertEqual(creative.links?["privacy"]?.url, "https://example.com/privacy")
        XCTAssertEqual(creative.icons?["close"]?.name, "close")

        let responseOption = try XCTUnwrap(creative.responseOptionsMap?["positive"])
        XCTAssertEqual(responseOption.action, "url")
        XCTAssertEqual(responseOption.signalType, "signal-response")
        XCTAssertEqual(responseOption.shortLabel, "Yes")
        XCTAssertEqual(responseOption.longLabel, "Yes please")
        XCTAssertEqual(responseOption.shortSuccessLabel, "Done")
        XCTAssertTrue(responseOption.isPositive)
        XCTAssertEqual(responseOption.ignoreBranch, false)

        XCTAssertEqual(response.eventData?["entity-1"]?.token, "event-token")
    }

    func test_applies_defaults_and_nulls_when_optional_fields_are_omitted() throws {
        let response = try decoder.decode(SelectResponse.self, from: Self.minimalPayload)

        XCTAssertEqual(response.sessionId, "session-2")
        XCTAssertEqual(response.pageInstanceGuid, "")
        XCTAssertNil(response.pageContext)
        XCTAssertNil(response.plugins)
        XCTAssertNil(response.eventData)
    }

    func test_rejects_only_the_placement_exceeding_max_slot_count() throws {
        let slots = Array(repeating: [String: Any](), count: SelectDecodeLimits.maxSlotCount)
        let response = try decodePlacements([
            placement("over-limit", slots: slots + [[:]]),
            placement("at-limit", slots: slots)
        ])

        XCTAssertEqual(response.sessionId, "session-fixture")
        XCTAssertEqual(response.plugins?.first?.plugin?.config?.slots.count, slots.count)
        XCTAssertEqual(response.getPageModel(useDiagnosticEvents: false)?.layoutPlugins?.map(\.pluginId), ["at-limit"])
    }

    func test_rejects_only_the_placement_exceeding_max_outer_layout_node_count() throws {
        let count = SelectDecodeLimits.maxLayoutNodeCount
        let response = try decodePlacements([
            placement("over-limit", outerLayout: column(childCount: count)),
            placement("no-layout", outerLayout: nil),
            placement("at-limit", outerLayout: column(childCount: count - 1))
        ])

        XCTAssertEqual(response.getPageModel(useDiagnosticEvents: false)?.layoutPlugins?.map(\.pluginId),
                       ["no-layout", "at-limit"])
    }

    func test_keeps_first_placement_rule_when_a_later_placement_is_rejected() throws {
        let response = try decodePlacements([
            placement("no-layout", outerLayout: nil),
            placement("over-limit", outerLayout: column(childCount: SelectDecodeLimits.maxLayoutNodeCount)),
            placement("valid")
        ])

        XCTAssertEqual(response.plugins?.compactMap { $0.plugin?.id }, ["no-layout", "valid"])
        XCTAssertNil(response.getPageModel(useDiagnosticEvents: false))
    }

    func test_rejects_only_the_placement_exceeding_max_variant_layout_node_count() throws {
        let count = SelectDecodeLimits.maxLayoutNodeCount
        let overLimit = try layoutVariantSlot(column(childCount: count))
        let atLimit = try layoutVariantSlot(column(childCount: count - 1))
        let response = try decodePlacements([
            placement("before"),
            placement("over-limit", slots: [overLimit]),
            placement("at-limit", slots: [atLimit])
        ])

        XCTAssertEqual(response.getPageModel(useDiagnosticEvents: false)?.layoutPlugins?.map(\.pluginId),
                       ["before", "at-limit"])
        XCTAssertNotNil(response.plugins?.last?.plugin?.config?.slots.first?.layoutVariant?.layoutVariantSchema)
    }

    func test_rejects_only_the_placement_whose_distributions_expand_past_the_budget() throws {
        // 15 divides the budget minus the outer layout's 16 nodes, so within-budget lands exactly on the budget.
        let distributions = 15
        // Slot nodes every distribution can render within the budget, split over two slots so the
        // total depends on every slot. column(childCount: n) has n + 1 nodes.
        let fittingSlotNodeCount = (SelectDecodeLimits.maxExpandedLayoutNodeCount - distributions - 1)/distributions
        let firstSlotNodeCount = fittingSlotNodeCount/2
        let firstSlot = try layoutVariantSlot(column(childCount: firstSlotNodeCount - 1))
        let overSlot = try layoutVariantSlot(column(childCount: fittingSlotNodeCount - firstSlotNodeCount))
        let fittingSlot = try layoutVariantSlot(column(childCount: fittingSlotNodeCount - firstSlotNodeCount - 1))
        for type in ["OneByOneDistribution", "CarouselDistribution", "GroupedDistribution"] {
            let outer: [String: Any] = [
                "type": "Column",
                "node": ["children": Array(repeating: distribution(type), count: distributions)]
            ]
            let response = try decodePlacements([
                placement("over-budget", slots: [firstSlot, overSlot], outerLayout: outer),
                placement("within-budget", slots: [firstSlot, fittingSlot], outerLayout: outer)
            ])

            XCTAssertEqual(response.getPageModel(useDiagnosticEvents: false)?.layoutPlugins?.map(\.pluginId),
                           ["within-budget"], type)
        }
    }

    func test_charges_each_distribution_in_separate_when_branches() throws {
        // A layout often puts a different distribution in each responsive branch. The transform builds every
        // branch, so each distribution is charged for every slot's nodes.
        let branches = ["OneByOneDistribution", "CarouselDistribution"].map { type -> [String: Any] in
            let predicate: [String: Any] = ["type": "StaticBoolean", "predicate": ["condition": "is-true", "value": true]]
            return ["type": "When", "node": ["predicates": [predicate], "children": [distribution(type)]]]
        }
        let text: [String: Any] = ["type": "BasicText", "node": ["value": "Example"]]
        // The column, two branches, two distributions and the text are 6 nodes, so the slot lands exactly on the budget.
        let outer: [String: Any] = ["type": "Column", "node": ["children": branches + [text]]]
        let fittingSlotNodeCount = (SelectDecodeLimits.maxExpandedLayoutNodeCount - 6)/2
        // column(childCount: n) has n + 1 nodes.
        let overSlot = try layoutVariantSlot(column(childCount: fittingSlotNodeCount))
        let fittingSlot = try layoutVariantSlot(column(childCount: fittingSlotNodeCount - 1))
        let response = try decodePlacements([
            placement("over-budget", slots: [overSlot], outerLayout: outer),
            placement("within-budget", slots: [fittingSlot], outerLayout: outer)
        ])

        XCTAssertEqual(response.getPageModel(useDiagnosticEvents: false)?.layoutPlugins?.map(\.pluginId),
                       ["within-budget"])
        XCTAssertEqual(response.rejectedPlacements, [
            .expandedLayoutNodes(count: 6 + 2 * (fittingSlotNodeCount + 1), distributions: 2)
        ])
    }

    func test_reports_each_rejected_placement_as_a_warning_diagnostic() throws {
        let response = try decodePlacements([
            placement("over-limit", slots: Array(repeating: [String: Any](), count: SelectDecodeLimits.maxSlotCount + 1)),
            placement("valid")
        ])
        var diagnostics: [RoktEventRequest] = []
        let processor = MockEventProcessor { event in
            if event.eventType == .SignalSdkDiagnostic { diagnostics.append(event) }
        }

        RoktUX().reportRejectedPlacements(response, processor: processor)

        XCTAssertEqual(diagnostics.count, 1)
        let values = Dictionary(uniqueKeysWithValues: (diagnostics.first?.eventData ?? []).map { ($0.name, $0.value) })
        XCTAssertEqual(diagnostics.first?.sessionId, "session-fixture")
        XCTAssertEqual(values[kErrorCode], kValidationErrorCode)
        XCTAssertEqual(values[kErrorStackTrace], "Skipped oversized placement: more than 128 slots")
        XCTAssertEqual(values[kErrorSeverity], Severity.warning.rawValue)
    }

    func test_counts_accessibility_group_containers() throws {
        let child: [String: Any] = ["type": "Row", "node": ["children": [] as [String]]]
        let group: [String: Any] = [
            "type": "AccessibilityGrouped",
            "node": ["child": [
                "type": "Column",
                "node": ["children": Array(repeating: child, count: SelectDecodeLimits.maxLayoutNodeCount - 1)]
            ]]
        ]
        let response = try decodePlacements([
            placement("over-limit", outerLayout: group),
            placement("valid")
        ])

        XCTAssertEqual(response.getPageModel(useDiagnosticEvents: false)?.layoutPlugins?.map(\.pluginId), ["valid"])
    }

    func test_counts_each_catalog_template_root_and_its_children() throws {
        let count = SelectDecodeLimits.maxLayoutNodeCount
        for type in ["CatalogStackedCollection", "CatalogCombinedCollection", "CatalogCarouselCollection"] {
            let overLimit = try layoutVariantSlot(catalog(type, template: column(childCount: count - 1)))
            let atLimit = try layoutVariantSlot(catalog(type, template: column(childCount: count - 2)))
            let response = try decodePlacements([
                placement("over-limit", slots: [overLimit]),
                placement("at-limit", slots: [atLimit])
            ])

            XCTAssertEqual(response.plugins?.compactMap { $0.plugin?.id }, ["at-limit"], type)
        }
    }

    func test_rejects_only_the_placement_whose_offer_exceeds_max_catalog_item_count() throws {
        let count = SelectDecodeLimits.maxCatalogItemCount
        let response = try decodePlacements([
            placement("over-limit", slots: [["offer": catalogOffer(itemCount: count + 1)]]),
            placement("at-limit", slots: [["offer": catalogOffer(itemCount: count)]])
        ])

        XCTAssertEqual(response.plugins?.compactMap { $0.plugin?.id }, ["at-limit"])
        // The first placement was rejected, so the page model comes from the first placement that remains.
        XCTAssertEqual(response.getPageModel(useDiagnosticEvents: false)?.layoutPlugins?.map(\.pluginId), ["at-limit"])
        XCTAssertEqual(response.rejectedPlacements, [.catalogItems])
    }

    func test_charges_catalog_templates_once_per_catalog_item() throws {
        // The variant is 1 collection node plus a 512-node template built once per item; a carousel
        // also adapts its template once before building any card.
        for (type, extraBuilds) in [("CatalogStackedCollection", 0), ("CatalogCarouselCollection", 1)] {
            let itemsWithinBudget = (SelectDecodeLimits.maxExpandedLayoutNodeCount - 1)/512 - extraBuilds
            let layout = catalog(type, template: column(childCount: 511))
            var overBudget = try layoutVariantSlot(layout)
            overBudget["offer"] = catalogOffer(itemCount: itemsWithinBudget + 1)
            var withinBudget = try layoutVariantSlot(layout)
            withinBudget["offer"] = catalogOffer(itemCount: itemsWithinBudget)
            let response = try decodePlacements([
                placement("over-budget", slots: [overBudget]),
                placement("within-budget", slots: [withinBudget])
            ])

            XCTAssertEqual(response.plugins?.compactMap { $0.plugin?.id }, ["within-budget"], type)
        }
    }

    func test_charges_catalog_templates_without_items_once() throws {
        // 15 divides the budget minus the outer layout's 16 nodes, so within-budget lands exactly on the budget.
        let distributions = 15
        // Each distribution renders the slot: 1 collection node plus a template charged once, though no item builds it.
        let fittingSlotNodeCount = (SelectDecodeLimits.maxExpandedLayoutNodeCount - distributions - 1)/distributions
        let outer: [String: Any] = [
            "type": "Column",
            "node": ["children": Array(repeating: distribution("OneByOneDistribution"), count: distributions)]
        ]
        for type in ["CatalogStackedCollection", "CatalogCarouselCollection"] {
            // column(childCount: n) has n + 1 nodes, so childCount fittingSlotNodeCount - 1 is one node over.
            var overBudget = try layoutVariantSlot(catalog(type, template: column(childCount: fittingSlotNodeCount - 1)))
            overBudget["offer"] = catalogOffer(itemCount: 0)
            var withinBudget = try layoutVariantSlot(catalog(type, template: column(childCount: fittingSlotNodeCount - 2)))
            withinBudget["offer"] = catalogOffer(itemCount: 0)
            let response = try decodePlacements([
                placement("over-budget", slots: [overBudget], outerLayout: outer),
                placement("within-budget", slots: [withinBudget], outerLayout: outer)
            ])

            XCTAssertEqual(response.plugins?.compactMap { $0.plugin?.id }, ["within-budget"], type)
        }
    }

    func test_charges_each_catalog_image_gallery_image() throws {
        let galleries = 16
        let gallery: [String: Any] = ["type": "CatalogImageGallery", "node": [String: Any]()]
        let layout: [String: Any] = ["type": "Column", "node": ["children": Array(repeating: gallery, count: galleries)]]
        let imagesWithinBudget = (SelectDecodeLimits.maxExpandedLayoutNodeCount - galleries - 1)/galleries
        var overBudget = try layoutVariantSlot(layout)
        overBudget["offer"] = catalogOffer(itemCount: 1, imageCount: imagesWithinBudget + 1)
        var withinBudget = try layoutVariantSlot(layout)
        withinBudget["offer"] = catalogOffer(itemCount: 1, imageCount: imagesWithinBudget)
        let response = try decodePlacements([
            placement("over-budget", slots: [overBudget]),
            placement("within-budget", slots: [withinBudget])
        ])

        XCTAssertEqual(response.plugins?.compactMap { $0.plugin?.id }, ["within-budget"])
    }

    func test_charges_gallery_images_once_per_catalog_item_in_a_stacked_collection() throws {
        // The variant is 1 collection node plus, once per item, the template's column, its gallery and
        // one view per image of the item with the most images.
        let items = 8
        let imagesWithinBudget = (SelectDecodeLimits.maxExpandedLayoutNodeCount - 1)/items - 2
        let gallery: [String: Any] = ["type": "CatalogImageGallery", "node": [String: Any]()]
        let layout = catalog("CatalogStackedCollection", template: ["type": "Column", "node": ["children": [gallery]]])
        var overBudget = try layoutVariantSlot(layout)
        overBudget["offer"] = catalogOffer(itemCount: items, imageCount: imagesWithinBudget + 1)
        var withinBudget = try layoutVariantSlot(layout)
        withinBudget["offer"] = catalogOffer(itemCount: items, imageCount: imagesWithinBudget)
        let response = try decodePlacements([
            placement("over-budget", slots: [overBudget]),
            placement("within-budget", slots: [withinBudget])
        ])

        XCTAssertEqual(response.plugins?.compactMap { $0.plugin?.id }, ["within-budget"])
        XCTAssertEqual(response.rejectedPlacements, [
            .expandedLayoutNodes(count: 1 + items * (2 + imagesWithinBudget + 1), distributions: 0)
        ])
    }

    func test_charges_each_creative_image_carousel_image() throws {
        // 15 divides the budget minus the layout's 16 nodes, so within-budget lands exactly on the budget.
        let carousels = 15
        let carousel: [String: Any] = ["type": "DataImageCarousel", "node": ["imageKey": "image", "duration": 1000]]
        let layout: [String: Any] = ["type": "Column", "node": ["children": Array(repeating: carousel, count: carousels)]]
        let imagesWithinBudget = (SelectDecodeLimits.maxExpandedLayoutNodeCount - carousels - 1)/carousels
        var overBudget = try layoutVariantSlot(layout)
        overBudget["offer"] = creativeOffer(imageCount: imagesWithinBudget + 1)
        var withinBudget = try layoutVariantSlot(layout)
        withinBudget["offer"] = creativeOffer(imageCount: imagesWithinBudget)
        let response = try decodePlacements([
            placement("over-budget", slots: [overBudget]),
            placement("within-budget", slots: [withinBudget])
        ])

        XCTAssertEqual(response.plugins?.compactMap { $0.plugin?.id }, ["within-budget"])
    }

    func test_charges_each_carousel_image_key_alternative_against_each_creative_image() throws {
        // The carousel compares every creative image key with every `|`-separated alternative.
        let keys = 4
        let imageKey = (0..<keys).map { "image-\($0)" }.joined(separator: "|")
        let carousel: [String: Any] = ["type": "DataImageCarousel", "node": ["imageKey": imageKey, "duration": 1000]]
        let layout: [String: Any] = ["type": "Column", "node": ["children": [carousel]]]
        let imagesWithinBudget = (SelectDecodeLimits.maxExpandedLayoutNodeCount - 2)/keys
        var overBudget = try layoutVariantSlot(layout)
        overBudget["offer"] = creativeOffer(imageCount: imagesWithinBudget + 1)
        var withinBudget = try layoutVariantSlot(layout)
        withinBudget["offer"] = creativeOffer(imageCount: imagesWithinBudget)
        let response = try decodePlacements([
            placement("over-budget", slots: [overBudget]),
            placement("within-budget", slots: [withinBudget])
        ])

        XCTAssertEqual(response.plugins?.compactMap { $0.plugin?.id }, ["within-budget"])
        XCTAssertEqual(response.rejectedPlacements, [
            .expandedLayoutNodes(count: 2 + (imagesWithinBudget + 1) * keys, distributions: 0)
        ])
    }

    func test_rejects_only_the_carousel_placements_with_an_image_key_over_max_length() throws {
        let longKey = String(repeating: "k", count: SelectDecodeLimits.maxImageKeyLength + 1)
        let maxKey = String(repeating: "k", count: SelectDecodeLimits.maxImageKeyLength)
        func slot(carouselKey: String?, creativeImageKey: String) throws -> [String: Any] {
            let layout: [String: Any] = carouselKey.map {
                ["type": "DataImageCarousel", "node": ["imageKey": $0, "duration": 1000]]
            } ?? column(childCount: 1)
            var slot = try layoutVariantSlot(layout)
            slot["offer"] = ["creative": ["images": [creativeImageKey: [String: Any]()]]]
            return slot
        }
        let response = try decodePlacements([
            placement("long-carousel-key", slots: [try slot(carouselKey: "k|" + longKey, creativeImageKey: "k")]),
            placement("long-creative-image-key", slots: [try slot(carouselKey: "k", creativeImageKey: longKey)]),
            placement("long-key-without-carousel", slots: [try slot(carouselKey: nil, creativeImageKey: longKey)]),
            placement("within-limit", slots: [try slot(carouselKey: maxKey, creativeImageKey: maxKey)])
        ])

        XCTAssertEqual(response.plugins?.compactMap { $0.plugin?.id }, ["long-key-without-carousel", "within-limit"])
        XCTAssertEqual(response.rejectedPlacements, [.imageKey, .imageKey])
    }

    func test_counts_text_inside_inline_actions() throws {
        let leaf: [String: Any] = ["type": "BasicText", "node": ["value": "Example"]]
        let link: [String: Any] = [
            "type": "StaticLink",
            "node": [
                "src": "https://example.com/",
                "open": "externally",
                "children": Array(repeating: leaf, count: SelectDecodeLimits.maxLayoutNodeCount - 1)
            ]
        ]
        let layout: [String: Any] = ["type": "InlineContainer", "node": ["children": [link]]]
        let response = try decodePlacements([
            placement("over-limit", outerLayout: layout),
            placement("valid")
        ])

        XCTAssertEqual(response.getPageModel(useDiagnosticEvents: false)?.layoutPlugins?.map(\.pluginId), ["valid"])
    }

    func test_keeps_session_and_event_data_when_all_placements_are_rejected() throws {
        let slots = Array(repeating: [String: Any](), count: SelectDecodeLimits.maxSlotCount + 1)
        let response = try decodePlacements([placement("over-limit", slots: slots)])

        XCTAssertEqual(response.sessionId, "session-fixture")
        XCTAssertEqual(response.sessionToken.token, "fixture")
        XCTAssertEqual(response.eventData?["entity-fixture"]?.token, "event-fixture")
        XCTAssertEqual(response.plugins?.count, 0)
        XCTAssertNil(response.getPageModel(useDiagnosticEvents: false))
    }

    func test_does_not_swallow_other_placement_decode_errors() throws {
        XCTAssertThrowsError(try decodePlacements([
            ["plugin": ["config": ["slots": "not an array"]]],
            placement("valid")
        ])) { error in
            guard case DecodingError.typeMismatch = error else {
                XCTFail("Expected DecodingError.typeMismatch, got \(error)")
                return
            }
        }
    }

    func test_is_positive_defaults_to_false_when_omitted() throws {
        let json = Data("""
        { "id": "ro-x", "action": "url" }
        """.utf8)

        let responseOption = try decoder.decode(SelectResponseOption.self, from: json)

        XCTAssertFalse(responseOption.isPositive)
        XCTAssertNil(responseOption.ignoreBranch)
    }

    func test_catalog_item_decodes_when_guaranteed_fields_are_absent() throws {
        // Every catalog field is optional, so decoding succeeds (with nil values)
        // when they are absent and any unmodelled fields in the payload are ignored.
        let json = Data("""
        { "campaign_only_field": 7, "nested": { "k": "v" } }
        """.utf8)

        let catalogItem = try decoder.decode(SelectCatalogItem.self, from: json)

        XCTAssertNil(catalogItem.instanceGuid)
        XCTAssertNil(catalogItem.title)
    }

    func test_offer_distinguishes_empty_catalog_items_array_from_absent_field() throws {
        let absent = Data("""
        { "campaign_id": "campaign-absent" }
        """.utf8)
        let empty = Data("""
        { "campaign_id": "campaign-empty", "catalog_items": [] }
        """.utf8)

        let absentOffer = try decoder.decode(SelectOffer.self, from: absent)
        let emptyOffer = try decoder.decode(SelectOffer.self, from: empty)

        // Absent key → nil; present-but-empty array → empty (non-nil) collection.
        XCTAssertNil(absentOffer.catalogItems)
        XCTAssertEqual(emptyOffer.catalogItems?.count, 0)
    }

    // MARK: - Fixtures

    private func decodePlacements(_ plugins: [[String: Any]]) throws -> SelectResponse {
        let json: [String: Any] = [
            "session_id": "session-fixture",
            "session_token": ["token": "fixture", "expires_at": 0],
            "event_data": ["entity-fixture": ["token": "event-fixture"]],
            "plugins": plugins
        ]
        return try decoder.decode(SelectResponse.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func placement(
        _ id: String,
        slots: [[String: Any]] = [],
        outerLayout: [String: Any]? = ["type": "Column", "node": ["children": [] as [String]]]
    ) throws -> [String: Any] {
        var config: [String: Any] = ["slots": slots]
        if let outerLayout {
            let layout = try JSONSerialization.data(withJSONObject: ["layout": outerLayout])
            config["outer_layout_schema"] = try XCTUnwrap(String(bytes: layout, encoding: .utf8))
        }
        return ["plugin": ["id": id, "config": config]]
    }

    private func layoutVariantSlot(_ layout: [String: Any]) throws -> [String: Any] {
        let schema = try JSONSerialization.data(withJSONObject: layout)
        return ["layout_variant": ["layout_variant_schema": try XCTUnwrap(String(bytes: schema, encoding: .utf8))]]
    }

    private func column(childCount: Int) -> [String: Any] {
        let leaf: [String: Any] = ["type": "BasicText", "node": ["value": "Example"]]
        return ["type": "Column", "node": ["children": Array(repeating: leaf, count: childCount)]]
    }

    private func distribution(_ type: String) -> [String: Any] {
        let transition: [String: Any] = ["type": "FadeInOut", "settings": ["duration": 0]]
        switch type {
        case "CarouselDistribution": return ["type": type, "node": ["viewableItems": [1], "peekThroughSize": [] as [Int]]]
        case "GroupedDistribution": return ["type": type, "node": ["viewableItems": [1], "transition": transition]]
        default: return ["type": type, "node": ["transition": transition]]
        }
    }

    private func catalogOffer(itemCount: Int, imageCount: Int = 0) -> [String: Any] {
        let images = Dictionary(uniqueKeysWithValues: (0..<imageCount).map { ("image-\($0)", [String: Any]()) })
        return ["catalog_items": Array(repeating: ["images": images], count: itemCount)]
    }

    private func creativeOffer(imageCount: Int) -> [String: Any] {
        let images = Dictionary(uniqueKeysWithValues: (0..<imageCount).map { ("image-\($0)", [String: Any]()) })
        return ["creative": ["images": images]]
    }

    private func catalog(_ type: String, template: [String: Any]) -> [String: Any] {
        var node: [String: Any] = ["template": template]
        if type == "CatalogCarouselCollection" {
            node["viewableItems"] = [1]
            node["peekThroughSize"] = [] as [Int]
        }
        return ["type": type, "node": node]
    }

    private static let fullPayload = Data("""
    {
      "session_id": "session-1",
      "session_token": { "token": "token-1", "expires_at": 1711038600000 },
      "page_instance_guid": "page-instance-1",
      "page_context": {
        "rokt_tag_id": "tag-1", "page_instance_guid": "page-instance-1", "page_id": "page-1", "page_type": "checkout",
        "language": "en", "is_page_detected": true, "page_variant_name": "variant-a",
        "partner_content_template": "template-1", "token": "ctx-token"
      },
      "plugins": [
        {
          "plugin": {
            "id": "plugin-1",
            "name": "Layout",
            "target_element_selector": "#target",
            "config": {
              "instance_guid": "plugin-instance-1",
              "token": "config-token",
              "slots": [
                {
                  "instance_guid": "slot-1",
                  "token": "slot-token",
                  "layout_variant": { "layout_variant_id": "variant-1", "module_name": "module-1" },
                  "offer": {
                    "campaign_id": "campaign-1",
                    "catalog_items": [
                      {
                        "instance_guid": "catalog-instance-1", "title": "Catalog title", "price": 9.99,
                        "custom_field": "varies-by-campaign"
                      }
                    ],
                    "creative": {
                      "referral_creative_id": "creative-1",
                      "instance_guid": "creative-instance-1",
                      "token": "creative-token",
                      "copy": { "title": "Hello" },
                      "images": { "hero": { "light": "https://example.com/light.png", "dark": "https://example.com/dark.png", "alt": "alt", "title": "title" } },
                      "links": { "privacy": { "url": "https://example.com/privacy", "title": "Privacy" } },
                      "icons": { "close": { "name": "close" } },
                      "response_options_map": {
                        "positive": {
                          "id": "ro-1",
                          "action": "url",
                          "instance_guid": "ro-instance-1",
                          "token": "ro-token",
                          "signal_type": "signal-response",
                          "short_label": "Yes",
                          "long_label": "Yes please",
                          "short_success_label": "Done",
                          "is_positive": true,
                          "url": "https://example.com/accept",
                          "ignore_branch": false
                        }
                      }
                    }
                  }
                }
              ]
            }
          }
        }
      ],
      "event_data": { "entity-1": { "token": "event-token", "events": { "impression": {} } } }
    }
    """.utf8)

    private static let minimalPayload = Data("""
    { "session_id": "session-2", "session_token": { "token": "token-2", "expires_at": 0 } }
    """.utf8)
}
