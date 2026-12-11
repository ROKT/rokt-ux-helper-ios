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

    func test_charges_progress_pages_for_outer_and_slot_indicators() throws {
        let slots = try [1, 2, 3].map { try layoutVariantSlot(progressIndicator(startPosition: $0)) }
        let cases = [
            ("OneByOneDistribution", [2], 12),
            ("GroupedDistribution", [2], 12),
            ("CarouselDistribution", [2], 12),
            ("CarouselDistribution", [1], 15)
        ]
        for (type, widths, expected) in cases {
            let outer: [String: Any] = [
                "type": "Column",
                "node": ["children": [distribution(type, viewableItems: widths), progressIndicator(startPosition: 0)]]
            ]
            let candidate = try placement("progress", slots: slots + [[:]], outerLayout: outer)
            try assertPlacementBudget(candidate, expected: expected, distributions: 1)
        }
    }

    func test_counts_grouped_page_after_omitting_missing_layouts() throws {
        let marker = try layoutVariantSlot(progressIndicator(startPosition: 1))
        let text = try layoutVariantSlot(["type": "BasicText", "node": ["value": "Example"]])
        let outer = distribution("GroupedDistribution", viewableItems: [2])
        let candidate = try placement("progress", slots: [marker, [:], marker, text], outerLayout: outer)

        // The two-item page mounts both indicators after the missing layout is omitted.
        try assertPlacementBudget(candidate, expected: 8, distributions: 1)
    }

    func test_paged_progress_budget_skips_indicators_before_start_page() throws {
        let late = try layoutVariantSlot(progressIndicator(startPosition: 2))
        let text = try layoutVariantSlot(["type": "BasicText", "node": ["value": "Example"]])
        for type in ["GroupedDistribution", "OneByOneDistribution"] {
            let beforeStart = try placement("progress", slots: [late, text, text], outerLayout: distribution(type))
            let onStartPage = try placement("progress", slots: [text, late, text], outerLayout: distribution(type))
            try assertPlacementBudget(beforeStart, expected: 4, distributions: 1)
            try assertPlacementBudget(onStartPage, expected: 6, distributions: 1)
        }
    }

    func test_carousel_progress_budget_uses_reachable_widths() throws {
        let slotLayout: [String: Any] = [
            "type": "Column",
            "node": ["children": [progressIndicator(startPosition: 33), progressIndicator(startPosition: 33)]]
        ]
        let slot = try layoutVariantSlot(slotLayout)
        let slots = Array(repeating: slot, count: 64)
        let widthTwo = try placement(
            "progress",
            slots: slots,
            outerLayout: distribution("CarouselDistribution", viewableItems: [2])
        )
        let unreachableNarrow = try placement(
            "progress",
            slots: slots,
            outerLayout: distribution("CarouselDistribution", viewableItems: [2, 1])
        )
        let reachableNarrow = try placement(
            "progress",
            slots: slots,
            outerLayout: distribution("CarouselDistribution", viewableItems: [2, 1]),
            breakpoints: ["wide": 400]
        )

        try assertPlacementBudget(widthTwo, expected: 193, distributions: 1)
        try assertPlacementBudget(unreachableNarrow, expected: 193, distributions: 1)
        let rejected = try decodePlacements([reachableNarrow, placement("valid")])
        XCTAssertEqual(rejected.rejectedPlacements, [.expandedLayoutNodes(count: 4_289, distributions: 1)])
    }

    func test_grouped_progress_budget_counts_only_slots_on_the_same_page() throws {
        let marker = try layoutVariantSlot(progressIndicator(startPosition: 1))
        let text = try layoutVariantSlot(["type": "BasicText", "node": ["value": "Example"]])
        let outer = distribution("GroupedDistribution", viewableItems: [2])
        let candidate = try placement("progress", slots: [marker, text, marker, text, text], outerLayout: outer)

        // Six layout nodes plus at most five markers. The two markers never mount together.
        try assertPlacementBudget(candidate, expected: 11, distributions: 1)
    }

    func test_grouped_distribution_uses_only_reachable_breakpoint_widths() throws {
        let marker = try layoutVariantSlot(progressIndicator(startPosition: 1))
        let outer = distribution("GroupedDistribution", viewableItems: [1, 2, 1])
        let slots = [marker, marker, marker]
        let withoutBreakpoint = try placement("progress", slots: slots, outerLayout: outer)
        let withBreakpoint = try placement("progress", slots: slots, outerLayout: outer, breakpoints: ["wide": 400])
        let equalBreakpoints = ["wide": 400, "wider": 400]
        let withEqualBreakpoints = try placement("progress", slots: slots, outerLayout: outer, breakpoints: equalBreakpoints)
        let shortWidths = distribution("GroupedDistribution", viewableItems: [1, 2])
        let withClampedWidth = try placement("progress", slots: slots, outerLayout: shortWidths, breakpoints: equalBreakpoints)

        try assertPlacementBudget(withoutBreakpoint, expected: 7, distributions: 1)
        try assertPlacementBudget(withBreakpoint, expected: 8, distributions: 1)
        try assertPlacementBudget(withEqualBreakpoints, expected: 7, distributions: 1)
        try assertPlacementBudget(withClampedWidth, expected: 8, distributions: 1)
    }

    func test_catalog_progress_markers_count_only_when_a_template_can_mount() throws {
        let template: [String: Any] = ["type": "Column", "node": ["children": [progressIndicator(startPosition: 1)]]]
        let outer = distribution("OneByOneDistribution")
        let item: [String: Any] = ["instance_guid": "example-item", "title": "Example"]
        for type in ["CatalogStackedCollection", "CatalogCombinedCollection"] {
            let layout = catalog(type, template: template)
            var slot = try layoutVariantSlot(layout)
            let creative: [String: Any] = ["instance_guid": "example-creative"]
            slot["offer"] = ["creative": creative, "catalog_items": [] as [[String: Any]]]
            let empty = try placement("progress", slots: [slot], outerLayout: outer)
            slot["offer"] = ["catalog_items": [item]]
            let creativeLess = try placement("progress", slots: [slot], outerLayout: outer)
            slot["offer"] = ["creative": creative, "catalog_items": [item]]
            let populated = try placement("progress", slots: [slot], outerLayout: outer)

            try assertPlacementBudget(empty, expected: 4, distributions: 1)
            try assertPlacementBudget(creativeLess, expected: 4, distributions: 1)
            try assertPlacementBudget(populated, expected: 5, distributions: 1)
        }
    }

    func test_mutually_exclusive_when_branches_do_not_sum_progress_views() throws {
        func whenBranch(_ predicate: [String: Any], child: [String: Any], fadeOutMs: Int? = nil) -> [String: Any] {
            var node: [String: Any] = ["predicates": [predicate], "children": [child]]
            if let fadeOutMs {
                node["transition"] = ["outTransition": [["type": "FadeOut", "settings": ["duration": fadeOutMs]]]]
            }
            return ["type": "When", "node": node]
        }
        let slotLayout: [String: Any] = [
            "type": "Column",
            "node": ["children": [progressIndicator(startPosition: 1), progressIndicator(startPosition: 1)]]
        ]
        let slots = try Array(repeating: layoutVariantSlot(slotLayout), count: 32)
        let narrow = whenBranch(
            ["type": "Breakpoint", "predicate": ["condition": "is-below", "value": "wide"]],
            child: distribution("CarouselDistribution", viewableItems: [1])
        )
        let wide = whenBranch(
            ["type": "Breakpoint", "predicate": ["condition": "is-above", "value": "wide"]],
            child: distribution("CarouselDistribution", viewableItems: [1])
        )
        let notExact = whenBranch(
            ["type": "Breakpoint", "predicate": ["condition": "is-not", "value": "wide"]],
            child: distribution("CarouselDistribution", viewableItems: [1])
        )
        let fadingNarrow = whenBranch(
            ["type": "Breakpoint", "predicate": ["condition": "is-below", "value": "wide"]],
            child: distribution("CarouselDistribution", viewableItems: [1]),
            fadeOutMs: 300
        )
        let exclusive = try placement(
            "progress",
            slots: slots,
            outerLayout: ["type": "Column", "node": ["children": [narrow, wide]]],
            breakpoints: ["wide": 400]
        )
        let overlapping = try placement(
            "progress",
            slots: slots,
            outerLayout: ["type": "Column", "node": ["children": [narrow, notExact]]],
            breakpoints: ["wide": 400]
        )
        let fadingOverlap = try placement(
            "progress",
            slots: slots,
            outerLayout: ["type": "Column", "node": ["children": [fadingNarrow, wide]]],
            breakpoints: ["wide": 400]
        )

        // 5 outer + 2 * 96 slot nodes + 2,048 progress views from whichever branch matches the width.
        try assertPlacementBudget(exclusive, expected: 2_245, distributions: 2)
        let rejected = try decodePlacements([overlapping, placement("valid")])
        XCTAssertEqual(rejected.rejectedPlacements, [.expandedLayoutNodes(count: 4_293, distributions: 2)])
        // A fade-out transition keeps the outgoing branch mounted alongside the incoming branch.
        let rejectedFade = try decodePlacements([fadingOverlap, placement("valid")])
        XCTAssertEqual(rejectedFade.rejectedPlacements, [.expandedLayoutNodes(count: 4_293, distributions: 2)])

        let marker = try layoutVariantSlot(progressIndicator(startPosition: 1))
        let light = whenBranch(
            ["type": "DarkMode", "predicate": ["condition": "is", "value": false]],
            child: distribution("OneByOneDistribution")
        )
        let dark = whenBranch(
            ["type": "DarkMode", "predicate": ["condition": "is", "value": true]],
            child: distribution("OneByOneDistribution")
        )
        let darkModePlacement = try placement(
            "progress",
            slots: [marker, marker],
            outerLayout: ["type": "Column", "node": ["children": [light, dark]]]
        )
        // 5 outer + 4 slot nodes + 2 progress views from the active color scheme.
        try assertPlacementBudget(darkModePlacement, expected: 11, distributions: 2)

        let disabled = whenBranch(
            ["type": "StaticBoolean", "predicate": ["condition": "is-true", "value": false]],
            child: distribution("OneByOneDistribution")
        )
        let staticPlacement = try placement(
            "progress",
            slots: [marker, marker],
            outerLayout: ["type": "Column", "node": ["children": [disabled]]]
        )
        // The transform still builds the disabled branch (3 outer + 2 slot nodes), but it never mounts progress views.
        try assertPlacementBudget(staticPlacement, expected: 5, distributions: 1)

        // An inactive dark-only carousel still leaves its item count in LayoutState for light-only outer indicators.
        let text = try layoutVariantSlot(["type": "BasicText", "node": ["value": "Example"]])
        let darkCarousel = whenBranch(
            ["type": "DarkMode", "predicate": ["condition": "is", "value": true]],
            child: distribution("CarouselDistribution", viewableItems: [1])
        )
        let lightIndicators: [String: Any] = [
            "type": "When",
            "node": [
                "predicates": [["type": "DarkMode", "predicate": ["condition": "is", "value": false]]],
                "children": Array(repeating: progressIndicator(startPosition: 1), count: 40)
            ]
        ]
        let persistedState = try placement(
            "progress",
            slots: Array(repeating: text, count: 128),
            outerLayout: ["type": "Column", "node": ["children": [darkCarousel, lightIndicators]]]
        )
        // 44 outer + 128 slot nodes + 40 * 128 persisted-page progress views = 5,292.
        let rejectedPersisted = try decodePlacements([persistedState, placement("valid")])
        XCTAssertEqual(rejectedPersisted.rejectedPlacements, [.expandedLayoutNodes(count: 5_292, distributions: 1)])
    }

    func test_position_gated_slot_indicators_count_only_matching_slots() throws {
        let slotLayout: [String: Any] = [
            "type": "When",
            "node": [
                "predicates": [["type": "Position", "predicate": ["condition": "is", "value": "0"]]],
                "children": [progressIndicator(startPosition: 1), progressIndicator(startPosition: 1)]
            ]
        ]
        let slots = try Array(repeating: layoutVariantSlot(slotLayout), count: 64)
        let candidate = try placement(
            "progress",
            slots: slots,
            outerLayout: distribution("CarouselDistribution", viewableItems: [1])
        )

        // 1 outer + 64 * 3 slot nodes + 2 * 64 progress views from slot 0 alone.
        try assertPlacementBudget(candidate, expected: 321, distributions: 1)

        // Complementary negative position branches share one totalOffers value per state, so each slot mounts one indicator.
        let lastSlotBranch: [String: Any] = [
            "type": "When",
            "node": [
                "predicates": [["type": "Position", "predicate": ["condition": "is", "value": "-1"]]],
                "children": [progressIndicator(startPosition: 1)]
            ]
        ]
        let otherSlotsBranch: [String: Any] = [
            "type": "When",
            "node": [
                "predicates": [["type": "Position", "predicate": ["condition": "is-not", "value": "-1"]]],
                "children": [progressIndicator(startPosition: 1)]
            ]
        ]
        let complementarySlot = try layoutVariantSlot([
            "type": "Column",
            "node": ["children": [lastSlotBranch, otherSlotsBranch]]
        ])
        let complementary = try placement(
            "progress",
            slots: Array(repeating: complementarySlot, count: 61),
            outerLayout: distribution("CarouselDistribution", viewableItems: [1])
        )
        // 1 outer + 61 * 5 slot nodes + 61 * 61 progress views = 4,027.
        try assertPlacementBudget(complementary, expected: 4_027, distributions: 1)

        // A wide-only carousel excludes middle breakpoint widths that cannot apply in its width region.
        let lateSlot = try layoutVariantSlot([
            "type": "Column",
            "node": ["children": [progressIndicator(startPosition: 33), progressIndicator(startPosition: 33)]]
        ])
        let wideCarousel: [String: Any] = [
            "type": "When",
            "node": [
                "predicates": [["type": "Breakpoint", "predicate": ["condition": "is-above", "value": "wide"]]],
                "children": [distribution("CarouselDistribution", viewableItems: [2, 1, 2])]
            ]
        ]
        let wideOnly = try placement(
            "progress",
            slots: Array(repeating: lateSlot, count: 64),
            outerLayout: wideCarousel,
            breakpoints: ["mid": 400, "wide": 800]
        )
        // 2 outer + 64 * 3 slot nodes + 0 progress views (width 2 yields 32 pages, below startPosition 33).
        try assertPlacementBudget(wideOnly, expected: 194, distributions: 1)
    }

    func test_unmounted_carousel_binding_counts_against_persistent_wide_group() throws {
        let lightSlot = try layoutVariantSlot([
            "type": "When",
            "node": [
                "predicates": [["type": "DarkMode", "predicate": ["condition": "is", "value": false]]],
                "children": [progressIndicator(startPosition: 1)]
            ]
        ])
        let darkCarousel: [String: Any] = [
            "type": "When",
            "node": [
                "predicates": [["type": "DarkMode", "predicate": ["condition": "is", "value": true]]],
                "children": [distribution("CarouselDistribution", viewableItems: [1])]
            ]
        ]
        let lightGroup: [String: Any] = [
            "type": "When",
            "node": [
                "predicates": [["type": "DarkMode", "predicate": ["condition": "is", "value": false]]],
                "children": [distribution("GroupedDistribution", viewableItems: [128])]
            ]
        ]
        let slots = Array(repeating: lightSlot, count: 128)
        let persistentGroup = try placement(
            "progress",
            slots: slots,
            outerLayout: [
                "type": "Column",
                "node": ["children": [distribution("GroupedDistribution", viewableItems: [128]), darkCarousel]]
            ]
        )
        let exclusiveBranches = try placement(
            "progress",
            slots: slots,
            outerLayout: ["type": "Column", "node": ["children": [lightGroup, darkCarousel]]]
        )

        // 4 outer + 2 * 256 slot nodes + 128 * 128 progress views when the unmounted carousel keeps supplying 128 pages.
        let rejected = try decodePlacements([persistentGroup, placement("valid")])
        XCTAssertEqual(rejected.rejectedPlacements, [.expandedLayoutNodes(count: 16_900, distributions: 2)])
        // Mutually exclusive branches re-register LayoutState on mount: 5 outer + 2 * 256 slot nodes + 128 progress views.
        try assertPlacementBudget(exclusiveBranches, expected: 645, distributions: 2)

        // Two width-2 carousels reach at most page 31, so light-only indicators starting at page 33 never render.
        let lightLateSlot = try layoutVariantSlot([
            "type": "When",
            "node": [
                "predicates": [["type": "DarkMode", "predicate": ["condition": "is", "value": false]]],
                "children": [progressIndicator(startPosition: 33), progressIndicator(startPosition: 33)]
            ]
        ])
        let darkWideCarousel: [String: Any] = [
            "type": "When",
            "node": [
                "predicates": [["type": "DarkMode", "predicate": ["condition": "is", "value": true]]],
                "children": [distribution("CarouselDistribution", viewableItems: [2])]
            ]
        ]
        let pairedCarousels = try placement(
            "progress",
            slots: Array(repeating: lightLateSlot, count: 64),
            outerLayout: [
                "type": "Column",
                "node": ["children": [distribution("CarouselDistribution", viewableItems: [2]), darkWideCarousel]]
            ]
        )
        // 4 outer + 2 * 192 slot nodes + 0 progress views.
        try assertPlacementBudget(pairedCarousels, expected: 388, distributions: 2)
    }

    func test_carousel_rotation_counts_wide_slot_indicators_before_deferred_resize() throws {
        let wideLateSlot = try layoutVariantSlot([
            "type": "When",
            "node": [
                "predicates": [["type": "Breakpoint", "predicate": ["condition": "is-above", "value": "wide"]]],
                "children": [progressIndicator(startPosition: 18)]
            ]
        ])
        let rotatingCarousel = try placement(
            "progress",
            slots: Array(repeating: wideLateSlot, count: 128),
            outerLayout: distribution("CarouselDistribution", viewableItems: [1, 8]),
            breakpoints: ["wide": 600]
        )

        // 1 outer + 128 * 2 slot nodes + 128 * (128 - 17) progress views before async resize updates viewableItems.
        let rejected = try decodePlacements([rotatingCarousel, placement("valid")])
        XCTAssertEqual(rejected.rejectedPlacements, [.expandedLayoutNodes(count: 14_465, distributions: 1)])
    }

    func test_shared_carousel_counts_initial_width_one_on_later_pages() throws {
        let text = try layoutVariantSlot(["type": "BasicText", "node": ["value": "Example"]])
        let late = try layoutVariantSlot(progressIndicator(startPosition: 3))
        let outer: [String: Any] = [
            "type": "Column",
            "node": ["children": [distribution("CarouselDistribution", viewableItems: [2]), distribution("OneByOneDistribution")]]
        ]
        let candidate = try placement("progress", slots: [text, text, late, text], outerLayout: outer)

        // Before onLoad resizes the carousel, width 1 produces 4 pages; with OneByOne on slot 2, both mount late's 2 views.
        try assertPlacementBudget(candidate, expected: 15, distributions: 2)
    }

    func test_grouped_page_accounts_for_a_shared_progress_binding() throws {
        let slot = try layoutVariantSlot(progressIndicator(startPosition: 1))
        let withOneByOne: [String: Any] = [
            "type": "Column",
            "node": ["children": [distribution("GroupedDistribution", viewableItems: [2]), distribution("OneByOneDistribution")]]
        ]
        let withNarrowGroup: [String: Any] = [
            "type": "Column",
            "node": [
                "children": [
                    distribution("GroupedDistribution", viewableItems: [2]),
                    distribution("GroupedDistribution", viewableItems: [1])
                ]
            ]
        ]

        // OneByOne does not write viewableItems, so Grouped([2]) cannot mount two slots while reporting three pages.
        try assertPlacementBudget(try placement("progress", slots: [slot, slot, slot], outerLayout: withOneByOne),
                                  expected: 15, distributions: 2)
        // A second grouped distribution at width 1 can supply three pages while the first mounts two slots.
        try assertPlacementBudget(try placement("progress", slots: [slot, slot, slot], outerLayout: withNarrowGroup),
                                  expected: 18, distributions: 2)
    }

    func test_shared_progress_binding_counts_only_grouped_slots_on_the_same_page() throws {
        let marker = try layoutVariantSlot(progressIndicator(startPosition: 1))
        let text = try layoutVariantSlot(["type": "BasicText", "node": ["value": "Example"]])
        let outer: [String: Any] = [
            "type": "Column",
            "node": ["children": [distribution("GroupedDistribution", viewableItems: [2]), distribution("OneByOneDistribution")]]
        ]
        let candidate = try placement("progress", slots: [marker, text, marker, text, text], outerLayout: outer)

        // Both distributions can use five progress markers, but each mounts only one indicator at a time.
        try assertPlacementBudget(candidate, expected: 23, distributions: 2)
    }

    func test_shared_one_by_one_progress_binding_requires_owner_on_later_page() throws {
        let late = try layoutVariantSlot(progressIndicator(startPosition: 2))
        let text = try layoutVariantSlot(["type": "BasicText", "node": ["value": "Example"]])
        let outer: [String: Any] = [
            "type": "Column",
            "node": ["children": [distribution("OneByOneDistribution"), distribution("OneByOneDistribution")]]
        ]
        let candidate = try placement("progress", slots: [late, text, text], outerLayout: outer)

        // The distribution supplying the shared progress index must be on slot 1 or 2 before slot 0's indicator mounts.
        try assertPlacementBudget(candidate, expected: 11, distributions: 2)
    }

    func test_shared_wide_groups_require_width_one_supplier_for_initial_page_count() throws {
        let marker = try layoutVariantSlot(progressIndicator(startPosition: 1))
        let slots = Array(repeating: marker, count: 128)
        let wideGroup = distribution("GroupedDistribution", viewableItems: [16])
        let responsiveGroup = distribution("GroupedDistribution", viewableItems: [1, 16])
        let wideWithOneByOne = distribution("GroupedDistribution", viewableItems: [32])
        let twoWide = try placement("progress", slots: slots,
                                    outerLayout: ["type": "Column", "node": ["children": [wideGroup, wideGroup]]])
        let twoResponsive = try placement(
            "progress",
            slots: slots,
            outerLayout: ["type": "Column", "node": ["children": [responsiveGroup, responsiveGroup]]],
            breakpoints: ["wide": 400]
        )
        let wideBesideOneByOne = try placement(
            "progress",
            slots: slots,
            outerLayout: ["type": "Column", "node": ["children": [wideWithOneByOne, distribution("OneByOneDistribution")]]]
        )

        // 259 base nodes plus 16 * 128 + 1 * 128 progress views; the group supplying 128 pages stays at width 1.
        try assertPlacementBudget(twoWide, expected: 2_435, distributions: 2)
        try assertPlacementBudget(twoResponsive, expected: 2_435, distributions: 2)
        // OneByOne does not write viewableItems, so the width-32 group supplies 128 pages only while at width 1 (259 + 256).
        try assertPlacementBudget(wideBesideOneByOne, expected: 515, distributions: 2)
    }

    func test_progress_indicator_without_a_distribution_uses_one_page() throws {
        let slot = try layoutVariantSlot(progressIndicator(startPosition: 1))
        let candidate = try placement("progress", slots: [slot, slot], outerLayout: progressIndicator(startPosition: 1))

        try assertPlacementBudget(candidate, expected: 2, distributions: 0)
    }

    func test_positive_fade_out_when_counts_false_static_and_nonmatching_position_predicates() throws {
        let fadeOut: [String: Any] = ["outTransition": [["type": "FadeOut", "settings": ["duration": 300]]]]
        let text = try layoutVariantSlot(["type": "BasicText", "node": ["value": "Example"]])
        let falseStaticOuter: [String: Any] = [
            "type": "Column",
            "node": [
                "children": [
                    distribution("OneByOneDistribution"),
                    [
                        "type": "When",
                        "node": [
                            "predicates": [["type": "StaticBoolean", "predicate": ["condition": "is-true", "value": false]]],
                            "transition": fadeOut,
                            "children": [progressIndicator(startPosition: 1)]
                        ]
                    ]
                ]
            ]
        ]
        // 4 outer + 3 slot nodes + 3 progress views because positive fade-out mounts the false static branch on load.
        try assertPlacementBudget(
            try placement("progress", slots: [text, text, text], outerLayout: falseStaticOuter),
            expected: 10,
            distributions: 1
        )

        let nonmatchingPositionSlot = try layoutVariantSlot([
            "type": "When",
            "node": [
                "predicates": [["type": "Position", "predicate": ["condition": "is", "value": "99"]]],
                "transition": fadeOut,
                "children": [progressIndicator(startPosition: 1)]
            ]
        ])
        // 1 outer + 3 * 2 slot nodes + 3 progress views because positive fade-out mounts the nonmatching position branch on load.
        try assertPlacementBudget(
            try placement(
                "progress",
                slots: [nonmatchingPositionSlot, nonmatchingPositionSlot, nonmatchingPositionSlot],
                outerLayout: distribution("OneByOneDistribution")
            ),
            expected: 10,
            distributions: 1
        )
    }

    func test_unreachable_sole_distribution_uses_one_page_for_outer_progress_indicators() throws {
        let text = try layoutVariantSlot(["type": "BasicText", "node": ["value": "Example"]])
        let unreachableDistribution: [String: Any] = [
            "type": "When",
            "node": [
                "predicates": [
                    ["type": "Breakpoint", "predicate": ["condition": "is-above", "value": "wide"]],
                    ["type": "Breakpoint", "predicate": ["condition": "is-below", "value": "narrow"]]
                ],
                "children": [distribution("OneByOneDistribution")]
            ]
        ]
        let outer: [String: Any] = [
            "type": "Column",
            "node": ["children": [progressIndicator(startPosition: 1), unreachableDistribution]]
        ]
        let candidate = try placement(
            "progress",
            slots: [text, text, text, text],
            outerLayout: outer,
            breakpoints: ["narrow": 300, "wide": 600]
        )

        // 4 outer + 4 slot nodes + 1 progress view (the unreachable distribution cannot write totalItems).
        try assertPlacementBudget(candidate, expected: 9, distributions: 1)
    }

    func test_decoded_slot_variants_clear_layout_expansion_after_config_decode() throws {
        let slot = try layoutVariantSlot(progressIndicator(startPosition: 1))
        let response = try decodePlacements([
            placement("valid", slots: [slot], outerLayout: distribution("OneByOneDistribution"))
        ])

        let variant = try XCTUnwrap(response.plugins?.first?.plugin?.config?.slots.first?.layoutVariant)
        XCTAssertNotNil(variant.layoutVariantSchema)
        XCTAssertNil(variant.layoutExpansion)
    }

    func test_mutually_exclusive_global_custom_state_carousels_do_not_double_count_progress_views() throws {
        let slot = try layoutVariantSlot([
            "type": "Column",
            "node": ["children": [progressIndicator(startPosition: 1), progressIndicator(startPosition: 1)]]
        ])
        let whenModeZero: [String: Any] = [
            "type": "When",
            "node": [
                "predicates": [["type": "CustomState", "predicate": ["key": "mode", "condition": "is", "value": 0]]],
                "children": [distribution("CarouselDistribution", viewableItems: [1])]
            ]
        ]
        let whenModeNotZero: [String: Any] = [
            "type": "When",
            "node": [
                "predicates": [["type": "CustomState", "predicate": ["key": "mode", "condition": "is-not", "value": 0]]],
                "children": [distribution("CarouselDistribution", viewableItems: [1])]
            ]
        ]
        let outer: [String: Any] = ["type": "Column", "node": ["children": [whenModeZero, whenModeNotZero]]]
        let candidate = try placement("progress", slots: Array(repeating: slot, count: 32), outerLayout: outer)

        // 5 outer + 2 * 32 * 3 slot nodes + 32 * 2 * 32 progress views (only one carousel renders at a time).
        try assertPlacementBudget(candidate, expected: 2_245, distributions: 2)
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

    func test_many_breakpoint_and_custom_state_distributions_fall_back_to_conservative_progress_budget() throws {
        let breakpoints = Dictionary(uniqueKeysWithValues: (0..<64).map { ("bp\($0)", ($0 + 1) * 100) })
        var children: [[String: Any]] = [progressIndicator(startPosition: 1)]
        for keyIndex in 0..<6 {
            let key = "k\(keyIndex)"
            children.append([
                "type": "When",
                "node": [
                    "predicates": [["type": "CustomState", "predicate": ["key": key, "condition": "is", "value": 0]]],
                    "children": [distribution("OneByOneDistribution")]
                ]
            ])
            children.append([
                "type": "When",
                "node": [
                    "predicates": [["type": "CustomState", "predicate": ["key": key, "condition": "is-not", "value": 0]]],
                    "children": [distribution("OneByOneDistribution")]
                ]
            ])
        }
        children.append([
            "type": "When",
            "node": [
                "predicates": [["type": "DarkMode", "predicate": ["condition": "is", "value": true]]],
                "children": [distribution("OneByOneDistribution")]
            ]
        ])
        for index in 0..<500 {
            let condition = index.isMultiple(of: 2) ? "is-above" : "is-below"
            let bpKey = "bp\(index % 64)"
            children.append([
                "type": "When",
                "node": [
                    "predicates": [["type": "Breakpoint", "predicate": ["condition": condition, "value": bpKey]]],
                    "children": [distribution("OneByOneDistribution")]
                ]
            ])
        }
        let outer: [String: Any] = ["type": "Column", "node": ["children": children]]
        let candidate = try placement("progress", slots: [[:]], outerLayout: outer, breakpoints: breakpoints)

        let response = try decodePlacements([candidate])
        XCTAssertTrue(response.rejectedPlacements.isEmpty)
        XCTAssertEqual(response.plugins?.compactMap { $0.plugin?.id }, ["progress"])
    }

    func test_many_slot_predicates_and_progress_indicators_reject_without_stalling() throws {
        let breakpoints = Dictionary(uniqueKeysWithValues: (0..<8).map { ("bp\($0)", ($0 + 1) * 100) })
        let predicates: [[String: Any]] = Array(
            repeating: ["type": "Position", "predicate": ["condition": "is-not", "value": "99"]],
            count: 2000
        )
        let indicators = Array(repeating: progressIndicator(startPosition: 1), count: 20)
        let slotLayout: [String: Any] = [
            "type": "When",
            "node": ["predicates": predicates, "children": indicators]
        ]
        let slot = try layoutVariantSlot(slotLayout)
        let outer: [String: Any] = [
            "type": "Column",
            "node": [
                "children": [
                    [
                        "type": "When",
                        "node": [
                            "predicates": [
                                ["type": "DarkMode", "predicate": ["condition": "is", "value": true]],
                                ["type": "Breakpoint", "predicate": ["condition": "is-above", "value": "bp0"]]
                            ],
                            "children": [distribution("OneByOneDistribution")]
                        ]
                    ]
                ]
            ]
        ]
        let candidate = try placement(
            "over-budget",
            slots: Array(repeating: slot, count: 128),
            outerLayout: outer,
            breakpoints: breakpoints
        )

        let response = try decodePlacements([candidate, try placement("valid")])
        XCTAssertEqual(response.plugins?.compactMap { $0.plugin?.id }, ["valid"])
        XCTAssertEqual(response.rejectedPlacements.count, 1)
        if case .expandedLayoutNodes(let count, let distributions, let limit)? = response.rejectedPlacements.first {
            XCTAssertGreaterThan(count, limit)
            XCTAssertEqual(distributions, 1)
        } else {
            XCTFail("Expected expandedLayoutNodes rejection, got \(response.rejectedPlacements)")
        }
    }

    func test_large_viewable_items_and_breakpoints_fall_back_to_conservative_progress_budget() throws {
        let breakpoints = Dictionary(uniqueKeysWithValues: (0..<2000).map { ("bp\($0)", ($0 + 1) * 10) })
        let viewableItems = Array(repeating: 2, count: 2000)
        var children: [[String: Any]] = [progressIndicator(startPosition: 1)]
        children.append([
            "type": "When",
            "node": [
                "predicates": [["type": "DarkMode", "predicate": ["condition": "is", "value": true]]],
                "children": [distribution("OneByOneDistribution")]
            ]
        ])
        for index in 0..<16 {
            children.append([
                "type": "When",
                "node": [
                    "predicates": [["type": "Breakpoint", "predicate": ["condition": "is-above", "value": "bp\(index)"]]],
                    "children": [distribution("GroupedDistribution", viewableItems: viewableItems)]
                ]
            ])
        }
        for _ in 0..<84 {
            children.append(distribution("GroupedDistribution", viewableItems: viewableItems))
        }
        let outer: [String: Any] = ["type": "Column", "node": ["children": children]]
        let candidate = try placement("progress", slots: [[:]], outerLayout: outer, breakpoints: breakpoints)

        let response = try decodePlacements([candidate])
        XCTAssertTrue(response.rejectedPlacements.isEmpty)
        XCTAssertEqual(response.plugins?.compactMap { $0.plugin?.id }, ["progress"])
    }

    // MARK: - Fixtures

    private func decodePlacements(_ plugins: [[String: Any]], nodeLimit: Int? = nil) throws -> SelectResponse {
        let decoder = JSONDecoder()
        if let nodeLimit {
            decoder.userInfo[try XCTUnwrap(SelectDecodeLimits.expandedLayoutNodeLimitKey)] = nodeLimit
        }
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
        outerLayout: [String: Any]? = ["type": "Column", "node": ["children": [] as [String]]],
        breakpoints: [String: Int]? = nil
    ) throws -> [String: Any] {
        var config: [String: Any] = ["slots": slots]
        if let outerLayout {
            var schema: [String: Any] = ["layout": outerLayout]
            if let breakpoints { schema["breakpoints"] = breakpoints }
            let layout = try JSONSerialization.data(withJSONObject: schema)
            config["outer_layout_schema"] = try XCTUnwrap(String(bytes: layout, encoding: .utf8))
        }
        return ["plugin": ["id": id, "config": config]]
    }

    private func assertPlacementBudget(_ candidate: [String: Any], expected: Int, distributions: Int) throws {
        let placements = try [candidate, placement("valid")]
        let atLimit = try decodePlacements(placements, nodeLimit: expected)
        XCTAssertTrue(atLimit.rejectedPlacements.isEmpty)
        XCTAssertEqual(atLimit.plugins?.compactMap { $0.plugin?.id }, ["progress", "valid"])

        let limit = expected - 1
        let belowLimit = try decodePlacements(placements, nodeLimit: limit)
        let error = SelectDecodeLimits.Exceeded.expandedLayoutNodes(count: expected, distributions: distributions, limit: limit)
        XCTAssertEqual(belowLimit.rejectedPlacements, [error])
        XCTAssertTrue(belowLimit.rejectedPlacements.first?.description.hasSuffix(", above \(limit)") == true)
        XCTAssertEqual(belowLimit.getPageModel(useDiagnosticEvents: false)?.layoutPlugins?.map(\.pluginId), ["valid"])
    }

    private func layoutVariantSlot(_ layout: [String: Any]) throws -> [String: Any] {
        let schema = try JSONSerialization.data(withJSONObject: layout)
        return ["layout_variant": ["layout_variant_schema": try XCTUnwrap(String(bytes: schema, encoding: .utf8))]]
    }

    private func column(childCount: Int) -> [String: Any] {
        let leaf: [String: Any] = ["type": "BasicText", "node": ["value": "Example"]]
        return ["type": "Column", "node": ["children": Array(repeating: leaf, count: childCount)]]
    }

    private func progressIndicator(startPosition: Int) -> [String: Any] {
        ["type": "ProgressIndicator", "node": ["indicator": "%^STATE.IndicatorPosition^%", "startPosition": startPosition]]
    }

    private func distribution(_ type: String, viewableItems: [Int] = [1]) -> [String: Any] {
        let transition: [String: Any] = ["type": "FadeInOut", "settings": ["duration": 0]]
        switch type {
        case "CarouselDistribution":
            return ["type": type, "node": ["viewableItems": viewableItems, "peekThroughSize": [] as [Int]]]
        case "GroupedDistribution":
            return ["type": type, "node": ["viewableItems": viewableItems, "transition": transition]]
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
