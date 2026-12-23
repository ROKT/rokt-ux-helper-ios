import DcuiSchema
import ViewInspector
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
        let fittingSlotNodeCount = (SelectDecodeLimits.maxExpandedLayoutCost - distributions - 1)/distributions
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

        // 4 outer nodes + 1 extra predicate + 4 slot nodes + 1 progress view (the unreachable distribution cannot write totalItems).
        try assertPlacementBudget(candidate, expected: 10, distributions: 1)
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
        let fittingSlotNodeCount = (SelectDecodeLimits.maxExpandedLayoutCost - 6)/2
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
            .expandedLayoutNodes(count: 6 + 2 * (fittingSlotNodeCount + 1), distributions: 2,
                                 limit: SelectDecodeLimits.maxExpandedLayoutCost)
        ])
    }

    func test_reports_each_rejected_placement_as_a_warning_diagnostic() throws {
        let response = try decodePlacements([
            placement("over-slot-limit", slots: Array(repeating: [String: Any](), count: SelectDecodeLimits.maxSlotCount + 1)),
            placement(
                "over-catalog-limit",
                slots: [["offer": catalogOffer(itemCount: SelectDecodeLimits.maxCatalogItemCount + 1)]]
            ),
            placement("valid")
        ])
        var diagnostics: [RoktEventRequest] = []
        let processor = MockEventProcessor { event in
            if event.eventType == .SignalSdkDiagnostic { diagnostics.append(event) }
        }

        RoktUX().reportRejectedPlacements(response, processor: processor)

        XCTAssertEqual(diagnostics.count, 2)
        let stackTraces = diagnostics.map { event in
            Dictionary(uniqueKeysWithValues: (event.eventData ?? []).map { ($0.name, $0.value) })
        }
        for (diagnostic, values) in zip(diagnostics, stackTraces) {
            XCTAssertEqual(diagnostic.sessionId, "session-fixture")
            XCTAssertEqual(values[kErrorCode], kValidationErrorCode)
            XCTAssertEqual(values[kErrorSeverity], Severity.warning.rawValue)
        }
        XCTAssertEqual(
            stackTraces.map { $0[kErrorStackTrace] },
            [
                "Skipped oversized placement: more than 128 slots",
                "Skipped oversized placement: an offer with more than 128 catalog items"
            ]
        )
    }

    func test_caps_rejected_placement_diagnostics_with_summary() throws {
        XCTAssertEqual(RoktUX.maxReportedRejectedPlacements, 5)
        let rejectedCount = 7
        let oversizedSlots = Array(repeating: [String: Any](), count: SelectDecodeLimits.maxSlotCount + 1)
        let placements = try (0..<rejectedCount).map {
            try placement("over-limit-\($0)", slots: oversizedSlots)
        } + [placement("valid")]
        let response = try decodePlacements(placements)
        var diagnostics: [RoktEventRequest] = []
        let processor = MockEventProcessor { event in
            if event.eventType == .SignalSdkDiagnostic { diagnostics.append(event) }
        }

        RoktUX().reportRejectedPlacements(response, processor: processor)

        XCTAssertEqual(diagnostics.count, 5)
        let traces = diagnostics.compactMap { event in
            event.eventData.first { $0.name == kErrorStackTrace }?.value
        }
        XCTAssertEqual(
            Array(traces.dropLast()),
            Array(repeating: "Skipped oversized placement: more than 128 slots", count: 4)
        )
        XCTAssertEqual(
            traces.last,
            "Skipped 3 additional oversized placements (7 total)"
        )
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

    func test_first_placement_catalog_size_rejection_falls_back_to_later_renderable_placement() throws {
        let oversizedOffer = ["offer": catalogOffer(itemCount: SelectDecodeLimits.maxCatalogItemCount + 1)]
        let fallbackResponse = try decodePlacements([
            placement("over-limit", slots: [oversizedOffer]),
            placement("no-layout", outerLayout: nil),
            placement("valid")
        ])

        XCTAssertEqual(
            fallbackResponse.getPageModel(useDiagnosticEvents: false)?.layoutPlugins?.map(\.pluginId),
            ["no-layout", "valid"]
        )
        XCTAssertEqual(fallbackResponse.rejectedPlacements, [.catalogItems])

        // When the first placement survives without an outer layout, the first-placement rule still holds.
        let strictResponse = try decodePlacements([
            placement("no-layout", outerLayout: nil),
            placement("over-limit", slots: [oversizedOffer]),
            placement("valid")
        ])
        XCTAssertNil(strictResponse.getPageModel(useDiagnosticEvents: false))
        XCTAssertEqual(strictResponse.rejectedPlacements, [.catalogItems])
    }

    func test_rejects_only_the_placement_whose_catalog_item_group_exceeds_max_id_count() throws {
        let count = SelectDecodeLimits.maxCatalogItemGroupIdCount
        let overOffer: [String: Any] = [
            "catalog_item_group": ["group_id": "g1", "catalog_item_ids": Array(repeating: "item", count: count + 1)]
        ]
        let atOffer: [String: Any] = [
            "catalog_item_group": ["group_id": "g1", "catalog_item_ids": Array(repeating: "item", count: count)]
        ]
        let response = try decodePlacements([
            placement("over-limit", slots: [["offer": overOffer]]),
            placement("at-limit", slots: [["offer": atOffer]])
        ])

        XCTAssertEqual(response.plugins?.compactMap { $0.plugin?.id }, ["at-limit"])
        XCTAssertEqual(response.rejectedPlacements, [.catalogItemGroup])
    }

    func test_rejects_only_the_placement_whose_catalog_item_group_exceeds_max_attribute_count() throws {
        let count = SelectDecodeLimits.maxCatalogItemGroupAttributeCount
        let attr: [String: Any] = ["attribute_id": "a1", "label": "Size"]
        let overOffer: [String: Any] = [
            "catalog_item_group": ["group_id": "g1", "attributes": Array(repeating: attr, count: count + 1)]
        ]
        let atOffer: [String: Any] = [
            "catalog_item_group": ["group_id": "g1", "attributes": Array(repeating: attr, count: count)]
        ]
        let response = try decodePlacements([
            placement("over-limit", slots: [["offer": overOffer]]),
            placement("at-limit", slots: [["offer": atOffer]])
        ])

        XCTAssertEqual(response.plugins?.compactMap { $0.plugin?.id }, ["at-limit"])
        XCTAssertEqual(response.rejectedPlacements, [.catalogItemGroup])
    }

    func test_rejects_oversized_catalog_item_group_attributes_before_decoding_elements() throws {
        let count = SelectDecodeLimits.maxCatalogItemGroupAttributeCount
        let overOffer: [String: Any] = [
            "catalog_item_group": ["group_id": "g1", "attributes": Array(repeating: "invalid-element", count: count + 1)]
        ]
        let response = try decodePlacements([
            placement("over-limit", slots: [["offer": overOffer]])
        ])

        XCTAssertEqual(response.plugins?.compactMap { $0.plugin?.id }, [])
        XCTAssertEqual(response.rejectedPlacements, [.catalogItemGroup])
    }

    func test_rejects_only_the_placement_whose_catalog_item_group_exceeds_max_option_count() throws {
        let count = SelectDecodeLimits.maxCatalogItemGroupOptionCount
        let option: [String: Any] = ["label": "Small", "catalog_item_ids": ["item-1"]]
        let overOffer: [String: Any] = [
            "catalog_item_group": [
                "group_id": "g1",
                "attributes": [["attribute_id": "a1", "options": Array(repeating: option, count: count + 1)]]
            ]
        ]
        let atOffer: [String: Any] = [
            "catalog_item_group": [
                "group_id": "g1",
                "attributes": [["attribute_id": "a1", "options": Array(repeating: option, count: count)]]
            ]
        ]
        let response = try decodePlacements([
            placement("over-limit", slots: [["offer": overOffer]]),
            placement("at-limit", slots: [["offer": atOffer]])
        ])

        XCTAssertEqual(response.plugins?.compactMap { $0.plugin?.id }, ["at-limit"])
        XCTAssertEqual(response.rejectedPlacements, [.catalogItemGroup])
    }

    func test_rejects_only_the_placement_whose_catalog_item_group_option_exceeds_max_id_count() throws {
        let count = SelectDecodeLimits.maxCatalogItemGroupIdCount
        let overOffer: [String: Any] = [
            "catalog_item_group": [
                "group_id": "g1",
                "attributes": [[
                    "attribute_id": "a1",
                    "options": [["label": "Small", "catalog_item_ids": Array(repeating: "item", count: count + 1)]]
                ]]
            ]
        ]
        let atOffer: [String: Any] = [
            "catalog_item_group": [
                "group_id": "g1",
                "attributes": [[
                    "attribute_id": "a1",
                    "options": [["label": "Small", "catalog_item_ids": Array(repeating: "item", count: count)]]
                ]]
            ]
        ]
        let response = try decodePlacements([
            placement("over-limit", slots: [["offer": overOffer]]),
            placement("at-limit", slots: [["offer": atOffer]])
        ])

        XCTAssertEqual(response.plugins?.compactMap { $0.plugin?.id }, ["at-limit"])
        XCTAssertEqual(response.rejectedPlacements, [.catalogItemGroup])
    }

    func test_charges_catalog_templates_once_per_catalog_item() throws {
        // The variant is 1 collection node plus a 512-node template built once per item; a carousel
        // also adapts its template once before building any card.
        let outer = distribution("OneByOneDistribution")
        for (type, extraBuilds) in [("CatalogStackedCollection", 0), ("CatalogCarouselCollection", 1)] {
            let itemsWithinBudget = (SelectDecodeLimits.maxExpandedLayoutCost - 2)/512 - extraBuilds
            let layout = catalog(type, template: column(childCount: 511))
            var overBudget = try layoutVariantSlot(layout)
            overBudget["offer"] = catalogOffer(itemCount: itemsWithinBudget + 1)
            var withinBudget = try layoutVariantSlot(layout)
            withinBudget["offer"] = catalogOffer(itemCount: itemsWithinBudget)
            let response = try decodePlacements([
                placement("over-budget", slots: [overBudget], outerLayout: outer),
                placement("within-budget", slots: [withinBudget], outerLayout: outer)
            ])

            XCTAssertEqual(response.plugins?.compactMap { $0.plugin?.id }, ["within-budget"], type)
        }
    }

    func test_charges_catalog_templates_without_items_once() throws {
        // 15 divides the budget minus the outer layout's 16 nodes, so within-budget lands exactly on the budget.
        let distributions = 15
        // Each distribution renders the slot: 1 collection node plus a template charged once, though no item builds it.
        let fittingSlotNodeCount = (SelectDecodeLimits.maxExpandedLayoutCost - distributions - 1)/distributions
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

    func test_gallery_keeps_the_largest_item_structural_bound() throws {
        let gallery: [String: Any] = ["type": "CatalogImageGallery", "node": [String: Any]()]
        let outer = distribution("OneByOneDistribution")
        var slot = try layoutVariantSlot(gallery)
        let first = ["images": ["front": [String: Any]()]]
        let second = ["images": ["front": [String: Any](), "side": [String: Any]()]]
        slot["offer"] = ["creative": [String: Any](), "catalog_items": [first, second]]
        let firstOnly = try placement("first-only", slots: [slot], outerLayout: outer)
        slot["offer"] = ["creative": [String: Any](), "catalog_items": [second, first]]
        let twoImages = try placement("two-images", slots: [slot], outerLayout: outer)
        slot["offer"] = ["catalog_items": [second, first]]
        let noCreative = try placement("no-creative", slots: [slot], outerLayout: outer)

        let placements = try [firstOnly, twoImages, noCreative, placement("other")]
        let atLimit = try decodePlacements(placements, expandedLayoutCostLimit: 4)
        XCTAssertEqual(atLimit.plugins?.compactMap { $0.plugin?.id }, ["first-only", "two-images", "no-creative", "other"])
        let belowLimit = try decodePlacements(placements, expandedLayoutCostLimit: 3)
        let rejection = SelectDecodeLimits.Exceeded.expandedLayoutNodes(count: 4, distributions: 1, limit: 3)
        XCTAssertEqual(belowLimit.plugins?.compactMap { $0.plugin?.id }, ["other"])
        XCTAssertEqual(belowLimit.rejectedPlacements, Array(repeating: rejection, count: 3))
    }

    func test_charges_gallery_images_once_per_catalog_item_in_a_stacked_collection() throws {
        let gallery: [String: Any] = ["type": "CatalogImageGallery", "node": [String: Any]()]
        let layout = catalog("CatalogStackedCollection", template: ["type": "Column", "node": ["children": [gallery]]])
        let outer = distribution("OneByOneDistribution")
        var slot = try layoutVariantSlot(layout)
        let images = ["front": [String: Any](), "side": [String: Any]()]
        slot["offer"] = ["creative": [String: Any](), "catalog_items": [["images": images], [:]]]
        let placements = try [placement("stacked", slots: [slot], outerLayout: outer), placement("other")]

        // Outer (1) + collection (1) + 2 * (column + gallery) (4) + per-item images (2 + 0) = 8.
        let atLimit = try decodePlacements(placements, expandedLayoutCostLimit: 8)
        XCTAssertEqual(atLimit.plugins?.compactMap { $0.plugin?.id }, ["stacked", "other"])
        let belowLimit = try decodePlacements(placements, expandedLayoutCostLimit: 7)
        XCTAssertEqual(belowLimit.plugins?.compactMap { $0.plugin?.id }, ["other"])
        XCTAssertEqual(belowLimit.rejectedPlacements, [.expandedLayoutNodes(count: 8, distributions: 1, limit: 7)])
    }

    func test_stacked_gallery_charges_sum_of_item_images_rather_than_max_times_items() throws {
        let gallery: [String: Any] = ["type": "CatalogImageGallery", "node": [String: Any]()]
        let layout = catalog("CatalogStackedCollection", template: ["type": "Column", "node": ["children": [gallery]]])
        let outer = distribution("OneByOneDistribution")
        let manyImages = Dictionary(uniqueKeysWithValues: (0..<10).map { ("img-\($0)", [String: Any]()) })
        let oneImage = ["front": [String: Any]()]
        let items = [["images": manyImages]] + Array(repeating: ["images": oneImage], count: 9)
        var slot = try layoutVariantSlot(layout)
        slot["offer"] = ["creative": [String: Any](), "catalog_items": items]
        let placements = try [placement("skewed", slots: [slot], outerLayout: outer), placement("other")]

        // Outer (1) + collection (1) + 10 * (column + gallery) (20) + per-item images (10 + 9) = 41 (not 122).
        let atLimit = try decodePlacements(placements, expandedLayoutCostLimit: 41)
        XCTAssertEqual(atLimit.plugins?.compactMap { $0.plugin?.id }, ["skewed", "other"])
        XCTAssertTrue(atLimit.rejectedPlacements.isEmpty)
        let belowLimit = try decodePlacements(placements, expandedLayoutCostLimit: 40)
        XCTAssertEqual(belowLimit.plugins?.compactMap { $0.plugin?.id }, ["other"])
        XCTAssertEqual(belowLimit.rejectedPlacements, [.expandedLayoutNodes(count: 41, distributions: 1, limit: 40)])
    }

    func test_charges_the_largest_gallery_in_a_combined_collection() throws {
        let gallery: [String: Any] = ["type": "CatalogImageGallery", "node": [String: Any]()]
        let layout = catalog("CatalogCombinedCollection", template: ["type": "Column", "node": ["children": [gallery]]])
        let outer = distribution("OneByOneDistribution")
        var slot = try layoutVariantSlot(layout)
        let first = ["images": ["front": [String: Any]()]]
        let second = ["images": ["front": [String: Any](), "side": [String: Any]()]]
        slot["offer"] = ["creative": [String: Any](), "catalog_items": [first, second]]
        let placements = try [placement("combined", slots: [slot], outerLayout: outer), placement("other")]

        // Outer (1) + collection (1) + column (1) + gallery (1) + two images after changing the selection = 6.
        let atLimit = try decodePlacements(placements, expandedLayoutCostLimit: 6)
        XCTAssertEqual(atLimit.plugins?.compactMap { $0.plugin?.id }, ["combined", "other"])
        let belowLimit = try decodePlacements(placements, expandedLayoutCostLimit: 5)
        XCTAssertEqual(belowLimit.plugins?.compactMap { $0.plugin?.id }, ["other"])
        XCTAssertEqual(belowLimit.rejectedPlacements, [.expandedLayoutNodes(count: 6, distributions: 1, limit: 5)])
    }

    func test_charges_each_creative_image_carousel_image() throws {
        let outer = distribution("OneByOneDistribution")
        let carousels = 15
        let carousel: [String: Any] = ["type": "DataImageCarousel", "node": ["imageKey": "image", "duration": 1000]]
        let layout: [String: Any] = ["type": "Column", "node": ["children": Array(repeating: carousel, count: carousels)]]
        let imagesWithinBudget = (SelectDecodeLimits.maxExpandedLayoutCost - carousels - 2)/carousels
        var overBudget = try layoutVariantSlot(layout)
        overBudget["offer"] = creativeOffer(imageCount: imagesWithinBudget + 1)
        var withinBudget = try layoutVariantSlot(layout)
        withinBudget["offer"] = creativeOffer(imageCount: imagesWithinBudget)
        let response = try decodePlacements([
            placement("over-budget", slots: [overBudget], outerLayout: outer),
            placement("within-budget", slots: [withinBudget], outerLayout: outer)
        ])

        XCTAssertEqual(response.plugins?.compactMap { $0.plugin?.id }, ["within-budget"])
    }

    func test_charges_each_carousel_image_key_alternative_against_each_creative_image() throws {
        // The carousel compares every creative image key with every `|`-separated alternative.
        let outer = distribution("OneByOneDistribution")
        let keys = 4
        let imageKey = (0..<keys).map { "image-\($0)" }.joined(separator: "|")
        let carousel: [String: Any] = ["type": "DataImageCarousel", "node": ["imageKey": imageKey, "duration": 1000]]
        let layout: [String: Any] = ["type": "Column", "node": ["children": [carousel]]]
        let imagesWithinBudget = (SelectDecodeLimits.maxExpandedLayoutCost - 3)/keys
        var overBudget = try layoutVariantSlot(layout)
        overBudget["offer"] = creativeOffer(imageCount: imagesWithinBudget + 1)
        var withinBudget = try layoutVariantSlot(layout)
        withinBudget["offer"] = creativeOffer(imageCount: imagesWithinBudget)
        let response = try decodePlacements([
            placement("over-budget", slots: [overBudget], outerLayout: outer),
            placement("within-budget", slots: [withinBudget], outerLayout: outer)
        ])

        XCTAssertEqual(response.plugins?.compactMap { $0.plugin?.id }, ["within-budget"])
        XCTAssertEqual(response.rejectedPlacements, [
            .expandedLayoutNodes(count: 2 + (imagesWithinBudget + 1) * keys,
                                 distributions: 0, limit: SelectDecodeLimits.maxExpandedLayoutCost)
        ])
    }

    func test_rejects_only_the_carousel_placements_with_an_image_key_over_max_length() throws {
        let longKey = String(repeating: "k", count: SelectDecodeLimits.maxImageKeyLength + 1)
        let maxKey = String(repeating: "k", count: SelectDecodeLimits.maxImageKeyLength)
        func slot(carouselKey: String?, creativeImageKey: String?) throws -> [String: Any] {
            let layout: [String: Any] = carouselKey.map {
                ["type": "DataImageCarousel", "node": ["imageKey": $0, "duration": 1000]]
            } ?? column(childCount: 1)
            var slot = try layoutVariantSlot(layout)
            var creative: [String: Any] = [:]
            if let creativeImageKey { creative["images"] = [creativeImageKey: [String: Any]()] }
            slot["offer"] = ["creative": creative]
            return slot
        }
        let response = try decodePlacements([
            placement("long-carousel-key", slots: [try slot(carouselKey: "k|" + longKey, creativeImageKey: "k")]),
            placement("long-creative-image-key", slots: [try slot(carouselKey: "k", creativeImageKey: longKey)]),
            placement("long-key-without-map", slots: [try slot(carouselKey: longKey, creativeImageKey: nil)]),
            placement("long-key-without-carousel", slots: [try slot(carouselKey: nil, creativeImageKey: longKey)]),
            placement("long-key-in-outer-layout", outerLayout: [
                "type": "DataImageCarousel", "node": ["imageKey": longKey, "duration": 1000]
            ]),
            placement("within-limit", slots: [try slot(carouselKey: maxKey, creativeImageKey: maxKey)])
        ])

        XCTAssertEqual(response.plugins?.compactMap { $0.plugin?.id }, ["long-key-without-carousel", "within-limit"])
        XCTAssertEqual(response.rejectedPlacements, [.imageKey, .imageKey, .imageKey, .imageKey])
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

    func test_charges_authored_text_in_utf8_units() throws {
        let block = String(repeating: "é", count: 128) // 256 UTF-8 bytes but only 128 characters.
        let cases = [("", 1), ("Details", 1), (block, 1), (block + "!", 2), (block + block, 2), (block + block + "!", 3)]
        for type in ["BasicText", "RichText"] {
            for (value, cost) in cases {
                XCTAssertEqual(try variantCost(text(type, value)), cost, "\(type), \(value.utf8.count) bytes")
            }
        }
    }

    func test_creative_responses_charge_text_for_the_available_polarity() throws {
        let label = text("BasicText", String(repeating: "Details ", count: 33))
        let longerLabel = text("BasicText", String(repeating: "Product details ", count: 33))
        let positive: [String: Any] = [
            "type": "CreativeResponse", "node": ["responseKey": "positive", "children": [label]]
        ]
        let negative: [String: Any] = [
            "type": "CreativeResponse", "node": ["responseKey": "negative", "children": [longerLabel]]
        ]
        let layout: [String: Any] = ["type": "Column", "node": ["children": [label, positive, negative]]]

        // Use the opposite wire key so only the option's polarity can select the button.
        for (wireKey, isPositive) in [("negative", true), ("positive", false)] {
            let creative = ["response_options_map": [wireKey: ["is_positive": isPositive]]]
            let (cost, children) = try decodedAndRenderedColumn(layout, offer: ["creative": creative])
            XCTAssertEqual(cost, isPositive ? 8 : 9)
            guard children.count == 3,
                  case .creativeResponse(let response) = children[isPositive ? 1 : 2]
            else { return XCTFail("Expected a creative response for the available option") }
            XCTAssertEqual(response.children?.count, 1)
            XCTAssertEqual(children[isPositive ? 2 : 1], .empty)
        }
    }

    func test_gallery_charges_its_label_only_when_the_offer_is_renderable() throws {
        let label = String(repeating: "Product details ", count: 17)
        let gallery: [String: Any] = ["type": "CatalogImageGallery", "node": ["a11yLabel": label]]
        let layout: [String: Any] = ["type": "Column", "node": ["children": [text("BasicText", label), gallery]]]
        let items = catalogOffer(itemCount: 1, imageCount: 1)

        // A missing creative drops the offer. The structural image guard still sees its raw items.
        let missingOffers: [([String: Any]?, Int)] = [(nil, 4), (items, 5)]
        for (offer, expectedCost) in missingOffers {
            let (cost, children) = try decodedAndRenderedColumn(layout, offer: offer)
            XCTAssertEqual(cost, expectedCost)
            XCTAssertEqual(children.last, .empty)
        }

        for (offer, imageCount) in [([:], 0), (items, 1)] {
            var offer = offer
            offer["creative"] = [String: Any]()
            let (cost, children) = try decodedAndRenderedColumn(layout, offer: offer)
            XCTAssertEqual(cost, 5 + imageCount) // Three nodes, both labels and any images.
            guard case .catalogImageGallery(let model)? = children.last else {
                return XCTFail("Expected a gallery for the offer")
            }
            XCTAssertEqual(model.a11yLabel, label)
            XCTAssertEqual(model.images.count, imageCount)
        }
    }

    func test_static_outer_layout_without_a_distribution_charges_no_slot_cost() throws {
        let layout: [String: Any] = ["type": "Column", "node": ["children": [text("BasicText", "Details")]]]
        let staticOuter: [String: Any] = ["type": "Column", "node": ["children": [] as [String]]]

        let (staticCost, _) = try decodedAndRenderedColumn(layout, offer: nil, outerLayout: staticOuter)
        let (distributedCost, _) = try decodedAndRenderedColumn(layout, offer: nil)

        XCTAssertEqual(staticCost, 0)
        XCTAssertGreaterThan(distributedCost, 0)
    }

    func test_charges_text_in_accessibility_groups() throws {
        let label = text("BasicText", String(repeating: "Details ", count: 33))
        let row: [String: Any] = ["type": "Row", "node": ["children": [label]]]
        let group: [String: Any] = ["type": "AccessibilityGrouped", "node": ["child": row]]
        XCTAssertEqual(try variantCost(group), 4) // Three nodes plus one text unit.
    }

    func test_charges_text_at_the_catalog_template_weight() throws {
        let value = String(repeating: "Details ", count: 33)
        let children = [text("BasicText", value), text("RichText", value)]
        let column: [String: Any] = ["type": "Column", "node": ["children": children]]
        // One collection, plus three nodes per template build and two text units per rendered item.
        let combined = catalog("CatalogCombinedCollection", template: column)
        let stacked = catalog("CatalogStackedCollection", template: column)
        let carousel = catalog("CatalogCarouselCollection", template: column)
        XCTAssertEqual(try variantCost(combined, itemCount: 2), 6)
        XCTAssertEqual(try variantCost(stacked, itemCount: 2), 11)
        // The carousel adapts one template, even when there are no cards to render.
        XCTAssertEqual(try variantCost(carousel, itemCount: 2), 14)
        XCTAssertEqual(try variantCost(stacked, itemCount: 0), 4)
        XCTAssertEqual(try variantCost(carousel, itemCount: 0), 4)

        // Without a creative, the renderer gets no offer. The raw items still carry structural cost.
        XCTAssertEqual(try variantCost(combined, itemCount: 2, hasCreative: false), 4)
        XCTAssertEqual(try variantCost(stacked, itemCount: 2, hasCreative: false), 7)
        XCTAssertEqual(try variantCost(carousel, itemCount: 2, hasCreative: false), 10)
    }

    func test_combined_collection_charges_template_text_only_with_items() throws {
        let label = text("BasicText", String(repeating: "Details ", count: 33))
        let row: [String: Any] = ["type": "Row", "node": ["children": [label]]]
        let combined = catalog("CatalogCombinedCollection", template: row)
        let layout: [String: Any] = ["type": "Column", "node": ["children": [label, combined]]]

        // Five structural nodes in both cases. The sibling label always adds one text unit.
        XCTAssertEqual(try variantCost(layout, itemCount: 0), 6)
        XCTAssertEqual(try variantCost(layout, itemCount: 2), 7) // One active item adds one text unit.
    }

    func test_stacked_collection_charges_text_only_for_items_the_adapter_and_renderer_build() throws {
        let value = String(repeating: "Details ", count: 33)
        let label = text("BasicText", value)
        let row: [String: Any] = ["type": "Row", "node": ["children": [label]]]
        let stacked = catalog("CatalogStackedCollection", template: row)
        let layout: [String: Any] = ["type": "Column", "node": ["children": [stacked]]]

        for itemCount in [0, 2] {
            var offer = catalogOffer(itemCount: itemCount)
            offer["creative"] = [String: Any]()
            let (cost, children) = try decodedAndRenderedColumn(layout, offer: offer)
            guard case .catalogStackedCollection(let collection)? = children.first else {
                return XCTFail("Expected a stacked collection")
            }
            XCTAssertEqual(collection.children?.count, itemCount)
            for card in collection.children ?? [] {
                guard case .row(let row) = card, case .basicText(let label)? = row.children?.first else {
                    return XCTFail("Expected a text node inside each catalog card")
                }
                XCTAssertEqual(label.inlineResolvedValue, value)
            }
            XCTAssertEqual(cost, itemCount == 0 ? 4 : 8)
        }
    }

    func test_charges_inline_text_and_action_labels_in_layouts_and_catalog_cards() throws {
        let value = String(repeating: "Details ", count: 33)
        let label = text("BasicText", value)
        let link = textLink(children: [label], a11yLabel: value)
        let toggle: [String: Any] = [
            "type": "ToggleButtonStateTrigger",
            "node": ["customStateKey": "details", "a11yLabel": value, "children": [label]]
        ]
        let inline: [String: Any] = ["type": "InlineContainer", "node": ["a11yLabel": value, "children": [label, link, toggle]]]
        XCTAssertEqual(try variantCost(inline), 12) // Six nodes plus six text units.

        let column: [String: Any] = ["type": "Column", "node": ["children": [inline]]]
        let carousel = catalog("CatalogCarouselCollection", template: column)
        XCTAssertEqual(try variantCost(carousel, itemCount: 1), 21) // One carousel, twice seven nodes, six text units.
    }

    func test_charges_text_and_inline_labels_in_catalog_actions() throws {
        let value = String(repeating: "Details ", count: 33)
        let basic = text("BasicText", value)
        let rich = text("RichText", value)
        let inline: [String: Any] = ["type": "InlineContainer", "node": ["a11yLabel": value, "children": [basic]]]
        let link = textLink(children: [basic, rich, inline])
        let column: [String: Any] = ["type": "Column", "node": ["children": [link]]]
        let carousel = catalog("CatalogCarouselCollection", template: column)
        XCTAssertEqual(try variantCost(carousel, itemCount: 1), 17) // One carousel, twice six nodes, four text units.
    }

    func test_charges_catalog_response_accessibility_label_in_layouts_and_cards() throws {
        let label = String(repeating: "Product details ", count: 17)
        let button: [String: Any] = ["type": "CatalogResponseButton", "node": ["a11yLabel": label, "children": []]]
        XCTAssertEqual(try variantCost(button), 2)

        let column: [String: Any] = ["type": "Column", "node": ["children": [button]]]
        let carousel = catalog("CatalogCarouselCollection", template: column)
        XCTAssertEqual(try variantCost(carousel, itemCount: 1), 6) // One carousel, twice two nodes, one text unit.
    }

    func test_charges_payment_button_children_but_not_its_unused_label() throws {
        let value = String(repeating: "Product details ", count: 17)
        let button: [String: Any] = [
            "type": "CatalogDevicePayButton",
            "node": ["a11yLabel": value, "provider": "ApplePay", "children": [text("BasicText", value)]]
        ]
        let template: [String: Any] = ["type": "Column", "node": ["children": [button]]]
        let combined = catalog("CatalogCombinedCollection", template: template)
        XCTAssertEqual(try variantCost(combined, itemCount: 1), 5) // Four nodes plus one child text unit.
    }

    func test_charges_each_authored_dropdown_label() throws {
        let label = String(repeating: "Product details ", count: 17)
        let shortLabels = ["a11yLabel": "Size", "placeholderValue": "Choose a size", "unavailableValue": "Unavailable"]
        XCTAssertEqual(try variantCost(["type": "CatalogDropdown", "node": shortLabels]), 1)
        for field in shortLabels.keys {
            var labels = shortLabels
            labels[field] = label
            XCTAssertEqual(try variantCost(["type": "CatalogDropdown", "node": labels]), 2, field)
        }
    }

    func test_dropdown_labels_share_one_text_allowance() throws {
        let label = String(repeating: "é", count: 64)
        var node = ["a11yLabel": label, "placeholderValue": label]
        XCTAssertEqual(try variantCost(["type": "CatalogDropdown", "node": node]), 1)

        node["unavailableValue"] = "–"
        XCTAssertEqual(try variantCost(["type": "CatalogDropdown", "node": node]), 2)
    }

    func test_charges_scoped_dropdown_choice_in_list_and_header() throws {
        let optionLabel = String(repeating: "é", count: 64)
        let group = ["attributes": [["options": [["label": optionLabel], ["label": "M"]]]]]
        var offer = catalogOffer(itemCount: 1)
        offer["creative"] = [String: Any]()
        offer["catalog_item_group"] = group

        let dropdown: [String: Any] = ["type": "CatalogDropdown", "node": [String: Any]()]
        let template: [String: Any] = ["type": "Column", "node": ["children": [dropdown]]]
        var slot = try layoutVariantSlot(catalog("CatalogCombinedCollection", template: template))
        slot["offer"] = offer
        let fixture = try placement("example", slots: [slot], outerLayout: distribution("OneByOneDistribution"))

        // The two rows and inventory item are charged to the separate dropdown work budget.
        let accepted = try decodePlacements([fixture], expandedLayoutCostLimit: 5, dropdownOptionWorkLimit: 3)
        XCTAssertEqual(accepted.plugins?.first?.plugin?.config?.expandedLayoutCost, 5)
        XCTAssertEqual(accepted.plugins?.first?.plugin?.config?.dropdownOptionWork, 3)
        let rejected = try decodePlacements([fixture], expandedLayoutCostLimit: 4)
        XCTAssertTrue(rejected.plugins?.isEmpty == true)
    }

    func test_charges_dropdown_option_rows_to_separate_work_budget() throws {
        let dropdown: [String: Any] = ["type": "CatalogDropdown", "node": [String: Any]()]
        let template: [String: Any] = ["type": "Column", "node": ["children": [dropdown]]]
        let layout = catalog("CatalogCombinedCollection", template: template)

        var slot = try layoutVariantSlot(layout)
        var offer = catalogOffer(itemCount: 1, dropdownOptionCount: 3)
        offer["creative"] = [String: Any]()
        slot["offer"] = offer
        let fixture = try placement("example", slots: [slot], outerLayout: distribution("OneByOneDistribution"))

        let accepted = try decodePlacements([fixture], expandedLayoutCostLimit: 4, dropdownOptionWorkLimit: 4)
        XCTAssertEqual(accepted.plugins?.first?.plugin?.config?.expandedLayoutCost, 4)
        XCTAssertEqual(accepted.plugins?.first?.plugin?.config?.dropdownOptionWork, 4)
        let rejected = try decodePlacements([fixture], dropdownOptionWorkLimit: 3)
        XCTAssertEqual(rejected.rejectedPlacements, [.dropdownOptionWork(count: 4, distributions: 1, limit: 3)])

        let options: [[String: Any]] = [
            ["label": "S", "catalog_item_ids": ["size-s"]], ["label": "M"], ["label": "L"]
        ]
        offer["catalog_item_group"] = ["attributes": [["options": options]]]
        slot["offer"] = offer
        let withReference = try placement("example", slots: [slot], outerLayout: distribution("OneByOneDistribution"))
        let atLimit = try decodePlacements([withReference], dropdownOptionWorkLimit: 5)
        XCTAssertEqual(atLimit.plugins?.first?.plugin?.config?.dropdownOptionWork, 5)
    }

    func test_dropdown_budget_charges_group_membership_and_other_attribute_selections() throws {
        let dropdown: [String: Any] = ["type": "CatalogDropdown", "node": [String: Any]()]
        let template: [String: Any] = ["type": "Column", "node": ["children": [dropdown]]]
        let sizes: [[String: Any]] = [["label": "S"], ["label": "M"]]
        let colors: [[String: Any]] = [
            ["label": "Blue", "catalog_item_ids": ["example-a", "example-b"]],
            ["label": "Red", "catalog_item_ids": ["example-a"]]
        ]
        var offer = catalogOffer(itemCount: 1)
        offer["creative"] = [String: Any]()
        offer["catalog_item_group"] = [
            "catalog_item_ids": ["example-a", "example-b"], "attributes": [["options": sizes], ["options": colors]]
        ] as [String: Any]
        var slot = try layoutVariantSlot(catalog("CatalogCombinedCollection", template: template))
        slot["offer"] = offer
        let fixture = try placement("example", slots: [slot], outerLayout: distribution("OneByOneDistribution"))

        // Two rows, one inventory item, two group IDs and two selected color references go to dropdown work.
        let fitting = try decodePlacements([fixture], expandedLayoutCostLimit: 4, dropdownOptionWorkLimit: 7)
        XCTAssertEqual(fitting.plugins?.first?.plugin?.config?.expandedLayoutCost, 4)
        XCTAssertEqual(fitting.plugins?.first?.plugin?.config?.dropdownOptionWork, 7)
        let rejected = try decodePlacements([fixture], dropdownOptionWorkLimit: 6)
        XCTAssertEqual(rejected.rejectedPlacements, [.dropdownOptionWork(count: 7, distributions: 1, limit: 6)])
    }

    func test_multi_offer_large_catalog_dropdowns_do_not_exhaust_expanded_layout_budget() throws {
        let itemIds = (0..<128).map { "item-\($0)" }
        let optionIds = Array(itemIds.prefix(16))
        let options: [[String: Any]] = (0..<8).map { index in
            ["label": "Option \(index)", "catalog_item_ids": optionIds]
        }
        var offer = catalogOffer(itemCount: 128)
        offer["creative"] = [String: Any]()
        offer["catalog_item_group"] = [
            "catalog_item_ids": itemIds,
            "attributes": [["options": options], ["options": options]]
        ] as [String: Any]

        let dropdown: [String: Any] = ["type": "CatalogDropdown", "node": [String: Any]()]
        let template: [String: Any] = ["type": "Column", "node": ["children": [dropdown, dropdown]]]
        var slot = try layoutVariantSlot(catalog("CatalogCombinedCollection", template: template))
        slot["offer"] = offer
        let slots = Array(repeating: slot, count: 6)
        let fixture = try placement("large-catalog", slots: slots, outerLayout: distribution("OneByOneDistribution"))

        let response = try decodePlacements([fixture])
        let config = try XCTUnwrap(response.plugins?.first?.plugin?.config)
        XCTAssertTrue(response.rejectedPlacements.isEmpty)
        XCTAssertLessThan(config.expandedLayoutCost, 100)
        XCTAssertGreaterThan(config.dropdownOptionWork, SelectDecodeLimits.maxExpandedLayoutCost)
        XCTAssertLessThanOrEqual(config.dropdownOptionWork, SelectDecodeLimits.maxDropdownOptionWork)
    }

    @available(iOS 15, *)
    func test_dropdown_budget_does_not_mix_costs_from_different_attributes() throws {
        let dropdown: [String: Any] = ["type": "CatalogDropdown", "node": [String: Any]()]
        let layout: [String: Any] = ["type": "Column", "node": ["children": [dropdown]]]
        let attributes = [
            ["options": [["label": "S"], ["label": "M"], ["label": "L"]]],
            ["options": [["label": String(repeating: "é", count: 64)], ["label": "Blue"]]]
        ]
        var offer = catalogOffer(itemCount: 1)
        offer["creative"] = [String: Any]()
        offer["catalog_item_group"] = ["attributes": attributes]
        let (cost, _) = try decodedAndRenderedColumn(layout, offer: offer)
        XCTAssertEqual(cost, 3) // Two nodes and one text unit from the longest attribute.
    }

    @available(iOS 15, *)
    func test_skips_copy_cost_for_dropdowns_hidden_by_their_scoped_offer() throws {
        let copy = String(repeating: "Choose an option. ", count: 16)
        let dropdown: [String: Any] = ["type": "CatalogDropdown", "node": ["a11yLabel": copy]]
        let layout: [String: Any] = ["type": "Column", "node": ["children": [dropdown]]]
        let optionCounts: [Int?] = [nil, 1, 2]
        for optionCount in optionCounts {
            var offer = catalogOffer(itemCount: 1, dropdownOptionCount: optionCount)
            offer["creative"] = [String: Any]()
            let (cost, children) = try decodedAndRenderedColumn(layout, offer: offer)
            let child = try XCTUnwrap(children.first)
            let view = try TestPlaceHolder(layout: child, layoutState: LayoutState())
                .inspectComponent(CatalogDropdownComponent.self)
            if optionCount == 2 {
                XCTAssertNotNil(try? view.find(ViewType.VStack.self))
                XCTAssertEqual(cost, 3) // Two nodes and one text unit.
            } else {
                XCTAssertNotNil(try? view.find(ViewType.EmptyView.self))
                XCTAssertEqual(cost, 2) // Both nodes still count.
            }
        }
    }

    @available(iOS 15, *)
    func test_combined_dropdown_copy_cost_follows_renderer_attribute_order() throws {
        let copy = String(repeating: "Choose an option. ", count: 16)
        var offer = catalogOffer(itemCount: 1)
        offer["creative"] = [String: Any]()
        offer["catalog_item_group"] = catalogGroup(optionCounts: [1, 2])

        for longCopyIndex in 0...1 {
            let dropdowns: [[String: Any]] = (0...1).map {
                ["type": "CatalogDropdown", "node": ["a11yLabel": $0 == longCopyIndex ? copy : "Choose"]]
            }
            let template: [String: Any] = ["type": "Column", "node": ["children": dropdowns]]
            let combined = catalog("CatalogCombinedCollection", template: template)
            let layout: [String: Any] = ["type": "Column", "node": ["children": [combined]]]
            let (cost, children) = try decodedAndRenderedColumn(layout, offer: offer)
            guard case .catalogCombinedCollection(let collection)? = children.first,
                  case .column(let card)? = collection.children?.first,
                  let dropdownModels = card.children, dropdownModels.count == 2,
                  case .catalogDropdown(let first) = dropdownModels[0],
                  case .catalogDropdown(let second) = dropdownModels[1] else {
                return XCTFail("Expected two dropdowns in a combined collection")
            }
            XCTAssertEqual(first.options.count, 1)
            XCTAssertEqual(second.options.count, 2)
            XCTAssertEqual(cost, longCopyIndex == 0 ? 5 : 6)
        }
    }

    @available(iOS 15, *)
    func test_charges_dropdown_copy_when_stacked_template_can_fall_back_to_another_offer() throws {
        let copy = String(repeating: "Choose an option. ", count: 16)
        let dropdown: [String: Any] = ["type": "CatalogDropdown", "node": ["a11yLabel": copy]]
        let template: [String: Any] = ["type": "Column", "node": ["children": [dropdown]]]
        var firstOffer = catalogOffer(itemCount: 1)
        firstOffer["creative"] = [String: Any]()
        var first = try layoutVariantSlot(catalog("CatalogStackedCollection", template: template))
        first["offer"] = firstOffer

        var secondOffer = catalogOffer(itemCount: 1, dropdownOptionCount: 2)
        secondOffer["creative"] = [String: Any]()
        var second = try layoutVariantSlot(catalog("CatalogCombinedCollection", template: column(childCount: 1)))
        second["offer"] = secondOffer
        let outer = distribution("OneByOneDistribution")
        let fixture = try placement("example", slots: [second, first], outerLayout: outer)
        let response = try decodePlacements([fixture], expandedLayoutCostLimit: 8, dropdownOptionWorkLimit: 3)
        let config = try XCTUnwrap(response.plugins?.first?.plugin?.config)
        // One distribution, six slot nodes, and one text unit; option work is tracked separately.
        XCTAssertEqual(config.expandedLayoutCost, 8)
        XCTAssertEqual(config.dropdownOptionWork, 3)
        let rejected = try decodePlacements([fixture], expandedLayoutCostLimit: 7)
        XCTAssertTrue(rejected.plugins?.isEmpty == true)

        let plugin = try XCTUnwrap(response.getPageModel(useDiagnosticEvents: false)?.layoutPlugins?.first)
        let transformer = LayoutTransformer(layoutPlugin: plugin)
        guard case .oneByOne(let distribution)? = try transformer.transform(),
              case .catalogStackedCollection(let collection)? = distribution.children?.last,
              case .column(let card)? = collection.children?.first,
              case .catalogDropdown(let dropdown)? = card.children?.first else {
            return XCTFail("Expected a dropdown inside the stacked collection slot")
        }
        // Scoped slot isolation keeps inner stacked dropdowns from reading another slot's combined scope.
        XCTAssertEqual(dropdown.options.count, 0)
    }

    @available(iOS 15, *)
    func test_repeated_stacked_dropdown_charges_only_reachable_fallback_attributes() throws {
        let copy = String(repeating: "Choose an option. ", count: 16)
        let dropdown: [String: Any] = ["type": "CatalogDropdown", "node": ["a11yLabel": copy]]
        let template: [String: Any] = ["type": "Column", "node": ["children": [dropdown]]]
        var firstOffer = catalogOffer(itemCount: 4)
        firstOffer["creative"] = [String: Any]()
        var first = try layoutVariantSlot(catalog("CatalogStackedCollection", template: template))
        first["offer"] = firstOffer

        struct DropdownCase {
            let optionCounts: [Int]
            let expectedCost: Int
            let expectedWork: Int
        }

        let outer = distribution("OneByOneDistribution")
        let cases = [
            // Outer (1) + stacked structural (9) + combined structural (3) + reachable attribute text units.
            DropdownCase(optionCounts: [2], expectedCost: 14, expectedWork: 3),
            DropdownCase(optionCounts: [2, 1, 2], expectedCost: 15, expectedWork: 6),
            DropdownCase(optionCounts: [4, 2], expectedCost: 15, expectedWork: 8)
        ]
        for item in cases {
            var secondOffer = catalogOffer(itemCount: 1)
            secondOffer["creative"] = [String: Any]()
            secondOffer["catalog_item_group"] = catalogGroup(optionCounts: item.optionCounts)
            var second = try layoutVariantSlot(catalog("CatalogCombinedCollection", template: column(childCount: 1)))
            second["offer"] = secondOffer
            let fixture = try placement("example", slots: [second, first], outerLayout: outer)

            let response = try decodePlacements(
                [fixture], expandedLayoutCostLimit: item.expectedCost, dropdownOptionWorkLimit: item.expectedWork
            )
            let config = try XCTUnwrap(response.plugins?.first?.plugin?.config)
            XCTAssertEqual(config.expandedLayoutCost, item.expectedCost)
            XCTAssertEqual(config.dropdownOptionWork, item.expectedWork)
            let rejected = try decodePlacements([fixture], expandedLayoutCostLimit: item.expectedCost - 1)
            XCTAssertTrue(rejected.plugins?.isEmpty == true)
            let workRejected = try decodePlacements([fixture], dropdownOptionWorkLimit: item.expectedWork - 1)
            XCTAssertTrue(workRejected.plugins?.isEmpty == true)

            let plugin = try XCTUnwrap(response.getPageModel(useDiagnosticEvents: false)?.layoutPlugins?.first)
            let transformer = LayoutTransformer(layoutPlugin: plugin)
            guard case .oneByOne(let distribution)? = try transformer.transform(),
                  case .catalogStackedCollection(let collection)? = distribution.children?.last,
                  let cards = collection.children else {
                return XCTFail("Expected four stacked cards with dropdowns")
            }
            let renderedCounts = cards.compactMap { card -> Int? in
                guard case .column(let column) = card,
                      case .catalogDropdown(let dropdown)? = column.children?.first else { return nil }
                return dropdown.options.count
            }
            XCTAssertEqual(renderedCounts, [0, 0, 0, 0])
        }
    }

    func test_outer_and_offerless_slot_dropdowns_charge_visible_fallback_choices() throws {
        let dropdown: [String: Any] = ["type": "CatalogDropdown", "node": [String: Any]()]
        let distributionNode = distribution("OneByOneDistribution")
        let outerDropdown: [String: Any] = ["type": "Column", "node": ["children": [dropdown, distributionNode]]]
        let offerlessSlot = try layoutVariantSlot(dropdown)
        var writer = try layoutVariantSlot(catalog("CatalogCombinedCollection", template: column(childCount: 1)))
        var offer = catalogOffer(itemCount: 0, dropdownOptionCount: 2)
        offer["creative"] = [String: Any]()
        writer["offer"] = offer

        let cases = [
            (try placement("outer", slots: [writer], outerLayout: outerDropdown), 6, 2),
            (try placement("slot", slots: [offerlessSlot, writer], outerLayout: distributionNode), 5, 2)
        ]
        for (fixture, expectedCost, expectedWork) in cases {
            let fitting = try decodePlacements(
                [fixture], expandedLayoutCostLimit: expectedCost, dropdownOptionWorkLimit: expectedWork
            )
            XCTAssertEqual(fitting.plugins?.first?.plugin?.config?.expandedLayoutCost, expectedCost)
            XCTAssertEqual(fitting.plugins?.first?.plugin?.config?.dropdownOptionWork, expectedWork)
            let rejected = try decodePlacements([fixture], dropdownOptionWorkLimit: expectedWork - 1)
            XCTAssertTrue(rejected.plugins?.isEmpty == true)
        }
    }

    func test_outer_dropdown_does_not_charge_choices_from_a_slot_that_cannot_supply_them() throws {
        let dropdown: [String: Any] = ["type": "CatalogDropdown", "node": [String: Any]()]
        let outer: [String: Any] = [
            "type": "Column", "node": ["children": [dropdown, distribution("OneByOneDistribution")]]
        ]
        var offer = catalogOffer(itemCount: 1, dropdownOptionCount: 2)
        offer["creative"] = [String: Any]()
        var slot = try layoutVariantSlot(column(childCount: 1))
        slot["offer"] = offer
        let fixture = try placement("hidden", slots: [slot], outerLayout: outer)

        let response = try decodePlacements([fixture], expandedLayoutCostLimit: 5)
        XCTAssertEqual(response.plugins?.first?.plugin?.config?.expandedLayoutCost, 5)
    }

    func test_fallback_labels_share_the_dropdown_text_allowance() throws {
        let label = String(repeating: "Size guide. ", count: 10)
        var firstOffer = catalogOffer(itemCount: 1)
        firstOffer["creative"] = [String: Any]()
        var secondOffer = catalogOffer(itemCount: 1)
        secondOffer["creative"] = [String: Any]()
        let attribute: [String: Any] = [
            "label": label, "options": [["label": String(repeating: "é", count: 24)], ["label": "M"]]
        ]
        secondOffer["catalog_item_group"] = ["attributes": [attribute]]
        var second = try layoutVariantSlot(catalog("CatalogCombinedCollection", template: column(childCount: 1)))
        second["offer"] = secondOffer

        for placeholder in [nil, "Size"] as [String?] {
            var node = ["a11yLabel": label]
            node["placeholderValue"] = placeholder
            let dropdown: [String: Any] = ["type": "CatalogDropdown", "node": node]
            let template: [String: Any] = ["type": "Column", "node": ["children": [dropdown]]]
            var first = try layoutVariantSlot(catalog("CatalogStackedCollection", template: template))
            first["offer"] = firstOffer
            let fixture = try placement(
                "example", slots: [first, second], outerLayout: distribution("OneByOneDistribution")
            )
            let response = try decodePlacements([fixture])
            let config = try XCTUnwrap(response.plugins?.first?.plugin?.config)
            // The attribute label is used only if the dropdown has no authored placeholder.
            XCTAssertEqual(config.expandedLayoutCost, placeholder == nil ? 8 : 7)
            XCTAssertEqual(config.dropdownOptionWork, 3)
        }
    }

    func test_hidden_stacked_dropdown_keeps_its_structural_charge() throws {
        let copy = String(repeating: "Choose an option. ", count: 16)
        let dropdown: [String: Any] = ["type": "CatalogDropdown", "node": ["a11yLabel": copy]]
        let template: [String: Any] = ["type": "Column", "node": ["children": [dropdown]]]
        var offer = catalogOffer(itemCount: 1, dropdownOptionCount: 1)
        offer["creative"] = [String: Any]()
        var slot = try layoutVariantSlot(catalog("CatalogStackedCollection", template: template))
        slot["offer"] = offer
        let fixture = try placement("example", slots: [slot], outerLayout: distribution("OneByOneDistribution"))

        let response = try decodePlacements([fixture], expandedLayoutCostLimit: 4)
        let config = try XCTUnwrap(response.plugins?.first?.plugin?.config)
        XCTAssertEqual(config.expandedLayoutCost, 4) // Distribution, collection, template root, dropdown.

        let rejected = try decodePlacements([fixture], expandedLayoutCostLimit: 3)
        XCTAssertTrue(rejected.plugins?.isEmpty == true)
    }

    @available(iOS 15, *)
    func test_placement_budget_shares_growth_between_mapped_and_deferred_copy() throws {
        let copy = "Choose the standard delivery option for this order."
        let creativeToken = "%^DATA.creativeCopy.title^%"
        let deferredToken = "%^DATA.catalogRuntime.title^%"
        let creative = text("BasicText", creativeToken)
        let deferred = text("BasicText", deferredToken + " today")
        let children = [creative, deferred, text("BasicText", "Details")]
        let layout: [String: Any] = ["type": "Column", "node": ["children": children]]
        var slot = try layoutVariantSlot(layout)
        slot["offer"] = ["creative": ["copy": ["title": copy]]]
        let response = try decodePlacements([
            placement("example", slots: [slot], outerLayout: distribution("OneByOneDistribution"))
        ])
        let plugin = try XCTUnwrap(response.getPageModel(useDiagnosticEvents: false)?.layoutPlugins?.first)
        let textBudget = BNFPlacementTextBudget(limit: copy.utf16.count - creativeToken.utf16.count + 8)
        let state = LayoutState()
        state.items[LayoutState.catalogRuntimeDataKey] = ["title": copy]
        let transformer = LayoutTransformer(layoutPlugin: plugin, layoutState: state, textBudget: textBudget)
        guard case .oneByOne(let distribution)? = try transformer.transform(),
              case .column(let column)? = distribution.children?.first,
              let models = column.children, models.count == children.count,
              case .basicText(let mapped) = models[0],
              case .basicText(let reactive) = models[1] else {
            return XCTFail("Expected mapped and deferred text")
        }
        let boundedDeferred = String(copy.prefix(deferredToken.utf16.count + 8)) + " today"
        XCTAssertEqual(mapped.boundValue, copy)
        XCTAssertEqual(reactive.boundValue, boundedDeferred)
        state.items[LayoutState.catalogRuntimeDataKey] = ["title": "Express delivery"]
        XCTAssertEqual(reactive.boundValue, "Express delivery today")
        state.items[LayoutState.catalogRuntimeDataKey] = ["title": copy]
        XCTAssertEqual(reactive.boundValue, boundedDeferred)
    }

    func test_charges_only_the_first_required_message_for_a_keyed_dropdown() throws {
        let message = String(repeating: "Choose an option. ", count: 16)
        func dropdown(key: String, messages: [String]) -> [String: Any] {
            let validators = messages.map { ["type": "Required", "value": ["message": $0]] as [String: Any] }
            let field: [String: Any] = ["validationFieldKey": key, "validators": validators]
            return ["type": "CatalogDropdown", "node": ["validatorFieldConfig": field]]
        }

        XCTAssertEqual(try variantCost(dropdown(key: "size", messages: [message, message])), 2)
        XCTAssertEqual(try variantCost(dropdown(key: "size", messages: ["Choose a size.", message])), 1)
        XCTAssertEqual(try variantCost(dropdown(key: "size", messages: [])), 1)
        XCTAssertEqual(try variantCost(dropdown(key: "", messages: [message])), 1)

        let template: [String: Any] = ["type": "Column", "node": [
            "children": [dropdown(key: "size", messages: [message])]
        ]]
        let combined = catalog("CatalogCombinedCollection", template: template)
        XCTAssertEqual(try variantCost(combined, itemCount: 2, dropdownOptionCount: 2), 4)
        XCTAssertEqual(try variantCost(combined, itemCount: 2), 3) // Scoped offer has no choices.
        XCTAssertEqual(try variantCost(combined, itemCount: 0, dropdownOptionCount: 2), 3)
    }

    func test_charges_only_accessible_static_image_alt_text_in_each_layout_walker() throws {
        let visibility: [Bool?] = [nil, false, true]
        for hidden in visibility {
            var node: [String: Any] = [
                "url": ["light": "https://example.com/badge.png"], "alt": String(repeating: "Product details ", count: 17)
            ]
            if let hidden { node["accessibilityHidden"] = hidden }
            let image: [String: Any] = ["type": "StaticImage", "node": node]
            let row: [String: Any] = ["type": "Row", "node": ["children": [image]]]
            let group: [String: Any] = ["type": "AccessibilityGrouped", "node": ["child": row]]
            let actionRow: [String: Any] = ["type": "Row", "node": ["children": [textLink(children: [image])]]]
            let textCost = hidden == true ? 0 : 1
            XCTAssertEqual(try variantCost(image), 1 + textCost)
            XCTAssertEqual(try variantCost(group), 3 + textCost)
            XCTAssertEqual(try variantCost(catalog("CatalogCarouselCollection", template: row), itemCount: 1), 5 + textCost)
            XCTAssertEqual(try variantCost(catalog("CatalogCarouselCollection", template: actionRow), itemCount: 1), 7 + textCost)
        }
    }

    func test_charges_slot_text_cost_for_each_distribution() throws {
        let value = String(repeating: "Details ", count: 33)
        let slotCost = try variantCost(text("BasicText", value))
        let children = [text("RichText", value), distribution("OneByOneDistribution"), distribution("CarouselDistribution")]
        let outer: [String: Any] = ["type": "Column", "node": ["children": children]]
        let layout = try decoder.decode(LayoutSchemaModel.self, from: JSONSerialization.data(withJSONObject: outer))
        XCTAssertEqual(try SelectSchemaParsing.expandedLayoutCost(of: layout, slotLayoutCost: slotCost), 9)
    }

    func test_outer_layout_decoder_charges_text_at_the_default_budget_boundary() throws {
        let value = String(repeating: "Details ", count: 33)
        let children = [text("BasicText", value), distribution("OneByOneDistribution")]
        let outer: [String: Any] = ["type": "Column", "node": ["children": children]]
        let schema = try JSONSerialization.data(withJSONObject: ["layout": outer])
        let outerLayoutSchema = try XCTUnwrap(String(bytes: schema, encoding: .utf8))
        let budget = SelectDecodeLimits.maxExpandedLayoutCost

        func decodeOuterLayout(slotLayoutCost: Int) throws -> OuterLayoutDecodeFixture {
            let data = try JSONSerialization.data(withJSONObject: [
                "outer_layout_schema": outerLayoutSchema, "slotLayoutCost": slotLayoutCost
            ])
            return try JSONDecoder().decode(OuterLayoutDecodeFixture.self, from: data)
        }

        // Three outer nodes, one text unit, and a precomputed slot subtotal; no large layout is needed.
        XCTAssertNotNil(try decodeOuterLayout(slotLayoutCost: budget - 4).layout)
        XCTAssertThrowsError(try decodeOuterLayout(slotLayoutCost: budget - 3)) {
            XCTAssertEqual($0 as? SelectDecodeLimits.Exceeded,
                           .expandedLayoutNodes(count: budget + 1, distributions: 1, limit: budget))
        }
    }

    func test_decode_accepts_text_at_the_limit_and_skips_only_the_placement_over_it() throws {
        let copy = String(repeating: "Product details ", count: 17)
        let fittingSlot = try layoutVariantSlot(text("BasicText", copy))
        let overLimitSlot = try layoutVariantSlot(text("BasicText", copy + copy))
        let outer: [String: Any] = [
            "type": "Column",
            "node": ["children": [distribution("OneByOneDistribution"), distribution("CarouselDistribution")]]
        ]
        // Three outer nodes plus two copies of the slot: two units per fitting slot, three per larger slot.
        let response = try decodePlacements([
            placement("over-limit", slots: [overLimitSlot], outerLayout: outer),
            placement("at-limit", slots: [fittingSlot], outerLayout: outer)
        ], expandedLayoutCostLimit: 7)

        XCTAssertEqual(response.rejectedPlacements, [.expandedLayoutNodes(count: 9, distributions: 2, limit: 7)])
        XCTAssertEqual(response.rejectedPlacements.first?.description,
                       "9 expanded layout units over 2 distribution nodes, above 7")
        XCTAssertEqual(response.getPageModel(useDiagnosticEvents: false)?.layoutPlugins?.map(\.pluginId), ["at-limit"])
    }

    func test_decode_ignores_unused_slot_expansion_when_outer_layout_has_no_distribution() throws {
        let copy = String(repeating: "Product details ", count: 17)
        let slot = try layoutVariantSlot(text("BasicText", copy))
        let slotWithTwoNodes = try layoutVariantSlot(column(childCount: 1))
        let response = try decodePlacements([
            placement("no-distribution", slots: [slot]),
            placement("no-outer-layout", slots: [slot], outerLayout: nil),
            placement("unused-slot-expanded", slots: [slotWithTwoNodes]),
            placement("outer-text-limit", outerLayout: text("BasicText", copy)),
            placement("used-slot-text-limit", slots: [slot], outerLayout: distribution("GroupedDistribution"))
        ], expandedLayoutCostLimit: 1)

        XCTAssertEqual(
            response.plugins?.compactMap { $0.plugin?.id },
            ["no-distribution", "no-outer-layout", "unused-slot-expanded"]
        )
        XCTAssertNotNil(response.plugins?.first?.plugin?.config?.slots.first?.layoutVariant?.layoutVariantSchema)
        XCTAssertEqual(response.rejectedPlacements, [
            .expandedLayoutNodes(count: 2, distributions: 0, limit: 1),
            .expandedLayoutNodes(count: 3, distributions: 1, limit: 1)
        ])
    }

    func test_schema_byte_budget_is_shared_by_unused_slots_and_outer_layout() throws {
        let slotSchema = #"{"type":"BasicText","node":{"value":"Café"}}"#
        let slot: [String: Any] = ["layout_variant": ["layout_variant_schema": slotSchema]]
        let baseline = try placement("baseline", slots: [slot])
        let config = try XCTUnwrap((baseline["plugin"] as? [String: Any])?["config"] as? [String: Any])
        let outerSchema = try XCTUnwrap(config["outer_layout_schema"] as? String)
        let byteLimit = slotSchema.utf8.count + outerSchema.utf8.count

        let response = try decodePlacements([
            placement("over-limit", slots: [slot, slot]),
            baseline
        ], layoutSchemaByteLimit: byteLimit)

        XCTAssertEqual(response.plugins?.compactMap { $0.plugin?.id }, ["baseline"])
        XCTAssertEqual(response.rejectedPlacements, [.layoutSchemaBytes(limit: byteLimit)])

        let shortLimit = byteLimit - 1
        let shortResponse = try decodePlacements([baseline], layoutSchemaByteLimit: shortLimit)
        XCTAssertEqual(shortResponse.rejectedPlacements, [.layoutSchemaBytes(limit: shortLimit)])
        XCTAssertEqual(shortResponse.rejectedPlacements.first?.description,
                       "layout schema JSON over \(shortLimit) bytes in a placement")
    }

    func test_schema_byte_budget_allows_multi_slot_aggregate_over_single_schema_cap() throws {
        let paddedText = String(repeating: " ", count: 600)
        let slotSchema = #"{"type":"BasicText","node":{"value":"Details"}}"# + paddedText
        let slot: [String: Any] = ["layout_variant": ["layout_variant_schema": slotSchema]]
        let singleLimit = slotSchema.utf8.count
        let multiSlot = try placement("multi-slot", slots: [slot, slot, slot])
        let totalBytes = slotSchema.utf8.count * 3 + 64

        let accepted = try decodePlacements(
            [multiSlot], layoutSchemaByteLimit: totalBytes, singleLayoutSchemaByteLimit: singleLimit
        )
        XCTAssertEqual(accepted.plugins?.compactMap { $0.plugin?.id }, ["multi-slot"])
        XCTAssertTrue(accepted.rejectedPlacements.isEmpty)

        let singleExceeded = try decodePlacements(
            [multiSlot], layoutSchemaByteLimit: totalBytes, singleLayoutSchemaByteLimit: singleLimit - 1
        )
        XCTAssertEqual(singleExceeded.rejectedPlacements, [.layoutSchemaBytes(limit: singleLimit - 1)])

        let aggregateExceeded = try decodePlacements(
            [multiSlot], layoutSchemaByteLimit: singleLimit * 2, singleLayoutSchemaByteLimit: singleLimit
        )
        XCTAssertEqual(aggregateExceeded.rejectedPlacements, [.layoutSchemaBytes(limit: singleLimit * 2)])
    }

    func test_schema_byte_budget_runs_before_typed_decoding() throws {
        let schema = #"{"type":"BasicText","node":{"value":1}}"#
        let slot: [String: Any] = ["layout_variant": ["layout_variant_schema": schema]]
        let entry = try placement("example", slots: [slot], outerLayout: nil)
        let limit = schema.utf8.count - 1

        let response = try decodePlacements([entry], layoutSchemaByteLimit: limit)
        XCTAssertEqual(response.rejectedPlacements, [.layoutSchemaBytes(limit: limit)])
        XCTAssertThrowsError(try decodePlacements([entry], layoutSchemaByteLimit: schema.utf8.count)) { error in
            guard case DecodingError.typeMismatch = error else {
                return XCTFail("Expected a typed decoding error, got \(error)")
            }
        }
    }

    func test_schema_budget_does_not_hide_an_earlier_slot_decoding_error() throws {
        let malformed = #"{"type":"BasicText","node":{"value":1}}"#
        let first: [String: Any] = ["layout_variant": ["layout_variant_schema": malformed]]
        let second = try layoutVariantSlot(text("BasicText", "Details"))
        let entry = try placement("example", slots: [first, second], outerLayout: nil)

        XCTAssertThrowsError(try decodePlacements([entry], layoutSchemaByteLimit: malformed.utf8.count)) { error in
            guard case DecodingError.typeMismatch = error else {
                return XCTFail("Expected the first slot's decoding error, got \(error)")
            }
        }
    }

    func test_slot_decodes_offer_before_charging_layout_schema_bytes() throws {
        var slot = try layoutVariantSlot(text("BasicText", "Details"))
        slot["offer"] = ["creative": false]
        let entry = try placement("example", slots: [slot], outerLayout: nil)

        XCTAssertThrowsError(try decodePlacements([entry], layoutSchemaByteLimit: 1)) { error in
            guard case DecodingError.typeMismatch(_, let context) = error else {
                return XCTFail("Expected the offer's decoding error, got \(error)")
            }
            XCTAssertEqual(context.codingPath.last?.stringValue, "creative")
        }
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

    func test_progress_indicator_charges_literal_text_across_pages_and_rejects_overflow() throws {
        let longIndicator = String(repeating: "a", count: 50_000)
        let indicator: [String: Any] = ["type": "ProgressIndicator", "node": ["indicator": longIndicator]]
        let outerLayout: [String: Any] = [
            "type": "Column",
            "node": ["children": [indicator, distribution("OneByOneDistribution")]]
        ]
        let slots = try (0..<128).map { _ in try layoutVariantSlot(column(childCount: 0)) }

        let response = try decodePlacements([
            placement("indicator-overflow", slots: slots, outerLayout: outerLayout),
            placement("within-limit")
        ])

        XCTAssertEqual(response.plugins?.compactMap { $0.plugin?.id }, ["within-limit"])
        XCTAssertEqual(response.rejectedPlacements.count, 1)
    }

    func test_progress_indicator_skips_pages_before_start_position() throws {
        let longIndicator = String(repeating: "a", count: 5_000)
        let skippedIndicator: [String: Any] = [
            "type": "ProgressIndicator",
            "node": ["indicator": longIndicator, "startPosition": 5]
        ]
        let outerLayout: [String: Any] = [
            "type": "Column",
            "node": ["children": [skippedIndicator, distribution("OneByOneDistribution")]]
        ]
        let slots = try (0..<3).map { _ in try layoutVariantSlot(column(childCount: 0)) }

        let response = try decodePlacements(
            [placement("skipped-indicator", slots: slots, outerLayout: outerLayout)],
            expandedLayoutCostLimit: 20
        )

        XCTAssertEqual(response.plugins?.compactMap { $0.plugin?.id }, ["skipped-indicator"])
    }

    func test_data_image_charges_creative_and_accessibility_group_alt_text() throws {
        let longAlt = String(repeating: "x", count: 1_024)
        let dataImage: [String: Any] = ["type": "DataImage", "node": ["imageKey": "hero"]]
        let hiddenDataImage: [String: Any] = [
            "type": "DataImage",
            "node": ["imageKey": "hero", "accessibilityHidden": true]
        ]
        let groupedRow: [String: Any] = ["type": "Row", "node": ["children": [dataImage]]]
        let grouped: [String: Any] = ["type": "AccessibilityGrouped", "node": ["child": groupedRow]]
        let offer: [String: Any] = ["creative": ["images": ["hero": ["alt": longAlt]]]]

        func slotCost(_ layout: [String: Any]) throws -> Int {
            var slot = try layoutVariantSlot(layout)
            slot["offer"] = offer
            let decoded = try decoder.decode(SelectSlot.self, from: JSONSerialization.data(withJSONObject: slot))
            return try XCTUnwrap(decoded.layoutVariant?.layoutVariantCost)
        }

        // 1,024 bytes => 3 text units (max(1024 - 1, 0) / 256 = 3).
        XCTAssertEqual(try slotCost(dataImage), 4)
        XCTAssertEqual(try slotCost(hiddenDataImage), 1)
        XCTAssertEqual(try slotCost(grouped), 6)
    }

    func test_inline_data_uri_images_charge_expanded_layout_budget() throws {
        // 16,384 bytes total => 1 + (16,384 - 1) / 4,096 = 4 units per inline image URI.
        let prefix = "data:image/png;base64,"
        let inlineURI = prefix + String(repeating: "A", count: 16_384 - prefix.count)
        let remoteURI = "https://example.test/hero.png"
        let dataImage: [String: Any] = ["type": "DataImage", "node": ["imageKey": "hero"]]
        let hiddenDataImage: [String: Any] = [
            "type": "DataImage",
            "node": ["imageKey": "hero", "accessibilityHidden": true]
        ]
        let carousel: [String: Any] = ["type": "DataImageCarousel", "node": ["imageKey": "hero", "duration": 1000]]
        let staticInline: [String: Any] = [
            "type": "StaticImage",
            "node": ["url": ["light": inlineURI, "dark": remoteURI]]
        ]
        let galleryWithInlineArrows: [String: Any] = [
            "type": "CatalogImageGallery",
            "node": [
                "backwardImage": ["light": inlineURI, "dark": remoteURI],
                "forwardImage": ["light": inlineURI, "dark": remoteURI]
            ]
        ]

        func slotCost(_ layout: [String: Any], offer: [String: Any]) throws -> Int {
            var slot = try layoutVariantSlot(layout)
            slot["offer"] = offer
            let decoded = try decoder.decode(SelectSlot.self, from: JSONSerialization.data(withJSONObject: slot))
            return try XCTUnwrap(decoded.layoutVariant?.layoutVariantCost)
        }

        let remoteOffer: [String: Any] = ["creative": ["images": ["hero": ["light": remoteURI, "dark": remoteURI]]]]
        let identicalInlineOffer: [String: Any] = ["creative": ["images": ["hero": ["light": inlineURI, "dark": inlineURI]]]]
        let distinctDarkURI = prefix + String(repeating: "B", count: 16_384 - prefix.count)
        let distinctInlineOffer: [String: Any] = ["creative": ["images": ["hero": ["light": inlineURI, "dark": distinctDarkURI]]]]
        let emptyGalleryOffer: [String: Any] = ["creative": [String: Any]()]
        let singleImageGalleryOffer: [String: Any] = [
            "creative": [String: Any](),
            "catalog_items": [["images": ["front": ["light": remoteURI]]]]
        ]
        let multiImageGalleryOffer: [String: Any] = [
            "creative": [String: Any](),
            "catalog_items": [["images": ["front": ["light": remoteURI], "side": ["light": remoteURI]]]]
        ]

        // Remote URLs add no inline image cost; identical light/dark charge once (4 units), distinct charge both (8 units).
        XCTAssertEqual(try slotCost(dataImage, offer: remoteOffer), 1)
        XCTAssertEqual(try slotCost(dataImage, offer: identicalInlineOffer), 5)
        XCTAssertEqual(try slotCost(dataImage, offer: distinctInlineOffer), 9)
        XCTAssertEqual(try slotCost(hiddenDataImage, offer: distinctInlineOffer), 9)
        XCTAssertEqual(try slotCost(carousel, offer: distinctInlineOffer), 10)
        XCTAssertEqual(try slotCost(staticInline, offer: remoteOffer), 5)
        // Gallery navigation arrows charge only when the gallery has multiple images to navigate.
        XCTAssertEqual(try slotCost(galleryWithInlineArrows, offer: emptyGalleryOffer), 1)
        XCTAssertEqual(try slotCost(galleryWithInlineArrows, offer: singleImageGalleryOffer), 2)
        XCTAssertEqual(try slotCost(galleryWithInlineArrows, offer: multiImageGalleryOffer), 11)

        // Repeated DataImage nodes referencing a large inline image exceed the expanded layout budget.
        let largeInlineURI = prefix + String(repeating: "B", count: 524_288 - prefix.count)
        let largeOffer: [String: Any] = ["creative": ["images": ["hero": ["light": largeInlineURI]]]]
        let repeatedImages: [String: Any] = [
            "type": "Column",
            "node": ["children": Array(repeating: dataImage, count: 40)]
        ]
        var heavySlot = try layoutVariantSlot(repeatedImages)
        heavySlot["offer"] = largeOffer
        let heavyPlacement = try placement(
            "heavy-inline",
            slots: [heavySlot],
            outerLayout: distribution("OneByOneDistribution")
        )
        let decoded = try decodePlacements([heavyPlacement, try placement("valid")])
        XCTAssertEqual(decoded.plugins?.compactMap { $0.plugin?.id }, ["valid"])
        guard case .expandedLayoutNodes? = decoded.rejectedPlacements.first else {
            return XCTFail("Expected heavy inline image placement to be rejected by expanded layout budget")
        }
    }

    func test_blank_image_urls_normalize_to_empty_and_precompute_inline_image_units() throws {
        let blankMax = String(repeating: " ", count: SelectDecodeLimits.maxPlaceholderValueLength)
        let paddedRemote = String(repeating: " ", count: 1_024) + "https://example.test/hero.png"
        let prefix = "  data:image/png;base64,"
        let paddedInline = prefix + String(repeating: "A", count: 16_384 - prefix.count)

        XCTAssertEqual(try SelectDecodeLimits.validateImageURLValue(""), "")
        XCTAssertEqual(try SelectDecodeLimits.validateImageURLValue("   \n\t "), "")
        XCTAssertEqual(try SelectDecodeLimits.validateImageURLValue(blankMax), "")
        XCTAssertEqual(try SelectDecodeLimits.validateImageURLValue(paddedRemote), paddedRemote)
        XCTAssertEqual(try SelectDecodeLimits.validateImageURLValue(paddedInline), paddedInline)

        let paddedRemoteDecoded = try SelectDecodeLimits.validateImageURLWithUnits(paddedRemote)
        XCTAssertEqual(paddedRemoteDecoded.url, paddedRemote)
        XCTAssertEqual(paddedRemoteDecoded.inlineImageUnits, 0)
        let paddedInlineDecoded = try SelectDecodeLimits.validateImageURLWithUnits(paddedInline)
        XCTAssertEqual(paddedInlineDecoded.url, paddedInline)
        XCTAssertEqual(paddedInlineDecoded.inlineImageUnits, 4)

        let zwspInline = "\u{200B}" + paddedInline.trimmingCharacters(in: .whitespacesAndNewlines)
        let expectedZWSPUnits = "\u{200B}".unicodeScalars.first.map(
            CharacterSet.whitespacesAndNewlines.contains
        ) == true ? 5 : 0
        XCTAssertEqual(SelectSchemaParsing.inlineImageUnits(for: zwspInline), expectedZWSPUnits)

        let decoded = try decodePlacements([
            try placement("blank-images", slots: [["offer": [
                "creative": [
                    "images": [
                        "blank": ["light": blankMax, "dark": " \t\n "],
                        "empty": ["light": "", "dark": paddedRemote],
                        "inline": ["light": paddedInline, "dark": paddedInline]
                    ]
                ],
                "catalog_items": [[
                    "images": [
                        "blank": ["light": blankMax, "dark": blankMax],
                        "inline": ["light": paddedInline, "dark": paddedRemote]
                    ]
                ]]
            ]]])
        ])
        XCTAssertTrue(decoded.rejectedPlacements.isEmpty)
        let offer = try XCTUnwrap(decoded.plugins?.first?.plugin?.config?.slots.first?.offer)
        let creativeBlank = try XCTUnwrap(offer.creative?.images?["blank"])
        XCTAssertEqual(creativeBlank.light, "")
        XCTAssertEqual(creativeBlank.dark, "")
        XCTAssertEqual(creativeBlank.inlineImageUnits, 0)

        let creativeEmpty = try XCTUnwrap(offer.creative?.images?["empty"])
        XCTAssertEqual(creativeEmpty.light, "")
        XCTAssertEqual(creativeEmpty.dark, paddedRemote)
        XCTAssertEqual(creativeEmpty.inlineImageUnits, 0)

        let creativeInline = try XCTUnwrap(offer.creative?.images?["inline"])
        XCTAssertEqual(creativeInline.light, paddedInline)
        XCTAssertEqual(creativeInline.inlineImageUnits, 4)

        let catalogBlank = try XCTUnwrap(offer.catalogItems?.first?.images?["blank"])
        XCTAssertEqual(catalogBlank.light, "")
        XCTAssertEqual(catalogBlank.dark, "")
        XCTAssertEqual(catalogBlank.inlineImageUnits, 0)

        let catalogInline = try XCTUnwrap(offer.catalogItems?.first?.images?["inline"])
        XCTAssertEqual(catalogInline.inlineImageUnits, 4)
    }

    func test_repeated_gallery_and_data_image_nodes_use_precomputed_and_cached_inline_units() throws {
        let blankMax = String(repeating: " ", count: SelectDecodeLimits.maxPlaceholderValueLength)
        let paddedRemote = String(repeating: " ", count: SelectDecodeLimits.maxPlaceholderValueLength - 32)
            + "https://example.test/a.png"
        let gallery: [String: Any] = ["type": "CatalogImageGallery", "node": [String: Any]()]
        let dataImage: [String: Any] = ["type": "DataImage", "node": ["imageKey": "img1"]]
        let catalogItems: [[String: Any]] = (0..<64).map { _ in
            ["images": ["img1": ["light": blankMax, "dark": paddedRemote]]]
        }
        let repeatedGalleries: [String: Any] = [
            "type": "Column",
            "node": ["children": Array(repeating: gallery, count: 100)]
        ]
        let largeCatalogOffer: [String: Any] = ["creative": [String: Any](), "catalog_items": catalogItems]

        func decodeVariant(
            _ layout: [String: Any],
            offerJSON: [String: Any]
        ) throws -> SelectSchemaParsing.DecodedSlotLayout {
            let offer = try decoder.decode(SelectOffer.self, from: JSONSerialization.data(withJSONObject: offerJSON))
            let schemaData = try JSONSerialization.data(withJSONObject: layout)
            let schemaString = try XCTUnwrap(String(bytes: schemaData, encoding: .utf8))
            var budget = SelectDecodeLimits.SchemaByteBudget(
                perSchemaLimit: SelectDecodeLimits.maxSingleLayoutSchemaBytes,
                placementLimit: SelectDecodeLimits.maxLayoutSchemaBytes
            )
            return try XCTUnwrap(
                SelectSchemaParsing.decodeLayoutVariantSchema(
                    schemaString,
                    offer: offer,
                    limit: SelectDecodeLimits.maxExpandedLayoutCost,
                    budget: &budget
                )
            )
        }

        // Standalone creative galleries scan only the first catalog item once across all 100 galleries.
        let standaloneGalleries = try decodeVariant(repeatedGalleries, offerJSON: largeCatalogOffer)
        XCTAssertEqual(standaloneGalleries.cost, 201)
        XCTAssertEqual(standaloneGalleries.galleryContentItemsScanned, 1)

        // Collection galleries scan each of the 64 catalog items once across all 100 galleries.
        let combinedGalleries = try decodeVariant(
            catalog("CatalogCombinedCollection", template: repeatedGalleries),
            offerJSON: largeCatalogOffer
        )
        // 1 CatalogCombinedCollection + 1 Column + 100 * (1 gallery + 1 catalog image) = 202.
        XCTAssertEqual(combinedGalleries.cost, 202)
        XCTAssertEqual(combinedGalleries.galleryContentItemsScanned, 64)

        // Standalone and collection galleries in one layout share the first-item cache in both orders.
        // Give item 0 (7 units) and the last item (8 units) different nonzero costs so saving the
        // collection maximum as the first item's cached cost fails the reverse-order assertion.
        let prefix = "data:image/png;base64,"
        let inlineURI = prefix + String(repeating: "A", count: 16_384 - prefix.count)
        let darkInlineURI = prefix + String(repeating: "B", count: 16_384 - prefix.count)
        let longAlt = String(repeating: "a", count: 1_024)
        var mixedCatalogItems = catalogItems
        mixedCatalogItems[0] = ["images": ["img1": ["light": inlineURI, "alt": longAlt]]]
        mixedCatalogItems[mixedCatalogItems.count - 1] = [
            "images": ["img1": ["light": inlineURI, "dark": darkInlineURI]]
        ]
        let mixedCatalogOffer: [String: Any] = ["creative": [String: Any](), "catalog_items": mixedCatalogItems]
        let singleGalleryColumn: [String: Any] = ["type": "Column", "node": ["children": [gallery]]]
        let collectionGallery = catalog("CatalogCombinedCollection", template: singleGalleryColumn)
        let standaloneThenCollection = try decodeVariant(
            ["type": "Column", "node": ["children": [gallery, collectionGallery]]],
            offerJSON: mixedCatalogOffer
        )
        // 7 nodes + 7 content (standalone item 0) + 8 content (combined max(7, 8)) = 22.
        XCTAssertEqual(standaloneThenCollection.cost, 22)
        XCTAssertEqual(standaloneThenCollection.galleryContentItemsScanned, 64)

        let collectionThenStandalone = try decodeVariant(
            ["type": "Column", "node": ["children": [collectionGallery, gallery]]],
            offerJSON: mixedCatalogOffer
        )
        XCTAssertEqual(collectionThenStandalone.cost, 22)
        XCTAssertEqual(collectionThenStandalone.galleryContentItemsScanned, 64)

        let repeatedDataImages: [String: Any] = [
            "type": "Column",
            "node": ["children": Array(repeating: dataImage, count: 20)]
        ]
        var dataImageSlot = try layoutVariantSlot(catalog("CatalogCombinedCollection", template: repeatedDataImages))
        dataImageSlot["offer"] = largeCatalogOffer
        let decodedDataImages = try decoder.decode(
            SelectSlot.self,
            from: JSONSerialization.data(withJSONObject: dataImageSlot)
        )
        // 1 CatalogCombinedCollection + 1 Column + 20 DataImage nodes = 22.
        XCTAssertEqual(decodedDataImages.layoutVariant?.layoutVariantCost, 22)

        // Cached gallery content units preserve exact inline-image and alt-text charges across collections.
        let richOffer: [String: Any] = [
            "creative": [String: Any](),
            "catalog_items": [
                ["images": ["img1": ["light": inlineURI, "alt": longAlt]]],
                ["images": ["img1": ["light": inlineURI, "dark": darkInlineURI]]]
            ]
        ]
        let twoGalleries: [String: Any] = [
            "type": "Column",
            "node": ["children": [gallery, gallery]]
        ]

        // Item 0: 3 alt units + 4 inline units = 7; Item 1: 0 alt units + 8 inline units = 8.
        // Creative uses item 0: 1 Column + 2 * (1 gallery + 1 image + 7 content) = 19.
        let creativeRich = try decodeVariant(twoGalleries, offerJSON: richOffer)
        XCTAssertEqual(creativeRich.cost, 19)
        XCTAssertEqual(creativeRich.galleryContentItemsScanned, 1)

        // Combined uses max(7, 8) = 8: 1 Collection + 1 Column + 2 * (1 gallery + 1 image + 8 content) = 22.
        let combinedRich = try decodeVariant(catalog("CatalogCombinedCollection", template: twoGalleries), offerJSON: richOffer)
        XCTAssertEqual(combinedRich.cost, 22)
        XCTAssertEqual(combinedRich.galleryContentItemsScanned, 2)

        // Stacked uses per-item sum (7 + 8 = 15): 1 Collection + 2 items * (1 Column + 2 galleries + 2 images) + 2 * 15 = 41.
        let stackedRich = try decodeVariant(catalog("CatalogStackedCollection", template: twoGalleries), offerJSON: richOffer)
        XCTAssertEqual(stackedRich.cost, 41)
        XCTAssertEqual(stackedRich.galleryContentItemsScanned, 2)

        // Visible and statically false `When` galleries in the same layout keep separate caches
        // so inline-image units are charged only for rendering galleries and alt-text units for both.
        let staticallyFalsePredicate: [String: Any] = [
            "type": "StaticBoolean",
            "predicate": ["condition": "is-true", "value": false]
        ]
        let hiddenTwoGalleries: [String: Any] = [
            "type": "When",
            "node": ["predicates": [staticallyFalsePredicate], "children": [gallery, gallery]]
        ]
        let mixedRenderGalleries: [String: Any] = [
            "type": "Column",
            "node": ["children": [gallery, gallery, hiddenTwoGalleries]]
        ]

        // Creative: 10 nodes + 2 * 7 (visible) + 2 * 3 (alt-only) = 30; 1 visible + 1 alt-only item scan.
        let mixedCreative = try decodeVariant(mixedRenderGalleries, offerJSON: richOffer)
        XCTAssertEqual(mixedCreative.cost, 30)
        XCTAssertEqual(mixedCreative.galleryContentItemsScanned, 2)

        // Combined: 11 nodes + 2 * max(7, 8) + 2 * max(3, 0) = 33; 2 visible + 2 alt-only item scans.
        let mixedCombined = try decodeVariant(
            catalog("CatalogCombinedCollection", template: mixedRenderGalleries),
            offerJSON: richOffer
        )
        XCTAssertEqual(mixedCombined.cost, 33)
        XCTAssertEqual(mixedCombined.galleryContentItemsScanned, 4)

        // Stacked: 21 nodes + 2 * (7 + 8) + 2 * (3 + 0) = 57; 2 visible + 2 alt-only item scans.
        let mixedStacked = try decodeVariant(
            catalog("CatalogStackedCollection", template: mixedRenderGalleries),
            offerJSON: richOffer
        )
        XCTAssertEqual(mixedStacked.cost, 57)
        XCTAssertEqual(mixedStacked.galleryContentItemsScanned, 4)

        // Reverse order (hidden before visible) also keeps both caches isolated: 6 nodes + 3 + 7 = 16.
        let hiddenThenVisible: [String: Any] = [
            "type": "Column",
            "node": [
                "children": [
                    ["type": "When", "node": ["predicates": [staticallyFalsePredicate], "children": [gallery]]],
                    gallery
                ]
            ]
        ]
        let reverseMixed = try decodeVariant(hiddenThenVisible, offerJSON: richOffer)
        XCTAssertEqual(reverseMixed.cost, 16)
        XCTAssertEqual(reverseMixed.galleryContentItemsScanned, 2)
    }

    func test_data_image_charges_catalog_alt_text_across_collections() throws {
        let longAlt = String(repeating: "c", count: 1_024)
        let dataImage: [String: Any] = ["type": "DataImage", "node": ["imageKey": "thumb"]]
        let rowTemplate: [String: Any] = ["type": "Row", "node": ["children": [dataImage]]]
        let stacked = catalog("CatalogStackedCollection", template: rowTemplate)
        let carousel = catalog("CatalogCarouselCollection", template: rowTemplate)
        let combined = catalog("CatalogCombinedCollection", template: rowTemplate)
        let offer: [String: Any] = [
            "creative": [String: Any](),
            "catalog_items": [
                ["images": ["thumb": ["alt": longAlt]]],
                ["images": ["thumb": ["alt": longAlt]]]
            ]
        ]

        func slotCost(_ layout: [String: Any]) throws -> Int {
            var slot = try layoutVariantSlot(layout)
            slot["offer"] = offer
            let decoded = try decoder.decode(SelectSlot.self, from: JSONSerialization.data(withJSONObject: slot))
            return try XCTUnwrap(decoded.layoutVariant?.layoutVariantCost)
        }

        // Stacked: 1 collection + 2*1 row + 2*1 image = 5 nodes, plus 2*3 = 6 text units => 11.
        XCTAssertEqual(try slotCost(stacked), 11)
        // Carousel: 1 collection + 3*1 row + 3*1 image = 7 nodes, plus 2*3 = 6 text units => 13.
        XCTAssertEqual(try slotCost(carousel), 13)
        // Combined: 1 collection + 1 row + 1 image = 3 nodes, plus max(3, 3) = 3 text units => 6.
        XCTAssertEqual(try slotCost(combined), 6)
    }

    func test_rejects_data_image_with_image_key_over_max_length() throws {
        let longKey = String(repeating: "k", count: SelectDecodeLimits.maxImageKeyLength + 1)
        let maxKey = String(repeating: "k", count: SelectDecodeLimits.maxImageKeyLength)
        func dataImageNode(_ key: String, hidden: Bool = false) -> [String: Any] {
            var node: [String: Any] = ["imageKey": key]
            if hidden { node["accessibilityHidden"] = true }
            return ["type": "DataImage", "node": node]
        }
        func slot(_ layout: [String: Any], itemCount: Int = 0) throws -> [String: Any] {
            var slot = try layoutVariantSlot(layout)
            var offer: [String: Any] = ["creative": [String: Any]()]
            if itemCount > 0 {
                offer["catalog_items"] = Array(repeating: ["images": ["other": [String: Any]()]], count: itemCount)
            }
            slot["offer"] = offer
            return slot
        }

        let longRow: [String: Any] = ["type": "Row", "node": ["children": [dataImageNode(longKey)]]]
        let groupedLong: [String: Any] = ["type": "AccessibilityGrouped", "node": ["child": longRow]]
        let response = try decodePlacements([
            placement("long-creative-key", slots: [try slot(dataImageNode(longKey))]),
            placement("long-hidden-key", slots: [try slot(dataImageNode(longKey, hidden: true))]),
            placement("long-grouped-key", slots: [try slot(groupedLong)]),
            placement("long-combined-key", slots: [
                try slot(catalog("CatalogCombinedCollection", template: longRow), itemCount: 2)
            ]),
            placement("long-stacked-key", slots: [
                try slot(catalog("CatalogStackedCollection", template: longRow), itemCount: 2)
            ]),
            placement("long-outer-key", outerLayout: dataImageNode(longKey)),
            placement("within-limit", slots: [try slot(dataImageNode(maxKey))])
        ])

        XCTAssertEqual(response.plugins?.compactMap { $0.plugin?.id }, ["within-limit"])
        XCTAssertEqual(response.rejectedPlacements, Array(repeating: .imageKey, count: 6))
    }

    func test_data_image_charges_image_key_alternatives_across_catalog_collections() throws {
        let multiKey = (0..<32).map { "k\($0)" }.joined(separator: "|")
        let dataImage: [String: Any] = ["type": "DataImage", "node": ["imageKey": multiKey]]
        let primaryHitImage: [String: Any] = ["type": "DataImage", "node": ["imageKey": "primary|fallback|other"]]
        let hiddenDataImage: [String: Any] = [
            "type": "DataImage",
            "node": ["imageKey": multiKey, "accessibilityHidden": true]
        ]
        let combinedOverTemplate: [String: Any] = [
            "type": "Row", "node": ["children": Array(repeating: dataImage, count: 5)]
        ]
        let combinedWithinTemplate: [String: Any] = [
            "type": "Row", "node": ["children": Array(repeating: dataImage, count: 4)]
        ]
        let halfBudgetTemplate: [String: Any] = [
            "type": "Row", "node": ["children": Array(repeating: dataImage, count: 3)]
        ]
        let primaryHitTemplate: [String: Any] = [
            "type": "Row", "node": ["children": Array(repeating: primaryHitImage, count: 7)]
        ]
        let hiddenOverTemplate: [String: Any] = [
            "type": "Row", "node": ["children": Array(repeating: hiddenDataImage, count: 5)]
        ]
        let hiddenWithinTemplate: [String: Any] = [
            "type": "Row", "node": ["children": Array(repeating: hiddenDataImage, count: 4)]
        ]

        func catalogSlot(
            _ type: String,
            template: [String: Any],
            itemCount: Int,
            imageKey: String? = "other"
        ) throws -> [String: Any] {
            var slot = try layoutVariantSlot(catalog(type, template: template))
            let item: [String: Any] = imageKey.map { ["images": [$0: [String: Any]()]] } ?? [:]
            slot["offer"] = [
                "creative": [String: Any](),
                "catalog_items": Array(repeating: item, count: itemCount)
            ]
            return slot
        }

        let eightPrimaryHitSlots = try (0..<8).map { _ in
            try catalogSlot(
                "CatalogCombinedCollection", template: primaryHitTemplate, itemCount: 100, imageKey: "primary"
            )
        }
        let twoHalfBudgetSlots = try (0..<2).map { _ in
            try catalogSlot("CatalogCombinedCollection", template: halfBudgetTemplate, itemCount: 100)
        }

        let combinedResponse = try decodePlacements([
            placement("combined-over-lookup-budget", slots: [
                try catalogSlot("CatalogCombinedCollection", template: combinedOverTemplate, itemCount: 128)
            ]),
            placement("combined-within-lookup-budget", slots: [
                try catalogSlot("CatalogCombinedCollection", template: combinedWithinTemplate, itemCount: 128)
            ]),
            placement("combined-multi-slot-over-lookup-budget", slots: twoHalfBudgetSlots),
            placement("combined-multi-slot-single-within-budget", slots: [twoHalfBudgetSlots[0]]),
            placement("combined-without-item-images", slots: [
                try catalogSlot(
                    "CatalogCombinedCollection",
                    template: combinedOverTemplate,
                    itemCount: 128,
                    imageKey: nil
                )
            ]),
            placement("combined-primary-hits-within-budget", slots: eightPrimaryHitSlots)
        ])

        XCTAssertEqual(
            combinedResponse.plugins?.compactMap { $0.plugin?.id },
            [
                "combined-within-lookup-budget",
                "combined-multi-slot-single-within-budget",
                "combined-without-item-images",
                "combined-primary-hits-within-budget"
            ]
        )
        XCTAssertEqual(combinedResponse.rejectedPlacements, [
            .imageKeyLookupWork(limit: SelectDecodeLimits.maxImageKeyLookupWork),
            .imageKeyLookupWork(limit: SelectDecodeLimits.maxImageKeyLookupWork)
        ])

        let stackedResponse = try decodePlacements([
            placement("stacked-hidden-over-lookup-budget", slots: [
                try catalogSlot("CatalogStackedCollection", template: hiddenOverTemplate, itemCount: 128)
            ]),
            placement("stacked-hidden-within-lookup-budget", slots: [
                try catalogSlot("CatalogStackedCollection", template: hiddenWithinTemplate, itemCount: 128)
            ])
        ])

        XCTAssertEqual(
            stackedResponse.plugins?.compactMap { $0.plugin?.id },
            ["stacked-hidden-within-lookup-budget"]
        )
        XCTAssertEqual(stackedResponse.rejectedPlacements, [
            .imageKeyLookupWork(limit: SelectDecodeLimits.maxImageKeyLookupWork)
        ])
    }

    func test_data_image_carousel_charges_matched_image_alt_text_and_rejects_overflow() throws {
        let longAlt = String(repeating: "m", count: 10_000)
        let carousel: [String: Any] = ["type": "DataImageCarousel", "node": ["imageKey": "hero", "duration": 1000]]
        let outerLayout: [String: Any] = [
            "type": "Column",
            "node": ["children": [distribution("OneByOneDistribution")]]
        ]

        var matchedSlot = try layoutVariantSlot(carousel)
        matchedSlot["offer"] = [
            "creative": [
                "images": [
                    "hero-1": ["alt": longAlt],
                    "hero-2": ["alt": longAlt]
                ]
            ]
        ]
        var unmatchedSlot = try layoutVariantSlot(carousel)
        unmatchedSlot["offer"] = [
            "creative": [
                "images": [
                    "other-1": ["alt": longAlt],
                    "other-2": ["alt": longAlt]
                ]
            ]
        ]

        let response = try decodePlacements([
            placement("matched-overflow", slots: [matchedSlot], outerLayout: outerLayout),
            placement("unmatched-allowed", slots: [unmatchedSlot], outerLayout: outerLayout)
        ], expandedLayoutCostLimit: 40)

        XCTAssertEqual(response.plugins?.compactMap { $0.plugin?.id }, ["unmatched-allowed"])
        XCTAssertEqual(response.rejectedPlacements.count, 1)
    }

    func test_gallery_alt_text_charges_first_catalog_item_and_rejects_overflow() throws {
        let shortAlt = String(repeating: "a", count: 1_024)
        let longAlt = String(repeating: "b", count: 2_048)
        let gallery: [String: Any] = ["type": "CatalogImageGallery", "node": [String: Any]()]
        let outerLayout: [String: Any] = [
            "type": "Column",
            "node": ["children": [distribution("OneByOneDistribution")]]
        ]
        let first: [String: Any] = ["images": ["front": ["alt": shortAlt]]]
        let second: [String: Any] = ["images": ["front": ["alt": longAlt], "side": ["alt": longAlt]]]

        var firstItemSlot = try layoutVariantSlot(gallery)
        firstItemSlot["offer"] = ["creative": [String: Any](), "catalog_items": [first, second]]
        var secondItemFirstSlot = try layoutVariantSlot(gallery)
        secondItemFirstSlot["offer"] = ["creative": [String: Any](), "catalog_items": [second, first]]

        let placements = try [
            placement("first-item", slots: [firstItemSlot], outerLayout: outerLayout),
            placement("second-item-first", slots: [secondItemFirstSlot], outerLayout: outerLayout),
            placement("other")
        ]

        // Outer (2) + gallery node (1) + max images (2) + first item alt (3) = 8;
        // when second is first: 2 + 1 + 2 + (7 + 7) = 19.
        let atFirstLimit = try decodePlacements(placements, expandedLayoutCostLimit: 8)
        XCTAssertEqual(atFirstLimit.plugins?.compactMap { $0.plugin?.id }, ["first-item", "other"])
        XCTAssertEqual(
            atFirstLimit.rejectedPlacements,
            [.expandedLayoutNodes(count: 19, distributions: 1, limit: 8)]
        )

        let belowFirstLimit = try decodePlacements(placements, expandedLayoutCostLimit: 7)
        XCTAssertEqual(belowFirstLimit.plugins?.compactMap { $0.plugin?.id }, ["other"])
        XCTAssertEqual(
            belowFirstLimit.rejectedPlacements,
            [
                .expandedLayoutNodes(count: 8, distributions: 1, limit: 7),
                .expandedLayoutNodes(count: 19, distributions: 1, limit: 7)
            ]
        )

        let atSecondLimit = try decodePlacements(placements, expandedLayoutCostLimit: 19)
        XCTAssertEqual(atSecondLimit.plugins?.compactMap { $0.plugin?.id }, ["first-item", "second-item-first", "other"])
        XCTAssertTrue(atSecondLimit.rejectedPlacements.isEmpty)
    }

    func test_gallery_alt_text_charges_stacked_totals_and_rejects_overflow() throws {
        let shortAlt = String(repeating: "a", count: 1_024)
        let longAlt = String(repeating: "b", count: 2_048)
        let gallery: [String: Any] = ["type": "CatalogImageGallery", "node": [String: Any]()]
        let layout = catalog("CatalogStackedCollection", template: ["type": "Column", "node": ["children": [gallery]]])
        let outerLayout: [String: Any] = [
            "type": "Column",
            "node": ["children": [distribution("OneByOneDistribution")]]
        ]
        let first: [String: Any] = ["images": ["front": ["alt": shortAlt]]]
        let second: [String: Any] = ["images": ["front": ["alt": shortAlt], "side": ["alt": longAlt]]]

        var slot = try layoutVariantSlot(layout)
        slot["offer"] = ["creative": [String: Any](), "catalog_items": [first, second]]
        let placements = try [
            placement("stacked", slots: [slot], outerLayout: outerLayout),
            placement("other")
        ]

        // Outer (2) + stacked nodes (8) + stacked alt units (3 + 3 + 7 = 13) = 23.
        let atLimit = try decodePlacements(placements, expandedLayoutCostLimit: 23)
        XCTAssertEqual(atLimit.plugins?.compactMap { $0.plugin?.id }, ["stacked", "other"])
        XCTAssertTrue(atLimit.rejectedPlacements.isEmpty)

        let belowLimit = try decodePlacements(placements, expandedLayoutCostLimit: 22)
        XCTAssertEqual(belowLimit.plugins?.compactMap { $0.plugin?.id }, ["other"])
        XCTAssertEqual(
            belowLimit.rejectedPlacements,
            [.expandedLayoutNodes(count: 23, distributions: 1, limit: 22)]
        )
    }

    func test_gallery_alt_text_charges_largest_combined_item_and_rejects_overflow() throws {
        let shortAlt = String(repeating: "a", count: 1_024)
        let longAlt = String(repeating: "b", count: 2_048)
        let gallery: [String: Any] = ["type": "CatalogImageGallery", "node": [String: Any]()]
        let layout = catalog("CatalogCombinedCollection", template: ["type": "Column", "node": ["children": [gallery]]])
        let outerLayout: [String: Any] = [
            "type": "Column",
            "node": ["children": [distribution("OneByOneDistribution")]]
        ]
        let first: [String: Any] = ["images": ["front": ["alt": shortAlt]]]
        let second: [String: Any] = ["images": ["front": ["alt": shortAlt], "side": ["alt": longAlt]]]

        var slot = try layoutVariantSlot(layout)
        slot["offer"] = ["creative": [String: Any](), "catalog_items": [first, second]]
        let placements = try [
            placement("combined", slots: [slot], outerLayout: outerLayout),
            placement("other")
        ]

        // Outer (2) + combined nodes (5) + largest selectable item alt units (max(3, 3 + 7) = 10) = 17.
        let atLimit = try decodePlacements(placements, expandedLayoutCostLimit: 17)
        XCTAssertEqual(atLimit.plugins?.compactMap { $0.plugin?.id }, ["combined", "other"])
        XCTAssertTrue(atLimit.rejectedPlacements.isEmpty)

        let belowLimit = try decodePlacements(placements, expandedLayoutCostLimit: 16)
        XCTAssertEqual(belowLimit.plugins?.compactMap { $0.plugin?.id }, ["other"])
        XCTAssertEqual(
            belowLimit.rejectedPlacements,
            [.expandedLayoutNodes(count: 17, distributions: 1, limit: 16)]
        )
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
            slots: Array(repeating: slot, count: 100),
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

    func test_charges_when_predicates_across_distributions_and_rejects_overflow() throws {
        let placeholderPredicate: [String: Any] = [
            "type": "Placeholder",
            "predicate": [
                "type": "TextValue",
                "content": ["condition": "is", "input": "%^DATA.creativeCopy.title^%", "value": "Example"]
            ]
        ]
        let slotLayout: [String: Any] = [
            "type": "When",
            "node": ["predicates": Array(repeating: placeholderPredicate, count: 20), "children": [] as [Any]]
        ]
        let slot = try layoutVariantSlot(slotLayout)
        let outer: [String: Any] = [
            "type": "Column",
            "node": ["children": Array(repeating: distribution("OneByOneDistribution"), count: 3)]
        ]
        let candidate = try placement("progress", slots: [slot], outerLayout: outer)

        // 4 outer nodes + 3 distributions * (1 When node + 19 extra predicates).
        try assertPlacementBudget(candidate, expected: 64, distributions: 3)
    }

    func test_charges_when_predicates_in_accessibility_and_catalog_walkers() throws {
        let placeholderPredicate: [String: Any] = [
            "type": "Placeholder",
            "predicate": [
                "type": "TextValue",
                "content": ["condition": "is", "input": "%^DATA.creativeCopy.title^%", "value": "Example"]
            ]
        ]
        let whenNode: [String: Any] = [
            "type": "When",
            "node": ["predicates": Array(repeating: placeholderPredicate, count: 5), "children": [] as [Any]]
        ]
        let row: [String: Any] = ["type": "Row", "node": ["children": [whenNode]]]
        let group: [String: Any] = ["type": "AccessibilityGrouped", "node": ["child": row]]
        // 1 group + 1 row + 1 when + 4 extra predicates.
        XCTAssertEqual(try variantCost(group), 7)

        let cardCarousel = catalog("CatalogCarouselCollection", template: row)
        // 1 carousel + (2 items + 1 template adaptation) * (1 row + 1 when + 4 extra predicates).
        XCTAssertEqual(try variantCost(cardCarousel, itemCount: 2), 19)

        let actionRow: [String: Any] = ["type": "Row", "node": ["children": [textLink(children: [whenNode])]]]
        let actionCarousel = catalog("CatalogCarouselCollection", template: actionRow)
        // 1 carousel + (1 item + 1 template adaptation) * (1 row + 1 link + 1 when + 4 extra predicates).
        XCTAssertEqual(try variantCost(actionCarousel, itemCount: 1), 15)
    }

    func test_charges_conditional_transition_predicates_against_expanded_budget() throws {
        let placeholderPredicate: [String: Any] = [
            "type": "Placeholder",
            "predicate": [
                "type": "TextValue",
                "content": ["condition": "is", "input": "%^DATA.creativeCopy.title^%", "value": "Example"]
            ]
        ]
        let row: [String: Any] = [
            "type": "Row",
            "node": [
                "styles": [
                    "conditionalTransitions": [
                        "duration": 0,
                        "value": ["own": ["container": ["opacity": 0.5]]],
                        "predicates": Array(repeating: placeholderPredicate, count: 10)
                    ]
                ],
                "children": [] as [Any]
            ]
        ]
        // 1 row + 10 conditional transition predicates.
        XCTAssertEqual(try variantCost(row), 11)

        let slot = try layoutVariantSlot(row)
        let outer: [String: Any] = [
            "type": "Column",
            "node": ["children": Array(repeating: distribution("OneByOneDistribution"), count: 2)]
        ]
        let candidate = try placement("progress", slots: [slot], outerLayout: outer)
        // 3 outer nodes + 2 distributions * (1 row + 10 conditional transition predicates).
        try assertPlacementBudget(candidate, expected: 25, distributions: 2)
    }

    func test_gallery_counter_transition_charges_standalone_combined_and_stacked_budgets() throws {
        let outer = distribution("OneByOneDistribution")
        let oneImage: [String: Any] = ["images": ["front": [String: Any]()]]
        let twoImages: [String: Any] = ["images": ["front": [String: Any](), "side": [String: Any]()]]
        let noImages: [String: Any] = [:]
        let gallery = counterTransitionGallery(predicateCount: 5)

        // Standalone: charges counter predicates only when the first catalog item has more than one image.
        var standaloneActiveSlot = try layoutVariantSlot(gallery)
        standaloneActiveSlot["offer"] = ["creative": [String: Any](), "catalog_items": [twoImages, oneImage]]
        var standaloneSingleFirstSlot = try layoutVariantSlot(gallery)
        standaloneSingleFirstSlot["offer"] = ["creative": [String: Any](), "catalog_items": [oneImage, twoImages]]
        let standalonePlacements = try [
            placement("standalone-active", slots: [standaloneActiveSlot], outerLayout: outer),
            placement("standalone-single-first", slots: [standaloneSingleFirstSlot], outerLayout: outer),
            placement("other")
        ]
        // Active: outer (1) + gallery (1) + max images (2) + counter predicates (5) = 9;
        // single-image first item: outer (1) + gallery (1) + max images (2) = 4.
        let standaloneAtActiveLimit = try decodePlacements(standalonePlacements, expandedLayoutCostLimit: 9)
        XCTAssertEqual(
            standaloneAtActiveLimit.plugins?.compactMap { $0.plugin?.id },
            ["standalone-active", "standalone-single-first", "other"]
        )
        XCTAssertTrue(standaloneAtActiveLimit.rejectedPlacements.isEmpty)
        let standaloneBelowActiveLimit = try decodePlacements(standalonePlacements, expandedLayoutCostLimit: 8)
        XCTAssertEqual(
            standaloneBelowActiveLimit.plugins?.compactMap { $0.plugin?.id },
            ["standalone-single-first", "other"]
        )
        XCTAssertEqual(
            standaloneBelowActiveLimit.rejectedPlacements,
            [.expandedLayoutNodes(count: 9, distributions: 1, limit: 8)]
        )
        let standaloneBelowSingleLimit = try decodePlacements(
            try [
                placement("standalone-single-first", slots: [standaloneSingleFirstSlot], outerLayout: outer),
                placement("other")
            ],
            expandedLayoutCostLimit: 3
        )
        XCTAssertEqual(standaloneBelowSingleLimit.plugins?.compactMap { $0.plugin?.id }, ["other"])
        XCTAssertEqual(
            standaloneBelowSingleLimit.rejectedPlacements,
            [.expandedLayoutNodes(count: 4, distributions: 1, limit: 3)]
        )

        // Combined: charges once when any selectable catalog item has more than one image, even with multiple multi-image items.
        let combinedLayout = catalog(
            "CatalogCombinedCollection",
            template: ["type": "Column", "node": ["children": [gallery]]]
        )
        var combinedMixedSlot = try layoutVariantSlot(combinedLayout)
        combinedMixedSlot["offer"] = ["creative": [String: Any](), "catalog_items": [oneImage, twoImages, twoImages]]
        var combinedSingleSlot = try layoutVariantSlot(combinedLayout)
        combinedSingleSlot["offer"] = ["creative": [String: Any](), "catalog_items": [oneImage, noImages]]
        let combinedPlacements = try [
            placement("combined-mixed", slots: [combinedMixedSlot], outerLayout: outer),
            placement("combined-single", slots: [combinedSingleSlot], outerLayout: outer),
            placement("other")
        ]
        // Mixed (2 multi-image items): outer (1) + collection (1) + column (1) + gallery (1) + max images (2) + counter predicates (5) = 11;
        // single-image items only: outer (1) + collection (1) + column (1) + gallery (1) + max image (1) = 5.
        let combinedAtLimit = try decodePlacements(combinedPlacements, expandedLayoutCostLimit: 11)
        XCTAssertEqual(
            combinedAtLimit.plugins?.compactMap { $0.plugin?.id },
            ["combined-mixed", "combined-single", "other"]
        )
        XCTAssertTrue(combinedAtLimit.rejectedPlacements.isEmpty)
        let combinedBelowMixedLimit = try decodePlacements(combinedPlacements, expandedLayoutCostLimit: 10)
        XCTAssertEqual(combinedBelowMixedLimit.plugins?.compactMap { $0.plugin?.id }, ["combined-single", "other"])
        XCTAssertEqual(
            combinedBelowMixedLimit.rejectedPlacements,
            [.expandedLayoutNodes(count: 11, distributions: 1, limit: 10)]
        )
        let combinedBelowSingleLimit = try decodePlacements(
            try [placement("combined-single", slots: [combinedSingleSlot], outerLayout: outer), placement("other")],
            expandedLayoutCostLimit: 4
        )
        XCTAssertEqual(combinedBelowSingleLimit.plugins?.compactMap { $0.plugin?.id }, ["other"])
        XCTAssertEqual(
            combinedBelowSingleLimit.rejectedPlacements,
            [.expandedLayoutNodes(count: 5, distributions: 1, limit: 4)]
        )

        // Stacked: charges counter predicates once per catalog item that has more than one image.
        let stackedLayout = catalog(
            "CatalogStackedCollection",
            template: ["type": "Column", "node": ["children": [gallery]]]
        )
        var stackedMixedSlot = try layoutVariantSlot(stackedLayout)
        stackedMixedSlot["offer"] = ["creative": [String: Any](), "catalog_items": [twoImages, oneImage, twoImages]]
        var stackedSingleSlot = try layoutVariantSlot(stackedLayout)
        stackedSingleSlot["offer"] = ["creative": [String: Any](), "catalog_items": [oneImage, noImages]]
        let stackedPlacements = try [
            placement("stacked-mixed", slots: [stackedMixedSlot], outerLayout: outer),
            placement("stacked-single", slots: [stackedSingleSlot], outerLayout: outer),
            placement("other")
        ]
        // Mixed (3 items, 2 multi-image): outer (1) + collection (1) + 3 * (column + gallery) (6) + images (2 + 1 + 2 = 5) + 2 * 5 predicates (10) = 23;
        // single-image items only (2 items, 0 multi-image): outer (1) + collection (1) + 2 * (column + gallery) (4) + images (1 + 0 = 1) = 7.
        let stackedAtLimit = try decodePlacements(stackedPlacements, expandedLayoutCostLimit: 23)
        XCTAssertEqual(
            stackedAtLimit.plugins?.compactMap { $0.plugin?.id },
            ["stacked-mixed", "stacked-single", "other"]
        )
        XCTAssertTrue(stackedAtLimit.rejectedPlacements.isEmpty)
        let stackedBelowMixedLimit = try decodePlacements(stackedPlacements, expandedLayoutCostLimit: 22)
        XCTAssertEqual(stackedBelowMixedLimit.plugins?.compactMap { $0.plugin?.id }, ["stacked-single", "other"])
        XCTAssertEqual(
            stackedBelowMixedLimit.rejectedPlacements,
            [.expandedLayoutNodes(count: 23, distributions: 1, limit: 22)]
        )
        let stackedBelowSingleLimit = try decodePlacements(
            try [placement("stacked-single", slots: [stackedSingleSlot], outerLayout: outer), placement("other")],
            expandedLayoutCostLimit: 6
        )
        XCTAssertEqual(stackedBelowSingleLimit.plugins?.compactMap { $0.plugin?.id }, ["other"])
        XCTAssertEqual(
            stackedBelowSingleLimit.rejectedPlacements,
            [.expandedLayoutNodes(count: 7, distributions: 1, limit: 6)]
        )
    }

    func test_gallery_counter_transition_skips_inactive_counters() throws {
        let outer = distribution("OneByOneDistribution")
        let twoImages: [String: Any] = ["images": ["front": [String: Any](), "side": [String: Any]()]]
        let dotsGallery = counterTransitionGallery(predicateCount: 5, indicatorType: "dots")
        let hiddenIndicatorsGallery = counterTransitionGallery(predicateCount: 5, showIndicators: false)
        let omittedIndicatorsGallery = counterTransitionGallery(predicateCount: 5, showIndicators: nil)
        let nonCounterTransitionGallery = counterTransitionGallery(
            predicateCount: 5,
            transitionValue: ["own": ["container": ["opacity": 0.5]]]
        )

        var dotsSlot = try layoutVariantSlot(dotsGallery)
        dotsSlot["offer"] = ["creative": [String: Any](), "catalog_items": [twoImages]]
        var hiddenSlot = try layoutVariantSlot(hiddenIndicatorsGallery)
        hiddenSlot["offer"] = ["creative": [String: Any](), "catalog_items": [twoImages]]
        var omittedSlot = try layoutVariantSlot(omittedIndicatorsGallery)
        omittedSlot["offer"] = ["creative": [String: Any](), "catalog_items": [twoImages]]
        var nonCounterSlot = try layoutVariantSlot(nonCounterTransitionGallery)
        nonCounterSlot["offer"] = ["creative": [String: Any](), "catalog_items": [twoImages]]

        let placements = try [
            placement("dots", slots: [dotsSlot], outerLayout: outer),
            placement("hidden", slots: [hiddenSlot], outerLayout: outer),
            placement("omitted", slots: [omittedSlot], outerLayout: outer),
            placement("non-counter-style", slots: [nonCounterSlot], outerLayout: outer),
            placement("other")
        ]
        // Inactive counters charge only outer (1) + gallery (1) + max images (2) = 4, with no transition predicates.
        let atLimit = try decodePlacements(placements, expandedLayoutCostLimit: 4)
        XCTAssertEqual(
            atLimit.plugins?.compactMap { $0.plugin?.id },
            ["dots", "hidden", "omitted", "non-counter-style", "other"]
        )
        XCTAssertTrue(atLimit.rejectedPlacements.isEmpty)

        let belowLimit = try decodePlacements(placements, expandedLayoutCostLimit: 3)
        let rejection = SelectDecodeLimits.Exceeded.expandedLayoutNodes(count: 4, distributions: 1, limit: 3)
        XCTAssertEqual(belowLimit.plugins?.compactMap { $0.plugin?.id }, ["other"])
        XCTAssertEqual(belowLimit.rejectedPlacements, Array(repeating: rejection, count: 4))
    }

    private func counterTransitionGallery(
        predicateCount: Int,
        indicatorType: String = "counter",
        showIndicators: Bool? = true,
        transitionValue: [String: Any] = ["counterIndicator": ["container": ["opacity": 0.5]]]
    ) -> [String: Any] {
        let placeholderPredicate: [String: Any] = [
            "type": "Placeholder",
            "predicate": [
                "type": "TextValue",
                "content": ["condition": "is", "input": "%^DATA.creativeCopy.title^%", "value": "Example"]
            ]
        ]
        var node: [String: Any] = [
            "indicatorType": indicatorType,
            "styles": [
                "conditionalTransitions": [
                    "duration": 0,
                    "value": transitionValue,
                    "predicates": Array(repeating: placeholderPredicate, count: predicateCount)
                ]
            ]
        ]
        if let showIndicators {
            node["showIndicators"] = showIndicators
        }
        return ["type": "CatalogImageGallery", "node": node]
    }

    // MARK: - Fixtures

    private struct OuterLayoutDecodeFixture: Decodable {
        let layout: OuterLayoutSchemaNetworkModel?

        enum CodingKeys: String, CodingKey {
            case outerLayoutSchema = "outer_layout_schema"
            case slotLayoutCost
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let schema = try container.decode(String.self, forKey: .outerLayoutSchema)
            let slotLayoutCost = try container.decode(Int.self, forKey: .slotLayoutCost)
            layout = try SelectSchemaParsing.decodeOuterLayoutSchema(schema, slotLayoutCost: slotLayoutCost)?.schema
        }
    }

    private func decodePlacements(
        _ plugins: [[String: Any]],
        placementCountLimit: Int? = nil,
        expandedLayoutCostLimit: Int? = nil,
        responseExpandedLayoutCostLimit: Int? = nil,
        nodeLimit: Int? = nil,
        dropdownOptionWorkLimit: Int? = nil,
        responseDropdownOptionWorkLimit: Int? = nil,
        layoutSchemaByteLimit: Int? = nil,
        responseLayoutSchemaByteLimit: Int? = nil,
        singleLayoutSchemaByteLimit: Int? = nil,
        responseImageKeyLookupWorkLimit: Int? = nil
    ) throws -> SelectResponse {
        let decoder = JSONDecoder()
        if let placementCountLimit {
            let key = try XCTUnwrap(SelectDecodeLimits.placementCountKey)
            decoder.userInfo[key] = placementCountLimit
        }
        if let expandedLayoutCostLimit {
            let key = try XCTUnwrap(SelectDecodeLimits.expandedLayoutCostKey)
            decoder.userInfo[key] = expandedLayoutCostLimit
        }
        if let responseExpandedLayoutCostLimit {
            let key = try XCTUnwrap(SelectDecodeLimits.responseExpandedLayoutCostKey)
            decoder.userInfo[key] = responseExpandedLayoutCostLimit
        }
        if let nodeLimit {
            decoder.userInfo[try XCTUnwrap(SelectDecodeLimits.expandedLayoutNodeLimitKey)] = nodeLimit
        }
        if let dropdownOptionWorkLimit {
            let key = try XCTUnwrap(SelectDecodeLimits.dropdownOptionWorkKey)
            decoder.userInfo[key] = dropdownOptionWorkLimit
        }
        if let responseDropdownOptionWorkLimit {
            let key = try XCTUnwrap(SelectDecodeLimits.responseDropdownOptionWorkKey)
            decoder.userInfo[key] = responseDropdownOptionWorkLimit
        }
        if let layoutSchemaByteLimit {
            let key = try XCTUnwrap(SelectDecodeLimits.layoutSchemaBytesKey)
            decoder.userInfo[key] = layoutSchemaByteLimit
        }
        if let responseLayoutSchemaByteLimit {
            let key = try XCTUnwrap(SelectDecodeLimits.responseLayoutSchemaBytesKey)
            decoder.userInfo[key] = responseLayoutSchemaByteLimit
        }
        if let singleLayoutSchemaByteLimit {
            let key = try XCTUnwrap(SelectDecodeLimits.singleLayoutSchemaBytesKey)
            decoder.userInfo[key] = singleLayoutSchemaByteLimit
        }
        if let responseImageKeyLookupWorkLimit {
            let key = try XCTUnwrap(SelectDecodeLimits.responseImageKeyLookupWorkKey)
            decoder.userInfo[key] = responseImageKeyLookupWorkLimit
        }
        let json: [String: Any] = [
            "session_id": "session-fixture",
            "session_token": ["token": "fixture", "expires_at": 0],
            "event_data": ["entity-fixture": ["token": "event-fixture"]],
            "plugins": plugins
        ]
        return try decoder.decode(SelectResponse.self, from: JSONSerialization.data(withJSONObject: json))
    }

    func test_caps_placement_count_per_response_and_stops_decoding_past_limit() throws {
        let valid = try [placement("first"), placement("second"), placement("third")]
        let atLimit = try decodePlacements(valid, placementCountLimit: 3)
        XCTAssertEqual(atLimit.plugins?.compactMap { $0.plugin?.id }, ["first", "second", "third"])
        XCTAssertTrue(atLimit.rejectedPlacements.isEmpty)

        // A malformed fourth element proves decoding stops at the cap rather than decoding and discarding.
        let malformed: [String: Any] = ["plugin": ["id": 123]]
        let overLimit = try decodePlacements(valid + [malformed, malformed], placementCountLimit: 3)
        XCTAssertEqual(overLimit.plugins?.compactMap { $0.plugin?.id }, ["first", "second", "third"])
        XCTAssertEqual(overLimit.rejectedPlacements, [.placements(limit: 3, omittedCount: 2)])
        XCTAssertEqual(
            overLimit.rejectedPlacements.first?.description,
            "more than 3 placements in a response (2 trailing placements omitted)"
        )

        // Rejected placements count toward the cap so an attacker cannot force unbounded decode attempts.
        let oversizedSlots = Array(repeating: [String: Any](), count: SelectDecodeLimits.maxSlotCount + 1)
        let rejectedThenValid = try [
            placement("over-1", slots: oversizedSlots),
            placement("over-2", slots: oversizedSlots),
            placement("third")
        ]
        let cappedRejected = try decodePlacements(rejectedThenValid, placementCountLimit: 2)
        XCTAssertEqual(cappedRejected.plugins?.count, 0)
        XCTAssertEqual(cappedRejected.rejectedPlacements, [.slots, .slots, .placements(limit: 2, omittedCount: 1)])
    }

    func test_reportRejectedPlacements_counts_omitted_tail_and_handles_unknown_tail_count() throws {
        let oversizedSlots = Array(repeating: [String: Any](), count: SelectDecodeLimits.maxSlotCount + 1)
        let rejected = try (0..<5).map { try placement("over-\($0)", slots: oversizedSlots) }
        let valid = try (0..<15).map { try placement("valid-\($0)") }
        let response = try decodePlacements(rejected + valid)

        var diagnostics: [RoktEventRequest] = []
        let processor = MockEventProcessor { event in
            if event.eventType == .SignalSdkDiagnostic { diagnostics.append(event) }
        }
        RoktUX().reportRejectedPlacements(response, processor: processor)

        XCTAssertEqual(diagnostics.count, 5)
        let traces = diagnostics.compactMap { event in
            event.eventData.first { $0.name == kErrorStackTrace }?.value
        }
        XCTAssertEqual(
            Array(traces.dropLast()),
            Array(repeating: "Skipped oversized placement: more than 128 slots", count: 4)
        )
        XCTAssertEqual(
            traces.last,
            "Skipped 5 additional oversized placements (9 total)"
        )

        // When a decoder cannot supply an array count, describe the tail separately without an exact total.
        var unknownTailDiagnostics: [RoktEventRequest] = []
        let unknownTailProcessor = MockEventProcessor { event in
            if event.eventType == .SignalSdkDiagnostic { unknownTailDiagnostics.append(event) }
        }
        let unknownTailRejections: [SelectDecodeLimits.Exceeded] =
            Array(repeating: .slots, count: 5) + [.placements(limit: 16, omittedCount: nil)]
        RoktUX().reportRejectedPlacements(
            unknownTailRejections,
            sessionId: "session-fixture",
            processor: unknownTailProcessor
        )

        XCTAssertEqual(unknownTailDiagnostics.count, 5)
        let unknownTailTraces = unknownTailDiagnostics.compactMap { event in
            event.eventData.first { $0.name == kErrorStackTrace }?.value
        }
        XCTAssertEqual(
            unknownTailTraces.last,
            "Skipped 1 additional oversized placement plus trailing placements past the 16-placement limit"
        )
    }

    func test_enforces_response_wide_expanded_layout_cost_budget_across_placements() throws {
        let costFour = column(childCount: 3)
        let costFive = column(childCount: 4)
        let first = try placement("first", outerLayout: costFour)
        let second = try placement("second", outerLayout: costFour)
        let third = try placement("third", outerLayout: costFour)

        let atLimit = try decodePlacements([first, second], responseExpandedLayoutCostLimit: 8)
        XCTAssertEqual(atLimit.plugins?.compactMap { $0.plugin?.id }, ["first", "second"])
        XCTAssertTrue(atLimit.rejectedPlacements.isEmpty)

        let overLimit = try decodePlacements([first, second, third], responseExpandedLayoutCostLimit: 8)
        XCTAssertEqual(overLimit.plugins?.compactMap { $0.plugin?.id }, ["first", "second"])
        XCTAssertEqual(overLimit.rejectedPlacements, [.responseExpandedLayoutNodes(count: 9, limit: 8)])
        XCTAssertEqual(
            overLimit.rejectedPlacements.first?.description,
            "at least 9 aggregate expanded layout units across response, above 8"
        )

        // A rejected placement does not consume the remaining response budget for a smaller later placement.
        let tooBigForRemaining = try placement("too-big", outerLayout: costFive)
        let recovery = try decodePlacements(
            [first, tooBigForRemaining, second],
            responseExpandedLayoutCostLimit: 8
        )
        XCTAssertEqual(recovery.plugins?.compactMap { $0.plugin?.id }, ["first", "second"])
        XCTAssertEqual(recovery.rejectedPlacements, [.responseExpandedLayoutNodes(count: 9, limit: 8)])

        // A placement without an outer layout has zero finalized expanded cost and must not be dropped
        // when earlier placements exhaust the response remainder, while keeping its per-placement slot cap.
        let basicTextSlot: [String: Any] = [
            "layout_variant": [
                "layout_variant_schema": #"{"type":"BasicText","node":{"value":"Details"}}"#
            ]
        ]
        let noOuterPlacement: [String: Any] = [
            "plugin": [
                "id": "no-outer",
                "config": [
                    "slots": [basicTextSlot]
                ]
            ]
        ]
        let retained = try decodePlacements(
            [first, second, noOuterPlacement],
            responseExpandedLayoutCostLimit: 8
        )
        XCTAssertEqual(retained.plugins?.compactMap { $0.plugin?.id }, ["first", "second", "no-outer"])
        XCTAssertTrue(retained.rejectedPlacements.isEmpty)
        XCTAssertEqual(
            retained.getPageModel(useDiagnosticEvents: false)?.layoutPlugins?.map(\.pluginId),
            ["first", "second", "no-outer"]
        )

        let oversizedNoOuterSlot = try layoutVariantSlot(costFive)
        let oversizedNoOuter: [String: Any] = [
            "plugin": [
                "id": "oversized-no-outer",
                "config": [
                    "slots": [oversizedNoOuterSlot]
                ]
            ]
        ]
        let perPlacementRejected = try decodePlacements(
            [first, oversizedNoOuter],
            expandedLayoutCostLimit: 4,
            responseExpandedLayoutCostLimit: 4
        )
        XCTAssertEqual(perPlacementRejected.plugins?.compactMap { $0.plugin?.id }, ["first"])
        XCTAssertEqual(
            perPlacementRejected.rejectedPlacements,
            [.expandedLayoutNodes(count: 5, distributions: 0, limit: 4)]
        )
    }

    func test_enforces_response_wide_dropdown_option_work_budget_across_placements() throws {
        let dropdown: [String: Any] = ["type": "CatalogDropdown", "node": [String: Any]()]
        let outer = distribution("OneByOneDistribution")
        var slot = try layoutVariantSlot(dropdown)
        slot["offer"] = [
            "creative": [String: Any](),
            "catalog_items": [["instance_guid": "item-1"]],
            "catalog_item_group": [
                "catalog_item_ids": ["item-1"],
                "attributes": [[
                    "options": [
                        ["label": "Small", "catalog_item_ids": ["item-1"]],
                        ["label": "Large", "catalog_item_ids": ["item-1"]]
                    ]
                ]]
            ]
        ]
        let first = try placement("first", slots: [slot], outerLayout: outer)
        let second = try placement("second", slots: [slot], outerLayout: outer)
        let third = try placement("third", slots: [slot], outerLayout: outer)

        let probe = try decodePlacements([first])
        let perPlacementWork = try XCTUnwrap(probe.plugins?.first?.plugin?.config?.dropdownOptionWork)
        XCTAssertGreaterThan(perPlacementWork, 0)

        let limit = perPlacementWork * 2
        let overLimit = try decodePlacements(
            [first, second, third],
            responseDropdownOptionWorkLimit: limit
        )
        XCTAssertEqual(overLimit.plugins?.compactMap { $0.plugin?.id }, ["first", "second"])
        XCTAssertEqual(
            overLimit.rejectedPlacements,
            [.responseDropdownOptionWork(count: perPlacementWork * 3, limit: limit)]
        )
        XCTAssertEqual(
            overLimit.rejectedPlacements.first?.description,
            "at least \(perPlacementWork * 3) aggregate dropdown option work units across response, above \(limit)"
        )
    }

    func test_enforces_response_wide_layout_schema_byte_budget_across_placements() throws {
        let slotSchema = #"{"type":"BasicText","node":{"value":"Details"}}"#
        let slot: [String: Any] = ["layout_variant": ["layout_variant_schema": slotSchema]]
        let first = try placement("first", slots: [slot])
        let second = try placement("second", slots: [slot])
        let third = try placement("third", slots: [slot])
        let config = try XCTUnwrap((first["plugin"] as? [String: Any])?["config"] as? [String: Any])
        let outerSchema = try XCTUnwrap(config["outer_layout_schema"] as? String)
        let perPlacementBytes = slotSchema.utf8.count + outerSchema.utf8.count
        let limit = perPlacementBytes * 2

        let overLimit = try decodePlacements(
            [first, second, third],
            responseLayoutSchemaByteLimit: limit
        )
        XCTAssertEqual(overLimit.plugins?.compactMap { $0.plugin?.id }, ["first", "second"])
        XCTAssertEqual(overLimit.rejectedPlacements, [.responseLayoutSchemaBytes(limit: limit)])
        XCTAssertEqual(
            overLimit.rejectedPlacements.first?.description,
            "aggregate layout schema JSON over \(limit) bytes across response"
        )
    }

    func test_enforces_response_wide_image_key_lookup_work_budget_across_placements() throws {
        let dataImage: [String: Any] = ["type": "DataImage", "node": ["imageKey": "k1|k2|k3|k4"]]
        let template: [String: Any] = ["type": "Row", "node": ["children": [dataImage]]]
        var slot = try layoutVariantSlot(catalog("CatalogCombinedCollection", template: template))
        slot["offer"] = [
            "creative": [String: Any](),
            "catalog_items": [["images": ["other": [String: Any]()]]]
        ]
        let first = try placement("first", slots: [slot])
        let second = try placement("second", slots: [slot])
        let third = try placement("third", slots: [slot])

        // Each placement performs 4 DataImage key lookups (4 alternatives x 1 catalog item).
        let overLimit = try decodePlacements(
            [first, second, third],
            responseImageKeyLookupWorkLimit: 8
        )
        XCTAssertEqual(overLimit.plugins?.compactMap { $0.plugin?.id }, ["first", "second"])
        XCTAssertEqual(overLimit.rejectedPlacements, [.responseImageKeyLookupWork(limit: 8)])
        XCTAssertEqual(
            overLimit.rejectedPlacements.first?.description,
            "aggregate data image key lookups over 8 across response"
        )
    }

    func test_rejected_placement_retains_response_layout_schema_byte_charges() throws {
        let slotSchema = #"{"type":"BasicText","node":{"value":"Details"}}"#
        let schemaSlot: [String: Any] = ["layout_variant": ["layout_variant_schema": slotSchema]]
        let trailingSlots = Array(repeating: [String: Any](), count: SelectDecodeLimits.maxSlotCount)
        let failingFirst = try placement("failing-first", slots: [schemaSlot] + trailingSlots)
        let validSecond = try placement("valid-second", slots: [schemaSlot])

        let config = try XCTUnwrap((validSecond["plugin"] as? [String: Any])?["config"] as? [String: Any])
        let outerSchema = try XCTUnwrap(config["outer_layout_schema"] as? String)
        let perPlacementBytes = slotSchema.utf8.count + outerSchema.utf8.count
        let limit = perPlacementBytes + perPlacementBytes/2

        let decoded = try decodePlacements(
            [failingFirst, validSecond],
            responseLayoutSchemaByteLimit: limit
        )
        XCTAssertEqual(decoded.plugins?.count, 0)
        XCTAssertEqual(decoded.rejectedPlacements, [.slots, .responseLayoutSchemaBytes(limit: limit)])
    }

    func test_rejected_placement_retains_response_image_key_lookup_charges() throws {
        let dataImage: [String: Any] = ["type": "DataImage", "node": ["imageKey": "k1|k2|k3|k4"]]
        let template: [String: Any] = ["type": "Row", "node": ["children": [dataImage]]]
        var lookupSlot = try layoutVariantSlot(catalog("CatalogCombinedCollection", template: template))
        lookupSlot["offer"] = [
            "creative": [String: Any](),
            "catalog_items": [["images": ["other": [String: Any]()]]]
        ]
        let trailingSlots = Array(repeating: [String: Any](), count: SelectDecodeLimits.maxSlotCount)
        let failingFirst = try placement("failing-first", slots: [lookupSlot] + trailingSlots)
        let validSecond = try placement("valid-second", slots: [lookupSlot])

        // First placement performs 4 lookups before failing on the 129th slot;
        // remaining budget of 2 is not enough for the second placement's 4 lookups.
        let decoded = try decodePlacements(
            [failingFirst, validSecond],
            responseImageKeyLookupWorkLimit: 6
        )
        XCTAssertEqual(decoded.plugins?.count, 0)
        XCTAssertEqual(decoded.rejectedPlacements, [.slots, .responseImageKeyLookupWork(limit: 6)])
    }

    func test_rejects_only_placements_with_placeholder_value_over_max_length() throws {
        let maxValue = String(repeating: "a", count: SelectDecodeLimits.maxPlaceholderValueLength)
        let oversized = maxValue + "b"
        // Two-byte UTF-8 character: 32,769 chars fit in UTF-16/Character counts but exceed 65,536 UTF-8 bytes.
        let halfLimit = SelectDecodeLimits.maxPlaceholderValueLength/2
        let oversizedMultibyte = String(repeating: "é", count: halfLimit + 1)

        func offerPlacement(_ id: String, offer: [String: Any]) throws -> [String: Any] {
            try placement(id, slots: [["offer": offer]])
        }

        if #available(iOS 15, *) {
            XCTAssertEqual(SelectDecodeLimits.maxImageDataURIPayloadBytes, Base64Image.maxBase64PayloadBytes)
        }
        let inlineImageDataURI = "data:image/png;base64," + String(
            repeating: "A",
            count: SelectDecodeLimits.maxImageDataURIPayloadBytes
        )
        let whitespacePrefixedDataURI = "  \nDATA:IMAGE/png;charset=utf-8;base64,\n" + String(
            repeating: "B",
            count: SelectDecodeLimits.maxImageDataURIPayloadBytes
        ) + "  \n"
        let oversizedImageDataURI = "data:image/png;base64," + String(
            repeating: "A",
            count: SelectDecodeLimits.maxImageDataURIPayloadBytes + 1
        )
        let malformedImageDataURI = "data:image/png;base64" + maxValue
        let trailingParamBase64URI = "data:image/png;base64;extra=1," + maxValue
        let newlinePushedOverLimitURI = "data:image/svg+xml,\n" + String(
            repeating: "A",
            count: SelectDecodeLimits.maxImageDataURIPayloadBytes
        )
        let prependBeforeCommaURI = "data:image/svg+xml\u{0600}," + maxValue
        let prependBeforeBase64URI = "data:image/png\u{0600};base64," + maxValue
        let prependTrailingParamBase64URI = "data:image/png\u{0600};base64;extra=1," + maxValue
        let emptySubtypeCombiningSemicolonURI = "data:image/;\u{0301}utf8," + maxValue
        let oversizedNonImageDataURI = "data:text/plain," + maxValue

        let validPlacements = try [
            offerPlacement("creative-max", offer: [
                "creative": [
                    "copy": ["title": maxValue],
                    "images": [
                        "hero": ["light": maxValue, "dark": maxValue],
                        "inline": ["light": inlineImageDataURI, "dark": whitespacePrefixedDataURI],
                        "prepend": ["light": prependBeforeCommaURI, "dark": prependBeforeBase64URI]
                    ],
                    "links": ["cta": ["title": maxValue]],
                    "response_options_map": ["yes": ["short_label": maxValue, "is_positive": true]]
                ]
            ]),
            offerPlacement("catalog-max", offer: [
                "catalog_items": [[
                    "title": maxValue,
                    "copy": ["subtitle": maxValue],
                    "images": ["hero": ["light": maxValue, "dark": inlineImageDataURI]]
                ]]
            ]),
            offerPlacement("transaction-max", offer: [
                "transaction_data": [
                    "metadata": ["note": maxValue],
                    "shipping_address": ["address1": maxValue]
                ]
            ])
        ]
        let accepted = try decodePlacements(validPlacements)
        XCTAssertTrue(accepted.rejectedPlacements.isEmpty)
        XCTAssertEqual(accepted.plugins?.compactMap { $0.plugin?.id }, ["creative-max", "catalog-max", "transaction-max"])
        let acceptedInline = accepted.plugins?.first?.plugin?.config?.slots.first?.offer?.creative?.images?["inline"]
        XCTAssertEqual(acceptedInline?.light, inlineImageDataURI)
        XCTAssertEqual(acceptedInline?.dark, whitespacePrefixedDataURI)
        let acceptedPrepend = accepted.plugins?.first?.plugin?.config?.slots.first?.offer?.creative?.images?["prepend"]
        XCTAssertEqual(acceptedPrepend?.light, prependBeforeCommaURI)
        XCTAssertEqual(acceptedPrepend?.dark, prependBeforeBase64URI)

        let droppedImageURICases: [(String, String)] = [
            ("oversized-payload", oversizedImageDataURI),
            ("malformed-no-comma", malformedImageDataURI),
            ("trailing-param-after-base64", trailingParamBase64URI),
            ("newline-over-limit", newlinePushedOverLimitURI),
            ("prepend-trailing-param-after-base64", prependTrailingParamBase64URI),
            ("empty-subtype-combining-semicolon", emptySubtypeCombiningSemicolonURI)
        ]
        for (name, droppedDarkURI) in droppedImageURICases {
            let decoded = try decodePlacements([
                try offerPlacement(name, offer: [
                    "catalog_items": [[
                        "images": ["hero": ["light": maxValue, "dark": droppedDarkURI]]
                    ]]
                ])
            ])
            XCTAssertTrue(decoded.rejectedPlacements.isEmpty, name)
            let hero = decoded.plugins?.first?.plugin?.config?.slots.first?.offer?.catalogItems?.first?.images?["hero"]
            XCTAssertEqual(hero?.light, maxValue, name)
            XCTAssertNil(hero?.dark, name)
        }

        let rejectedCases: [(String, [String: Any])] = [
            ("creative-copy", ["creative": ["copy": ["title": oversized]]]),
            ("creative-copy-utf8", ["creative": ["copy": ["title": oversizedMultibyte]]]),
            ("creative-image-light", ["creative": ["images": ["hero": ["light": oversized]]]]),
            ("creative-image-dark", ["creative": ["images": ["hero": ["dark": oversized]]]]),
            ("creative-image-light-utf8", ["creative": ["images": ["hero": ["light": oversizedMultibyte]]]]),
            ("creative-image-non-image-data-uri", [
                "creative": ["images": ["hero": ["light": oversizedNonImageDataURI]]]
            ]),
            ("creative-image-excess-leading-whitespace", [
                "creative": ["images": ["hero": [
                    "light": String(repeating: " ", count: SelectDecodeLimits.maxPlaceholderValueLength + 1)
                        + "data:image/png;base64,AA=="
                ]]]
            ]),
            ("creative-link", ["creative": ["links": ["cta": ["title": oversized]]]]),
            ("creative-response", [
                "creative": ["response_options_map": ["yes": ["short_label": oversized, "is_positive": true]]]
            ]),
            ("catalog-title", ["catalog_items": [["title": oversized]]]),
            ("catalog-copy", ["catalog_items": [["copy": ["subtitle": oversized]]]]),
            ("catalog-image-light", ["catalog_items": [["images": ["hero": ["light": oversized]]]]]),
            ("catalog-image-dark", ["catalog_items": [["images": ["hero": ["dark": oversized]]]]]),
            ("transaction-meta", ["transaction_data": ["metadata": ["note": oversized]]]),
            ("transaction-address", ["transaction_data": ["shipping_address": ["address1": oversized]]])
        ]
        for (name, offer) in rejectedCases {
            let decoded = try decodePlacements([try offerPlacement(name, offer: offer), try placement("valid")])
            XCTAssertEqual(decoded.rejectedPlacements, [.placeholderValue], name)
            XCTAssertEqual(decoded.plugins?.compactMap { $0.plugin?.id }, ["valid"], name)
        }
    }

    func test_charges_style_block_arrays_across_catalog_items_and_distributions() throws {
        func styleBlocks(_ count: Int) -> [[String: Any]] {
            Array(repeating: ["default": [String: Any]()], count: count)
        }

        // A single default style block is included in the node's own unit cost; additional blocks charge expanded cost.
        let singleStyledRow: [String: Any] = [
            "type": "Row",
            "node": ["children": [] as [String], "styles": ["elements": ["own": styleBlocks(1)]]]
        ]
        let multiStyledRow: [String: Any] = [
            "type": "Row",
            "node": ["children": [] as [String], "styles": ["elements": ["own": styleBlocks(6)]]]
        ]
        XCTAssertEqual(try variantCost(singleStyledRow), 1)
        XCTAssertEqual(try variantCost(multiStyledRow), 6)

        // Stacked catalog collections multiply template style-block cost by catalog item count,
        // and outer distributions multiply slot style-block cost by the distribution count.
        let stackedTemplate: [String: Any] = [
            "type": "Row",
            "node": [
                "children": [multiStyledRow],
                "styles": ["elements": ["own": styleBlocks(3)]]
            ]
        ]
        let stacked = catalog("CatalogStackedCollection", template: stackedTemplate)
        var slot = try layoutVariantSlot(stacked)
        var offer = catalogOffer(itemCount: 4)
        offer["creative"] = [String: Any]()
        slot["offer"] = offer
        let outer: [String: Any] = [
            "type": "Column",
            "node": ["children": [distribution("OneByOneDistribution"), distribution("OneByOneDistribution")]]
        ]
        // Outer (3) + 2 distributions * (collection (1) + 4 * (template row (1 + 2 extra) + child row (1 + 5 extra)))
        // = 3 + 2 * (1 + 4 * 9) = 77.
        let expected = 77
        let candidate = try placement("progress", slots: [slot], outerLayout: outer)
        try assertPlacementBudget(candidate, expected: expected, distributions: 2)
    }

    func test_charges_multi_element_style_arrays_and_rejects_oversized_unused_slots() throws {
        func styleBlocks(_ count: Int) -> [[String: Any]] {
            Array(repeating: ["default": [String: Any]()], count: count)
        }

        // Single-breakpoint multi-element nodes include one style block per element slot in the node's unit cost.
        let singleBreakpointDropdown: [String: Any] = [
            "type": "CatalogDropdown",
            "node": [
                "styles": [
                    "elements": [
                        "own": styleBlocks(1),
                        "head": styleBlocks(1),
                        "icon": styleBlocks(1),
                        "optionList": styleBlocks(1),
                        "option": styleBlocks(1),
                        "error": styleBlocks(1)
                    ]
                ]
            ]
        ]
        XCTAssertEqual(try variantCost(singleBreakpointDropdown), 1)

        let dropdown: [String: Any] = [
            "type": "CatalogDropdown",
            "node": [
                "styles": [
                    "elements": [
                        "own": styleBlocks(1),
                        "head": styleBlocks(2),
                        "icon": styleBlocks(1),
                        "optionList": styleBlocks(2),
                        "option": styleBlocks(1),
                        "error": styleBlocks(3)
                    ]
                ]
            ]
        ]
        // 1 node + (0 + 1 + 0 + 1 + 0 + 2) extra style blocks = 5, even with no catalog offer or dropdown text.
        XCTAssertEqual(try variantCost(dropdown), 5)

        let singleBreakpointGallery: [String: Any] = [
            "type": "CatalogImageGallery",
            "node": [
                "styles": [
                    "elements": [
                        "own": styleBlocks(1),
                        "mainImage": styleBlocks(1),
                        "controlButton": styleBlocks(1),
                        "indicator": styleBlocks(1),
                        "activeIndicator": styleBlocks(1),
                        "seenIndicator": styleBlocks(1),
                        "progressIndicatorContainer": styleBlocks(1),
                        "counterIndicator": styleBlocks(1)
                    ]
                ]
            ]
        ]
        XCTAssertEqual(try variantCost(singleBreakpointGallery), 1)

        let gallery: [String: Any] = [
            "type": "CatalogImageGallery",
            "node": [
                "styles": [
                    "elements": [
                        "own": styleBlocks(1),
                        "mainImage": styleBlocks(1),
                        "controlButton": styleBlocks(1),
                        "indicator": styleBlocks(2),
                        "activeIndicator": styleBlocks(1),
                        "seenIndicator": styleBlocks(1),
                        "progressIndicatorContainer": styleBlocks(1),
                        "counterIndicator": styleBlocks(2)
                    ]
                ]
            ]
        ]
        // 1 node + (indicator: 1 + counterIndicator: 1) extra style blocks = 3.
        XCTAssertEqual(try variantCost(gallery), 3)

        let singleBreakpointOverlay: [String: Any] = [
            "type": "Overlay",
            "node": [
                "allowBackdropToClose": true,
                "children": [] as [String],
                "styles": [
                    "elements": [
                        "own": styleBlocks(1),
                        "wrapper": styleBlocks(1)
                    ]
                ]
            ]
        ]
        XCTAssertEqual(try variantCost(singleBreakpointOverlay), 1)

        let overlay: [String: Any] = [
            "type": "Overlay",
            "node": [
                "allowBackdropToClose": true,
                "children": [] as [String],
                "styles": [
                    "elements": [
                        "own": styleBlocks(2),
                        "wrapper": styleBlocks(4)
                    ]
                ]
            ]
        ]
        // 1 node + (own: 1 + wrapper: 3) extra style blocks = 5.
        XCTAssertEqual(try variantCost(overlay), 5)

        // An unused slot on a static outer layout still enforces the raw extra style-block budget.
        let oversizedRow: [String: Any] = [
            "type": "Row",
            "node": [
                "children": [] as [String],
                "styles": ["elements": ["own": styleBlocks(SelectDecodeLimits.maxLayoutNodeCount + 2)]]
            ]
        ]
        let unusedOversized = try placement("oversized-unused", slots: [try layoutVariantSlot(oversizedRow)])
        let response = try decodePlacements([unusedOversized, try placement("valid")])
        XCTAssertEqual(response.plugins?.compactMap { $0.plugin?.id }, ["valid"])
        XCTAssertEqual(response.rejectedPlacements, [.layoutStyleBlocks])
        XCTAssertEqual(
            response.rejectedPlacements.first?.description,
            "a layout schema over \(SelectDecodeLimits.maxLayoutStyleBlockCount) extra style blocks"
        )
    }

    func test_allows_responsive_breakpoint_style_blocks_per_slot_and_caps_allowance() throws {
        func styleBlocks(_ count: Int) -> [[String: Any]] {
            Array(repeating: ["default": [String: Any]()], count: count)
        }

        // Two breakpoint thresholds define three breakpoint buckets (allowedPerSlot = 3).
        let breakpoints = ["sm": 320, "md": 768]
        let responsiveOuter: [String: Any] = [
            "type": "Overlay",
            "node": [
                "allowBackdropToClose": true,
                "children": [distribution("OneByOneDistribution"), distribution("OneByOneDistribution")],
                "styles": ["elements": ["own": styleBlocks(3), "wrapper": styleBlocks(3)]]
            ]
        ]
        let responsiveChild: [String: Any] = [
            "type": "Row",
            "node": ["children": [] as [String], "styles": ["elements": ["own": styleBlocks(3)]]]
        ]
        let responsiveTemplate: [String: Any] = [
            "type": "Row",
            "node": ["children": [responsiveChild], "styles": ["elements": ["own": styleBlocks(3)]]]
        ]
        var responsiveSlot = try layoutVariantSlot(catalog("CatalogStackedCollection", template: responsiveTemplate))
        var offer = catalogOffer(itemCount: 4)
        offer["creative"] = [String: Any]()
        responsiveSlot["offer"] = offer
        let responsivePlacement = try placement(
            "progress",
            slots: [responsiveSlot],
            outerLayout: responsiveOuter,
            breakpoints: breakpoints
        )
        // Outer (3) + 2 distributions * (collection (1) + 4 * (template row (1) + child row (1))) = 21.
        try assertPlacementBudget(responsivePlacement, expected: 21, distributions: 2)

        // Style blocks beyond the declared breakpoint allowance are charged per catalog item and distribution.
        let excessChild: [String: Any] = [
            "type": "Row",
            "node": ["children": [] as [String], "styles": ["elements": ["own": styleBlocks(5)]]]
        ]
        let excessTemplate: [String: Any] = [
            "type": "Row",
            "node": ["children": [excessChild], "styles": ["elements": ["own": styleBlocks(3)]]]
        ]
        var excessSlot = try layoutVariantSlot(catalog("CatalogStackedCollection", template: excessTemplate))
        excessSlot["offer"] = offer
        let excessPlacement = try placement(
            "progress",
            slots: [excessSlot],
            outerLayout: responsiveOuter,
            breakpoints: breakpoints
        )
        // Outer (3) + 2 distributions * (collection (1) + 4 * (template row (1) + excess child (1 + 2))) = 37.
        try assertPlacementBudget(excessPlacement, expected: 37, distributions: 2)

        // Adversarial breakpoint dictionaries cap the per-slot allowance at maxIncludedStyleBlocksPerElement (8).
        let manyBreakpoints = Dictionary(uniqueKeysWithValues: (0..<32).map { ("bp\($0)", $0 * 50) })
        let cappedRow: [String: Any] = [
            "type": "Row",
            "node": ["children": [] as [String], "styles": ["elements": ["own": styleBlocks(10)]]]
        ]
        let singleDistOuter: [String: Any] = [
            "type": "Column",
            "node": ["children": [distribution("OneByOneDistribution")]]
        ]
        let cappedPlacement = try placement(
            "progress",
            slots: [try layoutVariantSlot(cappedRow)],
            outerLayout: singleDistOuter,
            breakpoints: manyBreakpoints
        )
        // Outer (2) + 1 distribution * (row (1) + (10 - 8) extra) = 5.
        try assertPlacementBudget(cappedPlacement, expected: 5, distributions: 1)
    }

    func test_charges_style_block_arrays_in_inline_accessibility_and_carousel_card_walkers() throws {
        func styleBlocks(_ count: Int) -> [[String: Any]] {
            Array(repeating: ["default": [String: Any]()], count: count)
        }

        let inlineText: [String: Any] = [
            "type": "BasicText",
            "node": ["value": "Hi", "styles": ["elements": ["own": styleBlocks(3)]]]
        ]
        let inlineContainer: [String: Any] = [
            "type": "InlineContainer",
            "node": [
                "children": [inlineText],
                "styles": ["elements": ["own": styleBlocks(4)]]
            ]
        ]
        // InlineContainer (1 + 3 extra) + inline BasicText (1 + 2 extra) = 7.
        XCTAssertEqual(try variantCost(inlineContainer), 7)

        let accessible: [String: Any] = [
            "type": "AccessibilityGrouped",
            "node": [
                "child": [
                    "type": "Column",
                    "node": [
                        "children": [
                            [
                                "type": "BasicText",
                                "node": ["value": "Hi", "styles": ["elements": ["own": styleBlocks(3)]]]
                            ]
                        ],
                        "styles": ["elements": ["own": styleBlocks(2)]]
                    ]
                ]
            ]
        ]
        // AccessibilityGrouped (1) + Column (1 + 1 extra) + BasicText (1 + 2 extra) = 6.
        XCTAssertEqual(try variantCost(accessible), 6)

        let carouselTemplate: [String: Any] = [
            "type": "Column",
            "node": [
                "children": [
                    [
                        "type": "BasicText",
                        "node": ["value": "Card", "styles": ["elements": ["own": styleBlocks(5)]]]
                    ]
                ],
                "styles": ["elements": ["own": styleBlocks(2)]]
            ]
        ]
        let carousel = catalog("CatalogCarouselCollection", template: carouselTemplate)
        // Collection (1) + (2 items + 1 adaptation) * (Column (1 + 1 extra) + BasicText (1 + 4 extra)) = 1 + 3 * 7 = 22.
        XCTAssertEqual(try variantCost(carousel, itemCount: 2), 22)
    }

    func test_charges_progress_indicator_style_blocks_per_page_and_rejects_overflow() throws {
        func styleBlocks(_ count: Int) -> [[String: Any]] {
            Array(repeating: ["default": [String: Any]()], count: count)
        }

        let smallIndicator: [String: Any] = [
            "type": "ProgressIndicator",
            "node": [
                "indicator": "",
                "startPosition": 1,
                "styles": [
                    "elements": [
                        "own": styleBlocks(1),
                        "indicator": styleBlocks(4),
                        "seenIndicator": styleBlocks(2),
                        "activeIndicator": styleBlocks(1)
                    ]
                ]
            ]
        ]
        let smallOuter: [String: Any] = [
            "type": "Column",
            "node": ["children": [smallIndicator, distribution("OneByOneDistribution")]]
        ]
        let threeSlots = try (0..<3).map { _ in try layoutVariantSlot(column(childCount: 0)) }
        // Outer (3) + indicator extra styles (3 + 1) + 3 slots (3) + 3 pages * (1 + max(3, 1, 0)) = 22.
        let smallPlacement = try placement("progress", slots: threeSlots, outerLayout: smallOuter)
        try assertPlacementBudget(smallPlacement, expected: 22, distributions: 1)

        // Responsive breakpoint-sized indicator arrays incur no extra per-page style charge.
        let breakpoints = ["sm": 320, "md": 768]
        let responsiveIndicator: [String: Any] = [
            "type": "ProgressIndicator",
            "node": [
                "indicator": "",
                "startPosition": 1,
                "styles": [
                    "elements": [
                        "own": styleBlocks(3),
                        "indicator": styleBlocks(3),
                        "seenIndicator": styleBlocks(3),
                        "activeIndicator": styleBlocks(3)
                    ]
                ]
            ]
        ]
        let responsiveOuter: [String: Any] = [
            "type": "Column",
            "node": ["children": [responsiveIndicator, distribution("OneByOneDistribution")]]
        ]
        // Outer (3) + 3 slots (3) + 3 pages * 1 = 9.
        let responsivePlacement = try placement(
            "progress",
            slots: threeSlots,
            outerLayout: responsiveOuter,
            breakpoints: breakpoints
        )
        try assertPlacementBudget(responsivePlacement, expected: 9, distributions: 1)

        // An outer indicator with 3,000 blocks and 128 one-item pages stays under the raw 4,096 cap
        // but exceeds the expanded layout budget once per-page style conversion is charged.
        let oversizedIndicator: [String: Any] = [
            "type": "ProgressIndicator",
            "node": [
                "indicator": "",
                "startPosition": 1,
                "styles": [
                    "elements": [
                        "own": styleBlocks(1),
                        "indicator": styleBlocks(3_000)
                    ]
                ]
            ]
        ]
        let oversizedSeenIndicator: [String: Any] = [
            "type": "ProgressIndicator",
            "node": [
                "indicator": "",
                "startPosition": 1,
                "styles": [
                    "elements": [
                        "own": styleBlocks(1),
                        "indicator": styleBlocks(1),
                        "seenIndicator": styleBlocks(3_000)
                    ]
                ]
            ]
        ]
        let oversizedSlots = try (0..<128).map { _ in try layoutVariantSlot(column(childCount: 0)) }
        let oversizedOuter: [String: Any] = [
            "type": "Column",
            "node": ["children": [oversizedIndicator, distribution("OneByOneDistribution")]]
        ]
        let oversizedSeenOuter: [String: Any] = [
            "type": "Column",
            "node": ["children": [oversizedSeenIndicator, distribution("OneByOneDistribution")]]
        ]
        let response = try decodePlacements([
            try placement("indicator-style-overflow", slots: oversizedSlots, outerLayout: oversizedOuter),
            try placement("seen-indicator-style-overflow", slots: oversizedSlots, outerLayout: oversizedSeenOuter),
            try placement("valid")
        ])
        XCTAssertEqual(response.plugins?.compactMap { $0.plugin?.id }, ["valid"])
        XCTAssertEqual(response.rejectedPlacements, [
            .expandedLayoutNodes(count: 387_130, distributions: 1),
            .expandedLayoutNodes(count: 387_130, distributions: 1)
        ])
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

    private func variantCost(
        _ layout: [String: Any], itemCount: Int? = nil, hasCreative: Bool = true, dropdownOptionCount: Int? = nil
    ) throws -> Int {
        var slot = try layoutVariantSlot(layout)
        if let itemCount {
            var offer = catalogOffer(itemCount: itemCount, dropdownOptionCount: dropdownOptionCount)
            if hasCreative { offer["creative"] = [String: Any]() }
            slot["offer"] = offer
        }
        let decoded = try decoder.decode(SelectSlot.self, from: JSONSerialization.data(withJSONObject: slot))
        return try XCTUnwrap(decoded.layoutVariant?.layoutVariantCost)
    }

    private func decodedAndRenderedColumn(
        _ layout: [String: Any],
        offer: [String: Any]?,
        outerLayout: [String: Any]? = nil
    ) throws -> (Int, [LayoutSchemaViewModel]) {
        var slot = try layoutVariantSlot(layout)
        slot["offer"] = offer
        let outerLayout = outerLayout ?? distribution("OneByOneDistribution")
        let response = try decodePlacements([placement("example", slots: [slot], outerLayout: outerLayout)])
        let decodedSlot = try XCTUnwrap(response.plugins?.first?.plugin?.config?.slots.first)
        let variant = try XCTUnwrap(decodedSlot.layoutVariant)
        let schema = try XCTUnwrap(variant.layoutVariantSchema)
        let plugin = try XCTUnwrap(response.getPageModel(useDiagnosticEvents: false)?.layoutPlugins?.first)
        let renderedOffer = plugin.slots.first?.offer
        let transformer = LayoutTransformer(layoutPlugin: plugin)
        guard case .column(let column) = try transformer.transform(schema, context: .inner(.generic(renderedOffer))) else {
            throw LayoutTransformerError.InvalidMapping()
        }
        return (variant.layoutVariantCost, try XCTUnwrap(column.children))
    }

    private func text(_ type: String, _ value: String) -> [String: Any] {
        ["type": type, "node": ["value": value]]
    }

    private func textLink(children: [[String: Any]], a11yLabel: String? = nil) -> [String: Any] {
        var node: [String: Any] = ["src": "https://example.com/", "open": "externally", "children": children]
        if let a11yLabel { node["a11yLabel"] = a11yLabel }
        return ["type": "StaticLink", "node": node]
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

    private func catalogOffer(itemCount: Int, imageCount: Int = 0, dropdownOptionCount: Int? = nil) -> [String: Any] {
        let images = Dictionary(uniqueKeysWithValues: (0..<imageCount).map { ("image-\($0)", [String: Any]()) })
        var offer: [String: Any] = ["catalog_items": Array(repeating: ["images": images], count: itemCount)]
        if let dropdownOptionCount {
            offer["catalog_item_group"] = catalogGroup(optionCounts: [dropdownOptionCount])
        }
        return offer
    }

    private func catalogGroup(optionCounts: [Int]) -> [String: Any] {
        ["attributes": optionCounts.map { count in
            ["options": (0..<count).map { ["label": "Option \($0 + 1)"] }]
        }]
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
