import Foundation
import DcuiSchema

/// Helpers for decoding the v2 selection-response layout-schema fields, which
/// arrive on the wire as JSON **strings** and are parsed into the renderer's
/// typed schema models. This matches the existing pattern in
/// ``LayoutVariantModel``.
@available(iOS 13, *)
enum SelectSchemaParsing {

    struct DecodedOuterLayout {
        let schema: OuterLayoutSchemaNetworkModel
        let cost: Int
        let dropdownOptionWork: Int
    }

    struct DecodedOuterLayoutDraft {
        let schema: OuterLayoutSchemaNetworkModel
        fileprivate let counter: LayoutNodeCounter?

        var hasLayout: Bool { counter != nil }
        var rendersSlots: Bool { (counter?.distributionCount ?? 0) > 0 }
    }

    struct DecodedSlotLayout {
        let schema: LayoutSchemaModel
        let cost: Int
        let dropdownOptionWork: Int
        let fallbackDropdowns: [FallbackDropdownText]
        let canSetFallbackDropdownOffer: Bool
        let expansion: LayoutExpansion
        let galleryContentItemsScanned: Int
    }

    struct DropdownOfferCost {
        let textBytes: Int
        let workUnits: Int

        static let none = Self(textBytes: 0, workUnits: 0)

        fileprivate func textUnits(authoredBytes: Int) -> Int {
            let bytes = SelectDecodeLimits.expandedCost(authoredBytes, units: textBytes)
            return SelectSchemaParsing.textUnits(bytes: bytes)
        }

        fileprivate func isRankedHigherByText(than other: Self) -> Bool {
            // Adding the same authored bytes preserves this ordering, up to ties at a unit boundary.
            let rank = (textUnits(authoredBytes: 0), textRemainder)
            let otherRank = (other.textUnits(authoredBytes: 0), other.textRemainder)
            return rank > otherRank
        }

        private var textRemainder: Int {
            textBytes == 0 ? -1 : (textBytes - 1) % SelectSchemaParsing.textUnitSize
        }
    }

    struct FallbackDropdownText {
        let authoredBytes: Int
        let usesAttributeLabel: Bool
        let weight: Int

        func addingCost(to total: Int, offer: DropdownOfferCost) -> Int {
            SelectDecodeLimits.expandedCost(total, units: offer.textUnits(authoredBytes: authoredBytes), weight: weight)
        }

        func addingWork(to total: Int, offer: DropdownOfferCost) -> Int {
            SelectDecodeLimits.expandedCost(total, units: offer.workUnits, weight: weight)
        }

        func addingCost(to total: Int, offer: FallbackOfferText) -> Int {
            let cost = offer.cost(authoredBytes: authoredBytes, usesAttributeLabel: usesAttributeLabel, weight: weight)
            return SelectDecodeLimits.expandedCost(total, units: cost)
        }

        func addingWork(to total: Int, offer: FallbackOfferText) -> Int {
            let work = offer.work(weight: weight)
            return SelectDecodeLimits.expandedCost(total, units: work)
        }
    }

    /// Upper bounds for a dropdown whose offer can change after its layout is built.
    struct FallbackOfferText {
        private var offers: [FallbackOfferCosts] = []

        fileprivate init(texts: [DropdownText] = []) {
            if let offer = FallbackOfferCosts(texts: texts) {
                offers.append(offer)
            }
        }

        init?(slots: [SelectSlot]) {
            for slot in slots {
                guard slot.layoutVariant?.canSetFallbackDropdownOffer == true,
                      let offer = slot.offer else { continue }
                let texts = DropdownText.byAttribute(
                    group: offer.catalogItemGroup, itemCount: offer.catalogItems?.count ?? 0
                ).compactMap { $0 }
                if let offerCosts = FallbackOfferCosts(texts: texts) {
                    offers.append(offerCosts)
                }
            }
            guard !offers.isEmpty else { return nil }
        }

        func cost(authoredBytes: Int, usesAttributeLabel: Bool, weight: Int) -> Int {
            offers.reduce(0) { worst, offer in
                max(
                    worst,
                    offer.cost(authoredBytes: authoredBytes, usesAttributeLabel: usesAttributeLabel, weight: weight)
                )
            }
        }

        func work(weight: Int) -> Int {
            offers.reduce(0) { worst, offer in
                max(worst, offer.work(weight: weight))
            }
        }

        func maxSingleCost(usesAttributeLabel: Bool) -> DropdownOfferCost {
            let bestText = offers.reduce(DropdownOfferCost.none) { best, offer in
                let candidate = (usesAttributeLabel ? offer.withLabel : offer.withoutLabel).first ?? .none
                return candidate.isRankedHigherByText(than: best) ? candidate : best
            }
            let bestWork = offers.reduce(0) { max($0, $1.byWork.first ?? 0) }
            return DropdownOfferCost(textBytes: bestText.textBytes, workUnits: bestWork)
        }
    }

    /// A text-bearing node's structural charge covers its first 256 UTF-8 bytes.
    fileprivate static let textUnitSize = 256
    fileprivate static let inlineImageUnitSize = 4_096

    fileprivate static func textUnits(bytes: Int) -> Int {
        max(bytes - 1, 0)/textUnitSize
    }

    static func inlineImageUnits(forDataImageByteCount bytes: Int) -> Int {
        1 + max(bytes - 1, 0)/inlineImageUnitSize
    }

    static func inlineImageUnits(for urlString: String, firstNonWhitespace start: String.Index) -> Int {
        guard SelectDecodeLimits.asciiCaseInsensitivePrefixEnd(
            in: urlString[start...].utf8,
            matching: SelectDecodeLimits.dataImagePrefixUTF8
        ) != nil
        else { return 0 }
        return inlineImageUnits(forDataImageByteCount: urlString.utf8.count)
    }

    static func inlineImageUnits(for urlString: String?) -> Int {
        let whitespace = CharacterSet.whitespacesAndNewlines
        guard let urlString,
              let start = urlString.unicodeScalars.firstIndex(where: { !whitespace.contains($0) })
        else { return 0 }
        return inlineImageUnits(for: urlString, firstNonWhitespace: start)
    }

    static func inlineImageUnits(light: String?, dark: String?) -> Int {
        let lightUnits = inlineImageUnits(for: light)
        if let light, let dark, light == dark {
            return lightUnits
        }
        let darkUnits = inlineImageUnits(for: dark)
        return SelectDecodeLimits.expandedCost(lightUnits, units: darkUnits)
    }

    /// Decodes and validates an outer layout before decoding slot variants so callers know
    /// whether any distribution will render those slots.
    static func decodeOuterLayout(
        _ schema: String?,
        limit: Int = SelectDecodeLimits.maxExpandedLayoutCost
    ) throws -> DecodedOuterLayoutDraft? {
        guard let schema, !schema.isEmpty else { return nil }
        let model = try JSONDecoder().decode(OuterLayoutSchemaNetworkModel.self, from: Data(schema.utf8))
        guard let layout = model.layout else {
            return DecodedOuterLayoutDraft(schema: model, counter: nil)
        }
        let includedStyleBlocksPerElement = SelectDecodeLimits.includedStyleBlocksPerElement(
            breakpointCount: model.breakpoints?.count ?? 0
        )
        var counter = LayoutNodeCounter(
            isOuter: true,
            limit: limit,
            includedStyleBlocksPerElement: includedStyleBlocksPerElement
        )
        try counter.validate(layout)
        return DecodedOuterLayoutDraft(schema: model, counter: counter)
    }

    /// Accounts for the outer layout's own work and each distribution's slot work after slots
    /// have been decoded.
    static func finalizeOuterLayout(
        _ draft: DecodedOuterLayoutDraft,
        slotLayoutCost: Int = 0,
        slots: [SelectSlot] = [],
        slotExpansions: [LayoutExpansion] = [],
        limit: Int = SelectDecodeLimits.maxExpandedLayoutCost,
        dropdownWorkLimit: Int = SelectDecodeLimits.maxDropdownOptionWork
    ) throws -> DecodedOuterLayout {
        guard let counter = draft.counter else {
            return DecodedOuterLayout(schema: draft.schema, cost: 0, dropdownOptionWork: 0)
        }
        let totals = try expandedLayoutTotals(
            outer: counter,
            slotLayoutCost: slotLayoutCost,
            slots: slots,
            slotExpansions: slotExpansions,
            breakpoints: draft.schema.breakpoints,
            limit: limit,
            dropdownWorkLimit: dropdownWorkLimit
        )
        return DecodedOuterLayout(schema: draft.schema, cost: totals.cost, dropdownOptionWork: totals.dropdownOptionWork)
    }

    /// Decodes an outer layout after the caller checks the placement's schema byte budget.
    /// Each distribution renders the placement's slot layouts once.
    static func decodeOuterLayoutSchema(
        _ schema: String?,
        slotLayoutCost: Int = 0,
        slots: [SelectSlot] = [],
        slotExpansions: [LayoutExpansion] = [],
        limit: Int = SelectDecodeLimits.maxExpandedLayoutCost,
        dropdownWorkLimit: Int = SelectDecodeLimits.maxDropdownOptionWork
    ) throws -> DecodedOuterLayout? {
        guard let draft = try decodeOuterLayout(schema, limit: limit) else { return nil }
        return try finalizeOuterLayout(
            draft,
            slotLayoutCost: slotLayoutCost,
            slots: slots,
            slotExpansions: slotExpansions,
            limit: limit,
            dropdownWorkLimit: dropdownWorkLimit
        )
    }

    /// Decodes a size-checked slot schema and calculates its cost for this offer.
    static func decodeLayoutVariantSchema(
        _ schema: String?,
        offer: SelectOffer?,
        limit: Int,
        budget: inout SelectDecodeLimits.SchemaByteBudget,
        checkExpandedLimit: Bool = true,
        breakpointCount: Int = 0
    ) throws -> DecodedSlotLayout? {
        guard let schema, !schema.isEmpty else { return nil }
        let model = try JSONDecoder().decode(LayoutSchemaModel.self, from: Data(schema.utf8))
        let includedStyleBlocksPerElement = SelectDecodeLimits.includedStyleBlocksPerElement(
            breakpointCount: breakpointCount
        )
        var counter = LayoutNodeCounter(
            offer: offer,
            limit: limit,
            checkExpandedLimit: checkExpandedLimit,
            imageKeyLookupLimit: budget.remainingImageKeyLookups,
            placementImageKeyLookupLimit: budget.imageKeyLookupLimit,
            imageKeyLookupExceeded: budget.imageKeyLookupExceeded,
            includedStyleBlocksPerElement: includedStyleBlocksPerElement
        )
        do {
            try counter.validate(model)
        } catch {
            budget.recordImageKeyLookups(counter.imageKeyLookupWork)
            throw error
        }
        try budget.chargeImageKeyLookups(counter.imageKeyLookupWork)
        return DecodedSlotLayout(
            schema: model,
            cost: counter.expandedLayoutCost,
            dropdownOptionWork: counter.dropdownOptionWork,
            fallbackDropdowns: counter.fallbackDropdowns,
            canSetFallbackDropdownOffer: counter.canSetFallbackDropdownOffer,
            expansion: counter.expansion,
            galleryContentItemsScanned: counter.galleryContentItemsScanned
        )
    }

    /// Accounts for the outer layout's own work and each distribution's slot work.
    static func expandedLayoutCost(
        of layout: LayoutSchemaModel,
        slotLayoutCost: Int,
        slots: [SelectSlot] = [],
        limit: Int = SelectDecodeLimits.maxExpandedLayoutCost
    ) throws -> Int {
        var counter = LayoutNodeCounter(isOuter: true, limit: limit)
        try counter.validate(layout)
        return try expandedLayoutTotals(
            outer: counter,
            slotLayoutCost: slotLayoutCost,
            slots: slots,
            slotExpansions: [],
            breakpoints: nil,
            limit: limit,
            dropdownWorkLimit: SelectDecodeLimits.maxDropdownOptionWork
        ).cost
    }

    private static func expandedLayoutTotals(
        outer counter: LayoutNodeCounter,
        slotLayoutCost: Int,
        slots: [SelectSlot],
        slotExpansions: [LayoutExpansion],
        breakpoints: BreakPoint?,
        limit: Int,
        dropdownWorkLimit: Int
    ) throws -> (cost: Int, dropdownOptionWork: Int) {
        let distributions = counter.distributionCount
        let rendersSlots = distributions > 0
        let needsFallback = rendersSlots && (!counter.fallbackDropdowns.isEmpty || slots.contains {
            $0.layoutVariant?.hasFallbackDropdowns == true
        })
        let fallbackOffer = needsFallback ? FallbackOfferText(slots: slots) : nil
        var outerCost = counter.expandedLayoutCost
        var outerWork = counter.dropdownOptionWork
        if let fallbackOffer {
            outerCost = counter.fallbackDropdowns.reduce(outerCost) { $1.addingCost(to: $0, offer: fallbackOffer) }
            outerWork = counter.fallbackDropdowns.reduce(outerWork) { $1.addingWork(to: $0, offer: fallbackOffer) }
        }
        let innerCost = rendersSlots ? slots.reduce(slotLayoutCost) { total, slot in
            let cost = slot.layoutVariant?.cost(fallbackOffer: fallbackOffer) ?? 0
            return SelectDecodeLimits.expandedCost(total, units: cost)
        } : 0
        let innerWork = rendersSlots ? slots.reduce(0) { total, slot in
            let work = slot.layoutVariant?.dropdownOptionWork(fallbackOffer: fallbackOffer) ?? 0
            return SelectDecodeLimits.expandedCost(total, units: work)
        } : 0
        let baseCost = try SelectDecodeLimits.addExpandedCost(
            outerCost, units: innerCost, weight: distributions, distributions: distributions, limit: limit
        )
        let progressCost = progressViews(
            outer: counter.expansion,
            slots: slotExpansions,
            distributions: counter.distributions,
            breakpoints: breakpoints,
            nodeLimit: limit
        )
        let totalCost = try SelectDecodeLimits.addExpandedCost(
            baseCost, units: progressCost, weight: 1, distributions: distributions, limit: limit
        )
        let totalWork = try SelectDecodeLimits.addDropdownOptionWork(
            outerWork, units: innerWork, weight: distributions, distributions: distributions, limit: dropdownWorkLimit
        )
        return (cost: totalCost, dropdownOptionWork: totalWork)
    }

    private static let maxSampledBreakpointTargets = 64
    private static let maxCustomStateAssignments = 64
    private static let maxProgressValidationWork = 250000

    private static func progressViews(
        outer: LayoutExpansion,
        slots: [LayoutExpansion],
        distributions: [LayoutDistribution],
        breakpoints: BreakPoint?,
        nodeLimit: Int
    ) -> Int {
        guard !outer.progressIndicators.isEmpty
            || (!distributions.isEmpty && slots.contains(where: { !$0.progressIndicators.isEmpty }))
        else { return 0 }
        func fallback() -> Int {
            conservativeProgressViews(outer: outer, slots: slots, distributions: distributions, nodeLimit: nodeLimit)
        }
        var budget = ProgressWorkBudget(remaining: maxProgressValidationWork)
        let widths = widthSamples(outer: outer, slots: slots, distributions: distributions, breakpoints: breakpoints)
        let darkModes: [Bool?] = hasDarkModePredicate(outer: outer, slots: slots, distributions: distributions)
            ? [false, true] : [nil]
        guard let customStates = customStateSamples(outer: outer, distributions: distributions, budget: &budget) else {
            return fallback()
        }
        let environments: [(darkMode: Bool?, customState: [String: Int])] = darkModes.flatMap { darkMode in
            customStates.map { (darkMode: darkMode, customState: $0) }
        }
        let positionTotals: [Int] = !distributions.isEmpty && hasNegativePositionPredicate(slots: slots)
            ? [slots.count, 0] : [slots.count]
        let hasBreakpointWidths = distributions.contains { distribution in
            switch distribution.kind {
            case .grouped(let widths), .carousel(let widths): return widths.count > 1
            case .oneByOne: return false
            }
        }
        var thresholds: [Float] = []
        if hasBreakpointWidths, let breakpoints {
            guard budget.consume(breakpoints.count) else { return fallback() }
            thresholds = breakpoints.values.sorted()
        }
        var cachedPageWidths: [Int: Set<Int>] = [:]
        var minMountedWidths: [Int?] = Array(repeating: nil, count: distributions.count)
        var mountedWidthsByEnv: [[Set<Int>]] = []
        mountedWidthsByEnv.reserveCapacity(environments.count)
        var seenActiveSets: Set<[Int]> = []
        var activeIndicesByState: [[[Int]]] = []
        activeIndicesByState.reserveCapacity(environments.count)
        var outerWeightsByState: [[[Int: Int]]] = []
        outerWeightsByState.reserveCapacity(environments.count)
        var hasReachableDistribution = false
        var hasPartialActiveState = false
        for env in environments {
            var mountedWidths: [Set<Int>] = Array(repeating: [], count: distributions.count)
            var envActiveIndices: [[Int]] = []
            envActiveIndices.reserveCapacity(widths.count)
            var envOuterWeights: [[Int: Int]] = []
            envOuterWeights.reserveCapacity(widths.count)
            for (widthIndex, width) in widths.enumerated() {
                guard budget.consume(max(distributions.count, 1) + outer.predicatePool.nodeCount) else {
                    return fallback()
                }
                let state = BranchState(width: width, isDarkMode: env.darkMode, globalCustomState: env.customState)
                var outerCache = PredicatePoolCache(nodeCount: outer.predicatePool.nodeCount)
                var activeIndices: [Int] = []
                for index in distributions.indices {
                    guard let isActive = outerCache.matches(
                        outer.predicatePool,
                        at: distributions[index].predicateNode,
                        state: state,
                        breakpoints: breakpoints,
                        budget: &budget
                    ) else { return fallback() }
                    guard isActive else { continue }
                    activeIndices.append(index)
                    hasReachableDistribution = true
                    switch distributions[index].kind {
                    case .oneByOne:
                        mountedWidths[index].insert(1)
                        minMountedWidths[index] = 1
                    case .grouped(let viewableItems), .carousel(let viewableItems):
                        let cacheKey = index * widths.count + widthIndex
                        let pageWidths: Set<Int>
                        if let cached = cachedPageWidths[cacheKey] {
                            pageWidths = cached
                        } else {
                            let scanCost = max(min(viewableItems.count, thresholds.count + 1), 1)
                            guard budget.consume(scanCost) else { return fallback() }
                            let computed = reachablePageWidths(
                                viewableItems,
                                thresholds: thresholds,
                                slotCount: slots.count,
                                widthSample: width
                            )
                            cachedPageWidths[cacheKey] = computed
                            pageWidths = computed
                        }
                        guard budget.consume(max(pageWidths.count, 1)) else { return fallback() }
                        mountedWidths[index].formUnion(pageWidths)
                        if let minPageWidth = pageWidths.min() {
                            minMountedWidths[index] = minMountedWidths[index].map { min($0, minPageWidth) } ?? minPageWidth
                        }
                    }
                }
                guard let outerWeights = activeIndicatorWeights(
                    outer.progressIndicators,
                    pool: outer.predicatePool,
                    cache: &outerCache,
                    state: state,
                    breakpoints: breakpoints,
                    slotPosition: nil,
                    positionTotalOffers: slots.count,
                    budget: &budget
                ) else { return fallback() }
                envOuterWeights.append(outerWeights)
                envActiveIndices.append(activeIndices)
                if !activeIndices.isEmpty, activeIndices.count < distributions.count {
                    hasPartialActiveState = true
                }
                if activeIndices.count > 1 {
                    seenActiveSets.insert(activeIndices)
                }
            }
            mountedWidthsByEnv.append(mountedWidths)
            activeIndicesByState.append(envActiveIndices)
            outerWeightsByState.append(envOuterWeights)
        }
        var coexistingDistributions: [Set<Int>] = []
        if hasPartialActiveState {
            coexistingDistributions = Array(repeating: [], count: distributions.count)
            for activeSet in seenActiveSets {
                guard budget.consume(activeSet.count * activeSet.count) else { return fallback() }
                for index in activeSet {
                    coexistingDistributions[index].formUnion(activeSet)
                }
            }
        }
        let maxPageByDistribution: [Int] = distributions.indices.map { index in
            guard !slots.isEmpty, let minWidth = minMountedWidths[index] else { return 0 }
            return (slots.count + minWidth - 1)/minWidth - 1
        }
        var largest = 0
        for (envIndex, env) in environments.enumerated() {
            let mountedWidths = mountedWidthsByEnv[envIndex]
            for (widthIndex, width) in widths.enumerated() {
                let state = BranchState(width: width, isDarkMode: env.darkMode, globalCustomState: env.customState)
                let activeIndices = activeIndicesByState[envIndex][widthIndex]
                let activeDistributions = activeIndices.map { index in
                    ActiveDistribution(kind: distributions[index].kind, pageWidths: mountedWidths[index])
                }
                guard let persisted = persistedInactiveBindings(
                    activeIndices: activeIndices,
                    distributions: distributions,
                    coexistingDistributions: coexistingDistributions,
                    maxPageByDistribution: maxPageByDistribution,
                    budget: &budget
                ) else { return fallback() }
                let maxOtherPage: Int?
                if activeIndices.count == 1 {
                    guard budget.consume(max(distributions.count, 1)) else { return fallback() }
                    maxOtherPage = distributions.indices
                        .filter { $0 != activeIndices[0] }
                        .map { maxPageByDistribution[$0] }
                        .max()
                } else {
                    maxOtherPage = nil
                }
                let maxActivePage = activeIndices.map { maxPageByDistribution[$0] }.max() ?? 0
                let outerWeights = outerWeightsByState[envIndex][widthIndex]
                for positionTotal in positionTotals {
                    var slotWeights: [[Int: Int]] = []
                    if !distributions.isEmpty {
                        slotWeights.reserveCapacity(slots.count)
                        for (index, slot) in slots.enumerated() {
                            if slot.progressIndicators.isEmpty {
                                guard budget.consume(1) else { return fallback() }
                                slotWeights.append([:])
                                continue
                            }
                            guard budget.consume(slot.predicatePool.nodeCount) else { return fallback() }
                            var slotCache = PredicatePoolCache(nodeCount: slot.predicatePool.nodeCount)
                            guard let weights = activeIndicatorWeights(
                                slot.progressIndicators,
                                pool: slot.predicatePool,
                                cache: &slotCache,
                                state: state,
                                breakpoints: breakpoints,
                                slotPosition: index,
                                positionTotalOffers: positionTotal,
                                budget: &budget
                            ) else { return fallback() }
                            slotWeights.append(weights)
                        }
                    }
                    guard let views = stateProgressViews(
                        outerWeights: outerWeights,
                        slotWeights: slotWeights,
                        distributions: activeDistributions,
                        hasReachableDistribution: hasReachableDistribution,
                        hasPersistedViewableItemsSupplier: persisted.hasViewableItemsSupplier,
                        persistedMaxPage: persisted.persistedMaxPage,
                        maxActivePage: maxActivePage,
                        maxOtherPage: maxOtherPage,
                        budget: &budget
                    ) else { return fallback() }
                    largest = max(largest, views)
                }
            }
        }
        return largest
    }

    private static func saturatingAdd(_ lhs: Int, _ rhs: Int, cap: Int) -> Int {
        guard lhs < cap, rhs < cap else { return cap }
        let (sum, overflow) = lhs.addingReportingOverflow(rhs)
        return overflow ? cap : min(sum, cap)
    }

    private static func boundedProgressViews(for weights: [Int: Int], maxPages: Int, cap: Int) -> Int {
        var total = 0
        for (startIndex, weight) in weights {
            let pages = max(0, maxPages - startIndex)
            guard pages > 0, weight > 0 else { continue }
            let (product, overflow) = pages.multipliedReportingOverflow(by: weight)
            total = overflow ? cap : saturatingAdd(total, product, cap: cap)
            if total >= cap { return cap }
        }
        return total
    }

    private static func conservativeProgressViews(
        outer: LayoutExpansion,
        slots: [LayoutExpansion],
        distributions: [LayoutDistribution],
        nodeLimit: Int
    ) -> Int {
        let cap = nodeLimit + 1
        var outerWeights: [Int: Int] = [:]
        for indicator in outer.progressIndicators {
            outerWeights[indicator.startIndex, default: 0] = saturatingAdd(
                outerWeights[indicator.startIndex, default: 0],
                indicator.weight,
                cap: cap
            )
        }
        guard !distributions.isEmpty, !slots.isEmpty else {
            return boundedProgressViews(for: outerWeights, maxPages: 1, cap: cap)
        }
        let maxPages = slots.count
        var total = boundedProgressViews(for: outerWeights, maxPages: maxPages, cap: cap)
        guard total < cap else { return cap }
        var maxSlotCost = 0
        var sumSlotCost = 0
        for slot in slots {
            var weights: [Int: Int] = [:]
            for indicator in slot.progressIndicators {
                weights[indicator.startIndex, default: 0] = saturatingAdd(
                    weights[indicator.startIndex, default: 0],
                    indicator.weight,
                    cap: cap
                )
            }
            let cost = boundedProgressViews(for: weights, maxPages: maxPages, cap: cap)
            maxSlotCost = max(maxSlotCost, cost)
            sumSlotCost = saturatingAdd(sumSlotCost, cost, cap: cap)
        }
        for distribution in distributions {
            let cost: Int
            switch distribution.kind {
            case .oneByOne:
                cost = maxSlotCost
            case .grouped, .carousel:
                cost = sumSlotCost
            }
            total = saturatingAdd(total, cost, cap: cap)
            if total >= cap { return cap }
        }
        return total
    }

    private static func persistedInactiveBindings(
        activeIndices: [Int],
        distributions: [LayoutDistribution],
        coexistingDistributions: [Set<Int>],
        maxPageByDistribution: [Int],
        budget: inout ProgressWorkBudget
    ) -> (hasViewableItemsSupplier: Bool, persistedMaxPage: Int?)? {
        guard !activeIndices.isEmpty, activeIndices.count < distributions.count else {
            return (false, nil)
        }
        let activeSet = Set(activeIndices)
        var hasViewableItemsSupplier = false
        var persistedMaxPage: Int?
        var visitedInactive: Set<Int> = []
        for activeIndex in activeIndices {
            guard budget.consume(max(coexistingDistributions[activeIndex].count, 1)) else { return nil }
            for index in coexistingDistributions[activeIndex] where !activeSet.contains(index) {
                guard visitedInactive.insert(index).inserted else { continue }
                let page = maxPageByDistribution[index]
                persistedMaxPage = persistedMaxPage.map { max($0, page) } ?? page
                if distributions[index].kind.writesViewableItems {
                    hasViewableItemsSupplier = true
                }
            }
        }
        return (hasViewableItemsSupplier, persistedMaxPage)
    }

    private static func stateProgressViews(
        outerWeights: [Int: Int],
        slotWeights: [[Int: Int]],
        distributions: [ActiveDistribution],
        hasReachableDistribution: Bool,
        hasPersistedViewableItemsSupplier: Bool,
        persistedMaxPage: Int?,
        maxActivePage: Int,
        maxOtherPage: Int?,
        budget: inout ProgressWorkBudget
    ) -> Int? {
        guard !outerWeights.isEmpty || slotWeights.contains(where: { !$0.isEmpty }) else { return 0 }
        guard !distributions.isEmpty, !slotWeights.isEmpty else {
            let persistedPages = hasReachableDistribution && !slotWeights.isEmpty ? slotWeights.count : 1
            return progressViews(for: outerWeights, maxPages: persistedPages)
        }
        if hasPersistedViewableItemsSupplier {
            guard budget.consume(max(slotWeights.count + distributions.count, 1)) else { return nil }
            let maxPages = slotWeights.count
            let currentPage = max(persistedMaxPage ?? 0, maxActivePage)
            let outerViews = progressViews(for: outerWeights, maxPages: maxPages, currentPage: currentPage)
            let costs = slotWeights.map { progressViews(for: $0, maxPages: maxPages, currentPage: currentPage) }
            let slotViews = distributions.reduce(0) { total, distribution in
                switch distribution.kind {
                case .oneByOne:
                    return total + (costs.max() ?? 0)
                case .grouped:
                    let mounted = distribution.pageWidths.union([1]).reduce(0) {
                        max($0, maxGroupedPageCost(costs, width: $1))
                    }
                    return total + mounted
                case .carousel:
                    return total + costs.reduce(0, +)
                }
            }
            return outerViews + slotViews
        }
        if distributions.count == 1 {
            let distribution = distributions[0]
            switch distribution.kind {
            case .oneByOne:
                guard budget.consume(max(slotWeights.count, 1)) else { return nil }
                if let persistedMaxPage {
                    let maxPages = slotWeights.count
                    let outerViews = progressViews(for: outerWeights, maxPages: maxPages, currentPage: persistedMaxPage)
                    let slotMax = slotWeights.map {
                        progressViews(for: $0, maxPages: maxPages, currentPage: persistedMaxPage)
                    }.max() ?? 0
                    return max(outerViews + slotMax,
                               pagedProgressViews(outerWeights: outerWeights, slotWeights: slotWeights, pageWidths: [1]))
                }
                return pagedProgressViews(outerWeights: outerWeights, slotWeights: slotWeights, pageWidths: [1])
            case .grouped:
                let pageWidths = distribution.pageWidths.union([1])
                guard budget.consume(max(pageWidths.count * slotWeights.count, 1)) else { return nil }
                let ownedViews = pagedProgressViews(outerWeights: outerWeights, slotWeights: slotWeights, pageWidths: pageWidths)
                guard let persistedMaxPage else { return ownedViews }
                let persistedViews = pageWidths.reduce(0) { largest, width in
                    let maxPages = (slotWeights.count + width - 1)/width
                    let outerViews = progressViews(for: outerWeights, maxPages: maxPages, currentPage: persistedMaxPage)
                    let costs = slotWeights.map { progressViews(for: $0, maxPages: maxPages, currentPage: persistedMaxPage) }
                    return max(largest, outerViews + maxGroupedPageCost(costs, width: width))
                }
                return max(ownedViews, persistedViews)
            case .carousel:
                guard budget.consume(max(slotWeights.count, 1)) else { return nil }
                return carouselProgressViews(
                    outerWeights: outerWeights,
                    slotWeights: slotWeights,
                    pageWidths: distribution.pageWidths,
                    initialPage: maxOtherPage ?? 0
                )
            }
        }
        return sharedProgressViews(
            outerWeights: outerWeights,
            slotWeights: slotWeights,
            distributions: distributions,
            persistedMaxPage: persistedMaxPage,
            budget: &budget
        )
    }

    private static func widthSamples(
        outer: LayoutExpansion,
        slots: [LayoutExpansion],
        distributions: [LayoutDistribution],
        breakpoints: BreakPoint?
    ) -> [WidthSample?] {
        guard let breakpoints, !breakpoints.isEmpty else { return [nil] }
        var targetSet: Set<Double> = []
        func collect(_ pool: PredicatePool, from roots: [Int?]) {
            pool.forEachReachablePredicate(from: roots) { predicate in
                if case .breakpoint(let bp) = predicate,
                   let raw = breakpoints[bp.value], raw.isFinite {
                    let target = Double(raw).precised()
                    if target.isFinite { targetSet.insert(target) }
                }
            }
        }
        collect(outer.predicatePool,
                from: distributions.map(\.predicateNode) + outer.progressIndicators.map(\.predicateNode))
        if !distributions.isEmpty {
            for slot in slots {
                collect(slot.predicatePool, from: slot.progressIndicators.map(\.predicateNode))
            }
        }
        guard !targetSet.isEmpty, targetSet.count <= maxSampledBreakpointTargets else { return [nil] }
        let sorted = targetSet.sorted()
        var samples: [WidthSample?] = [.below(sorted[0])]
        for index in sorted.indices {
            samples.append(.exact(sorted[index]))
            if index + 1 < sorted.count {
                samples.append(.between(sorted[index], sorted[index + 1]))
            }
        }
        samples.append(.above(sorted[sorted.count - 1]))
        return samples
    }

    private static func customStateSamples(
        outer: LayoutExpansion,
        distributions: [LayoutDistribution],
        budget: inout ProgressWorkBudget
    ) -> [[String: Int]]? {
        var predicatesByKey: [String: [CustomStatePredicate]] = [:]
        outer.predicatePool.forEachReachablePredicate(
            from: distributions.map(\.predicateNode) + outer.progressIndicators.map(\.predicateNode)
        ) { predicate in
            if case .customState(let customState) = predicate {
                predicatesByKey[customState.key, default: []].append(customState)
            }
        }
        guard !predicatesByKey.isEmpty else { return [[:]] }

        var assignments: [[String: Int]] = [[:]]
        for key in predicatesByKey.keys.sorted() {
            guard let predicates = predicatesByKey[key] else { continue }
            let values = Set(predicates.map { Int($0.value) }).sorted()
            guard let first = values.first, let last = values.last else { continue }
            var candidates: [Int] = []
            if first > Int.min { candidates.append(first - 1) }
            for index in values.indices {
                let value = values[index]
                candidates.append(value)
                if index + 1 < values.count, value + 1 < values[index + 1] {
                    candidates.append(value + 1)
                }
            }
            if last < Int.max { candidates.append(last + 1) }

            func matches(_ value: Int, _ predicate: CustomStatePredicate) -> Bool {
                let target = Int(predicate.value)
                switch predicate.condition {
                case .is: return value == target
                case .isNot: return value != target
                case .isAbove: return value > target
                case .isBelow: return value < target
                }
            }

            var hasUniversal = false
            for candidate in candidates {
                guard budget.consume(max(predicates.count, 1)) else { return nil }
                if predicates.allSatisfy({ matches(candidate, $0) }) {
                    hasUniversal = true
                    break
                }
            }
            if hasUniversal { continue }

            var seenSignatures: Set<[Bool]> = []
            var keySamples: [Int] = []
            for candidate in candidates {
                guard budget.consume(max(predicates.count, 1)) else { return nil }
                let signature = predicates.map { matches(candidate, $0) }
                if seenSignatures.insert(signature).inserted {
                    keySamples.append(candidate)
                }
            }
            guard !keySamples.isEmpty,
                  assignments.count * keySamples.count <= maxCustomStateAssignments
            else { continue }
            assignments = assignments.flatMap { base in
                keySamples.map { sample in
                    var next = base
                    next[key] = sample
                    return next
                }
            }
        }
        return assignments
    }

    private static func hasDarkModePredicate(
        outer: LayoutExpansion,
        slots: [LayoutExpansion],
        distributions: [LayoutDistribution]
    ) -> Bool {
        func isDarkMode(_ predicate: WhenPredicate) -> Bool {
            if case .darkMode = predicate { return true }
            return false
        }
        let outerRoots = distributions.map(\.predicateNode) + outer.progressIndicators.map(\.predicateNode)
        if outer.predicatePool.containsReachablePredicate(from: outerRoots, where: isDarkMode) { return true }
        guard !distributions.isEmpty else { return false }
        return slots.contains { slot in
            slot.predicatePool.containsReachablePredicate(from: slot.progressIndicators.map(\.predicateNode),
                                                          where: isDarkMode)
        }
    }

    private static func hasNegativePositionPredicate(slots: [LayoutExpansion]) -> Bool {
        slots.contains { slot in
            slot.predicatePool.containsReachablePredicate(from: slot.progressIndicators.map(\.predicateNode)) { predicate in
                if case .position(let position) = predicate, let value = Int(position.value), value < 0 {
                    return true
                }
                return false
            }
        }
    }

    private static func activeIndicatorWeights(
        _ indicators: [ProgressIndicatorEntry],
        pool: PredicatePool,
        cache: inout PredicatePoolCache,
        state: BranchState,
        breakpoints: BreakPoint?,
        slotPosition: Int?,
        positionTotalOffers: Int,
        budget: inout ProgressWorkBudget
    ) -> [Int: Int]? {
        guard budget.consume(max(indicators.count, 1)) else { return nil }
        var weights: [Int: Int] = [:]
        for indicator in indicators {
            guard let isActive = cache.matches(
                pool,
                at: indicator.predicateNode,
                state: state,
                breakpoints: breakpoints,
                slotPosition: slotPosition,
                positionTotalOffers: positionTotalOffers,
                budget: &budget
            ) else { return nil }
            if isActive {
                weights[indicator.startIndex] = SelectDecodeLimits.expandedCost(
                    weights[indicator.startIndex, default: 0],
                    units: indicator.weight
                )
            }
        }
        return weights
    }

    private static func progressViews(for weights: [Int: Int], maxPages: Int, currentPage: Int = .max) -> Int {
        weights.reduce(0) { total, indicator in
            guard indicator.key <= currentPage else { return total }
            return SelectDecodeLimits.expandedCost(
                total,
                units: indicator.value,
                weight: max(0, maxPages - indicator.key)
            )
        }
    }

    private static func reachablePageWidths(
        _ widths: [UInt8],
        thresholds: [Float],
        slotCount: Int,
        widthSample: WidthSample? = nil
    ) -> Set<Int> {
        guard !widths.isEmpty else { return [1] }
        var pageWidths: Set<Int> = []
        for index in widths.indices.prefix(thresholds.count + 1) {
            if index > 0, index < widths.count - 1, index < thresholds.count, thresholds[index - 1] == thresholds[index] {
                continue
            }
            if let widthSample {
                if index > 0, !widthSample.canBeAtLeast(thresholds[index - 1]) { continue }
                if index < widths.count - 1, index < thresholds.count, !widthSample.canBeBelow(thresholds[index]) {
                    continue
                }
            }
            pageWidths.insert(max(1, min(Int(widths[index]), slotCount)))
        }
        return pageWidths.isEmpty ? [1] : pageWidths
    }

    private static func carouselProgressViews(
        outerWeights: [Int: Int],
        slotWeights: [[Int: Int]],
        pageWidths: Set<Int>,
        initialPage: Int
    ) -> Int {
        let initialViews = progressViews(for: outerWeights, maxPages: slotWeights.count, currentPage: initialPage)
            + slotWeights.reduce(0) { $0 + progressViews(for: $1, maxPages: slotWeights.count, currentPage: initialPage) }
        let minWidth = pageWidths.min() ?? 1
        let maxPages = (slotWeights.count + minWidth - 1)/minWidth
        let sizedViews = progressViews(for: outerWeights, maxPages: maxPages)
            + slotWeights.reduce(0) { $0 + progressViews(for: $1, maxPages: maxPages) }
        return max(initialViews, sizedViews)
    }

    private static func pagedProgressViews(
        outerWeights: [Int: Int],
        slotWeights: [[Int: Int]],
        pageWidths: Set<Int>
    ) -> Int {
        guard !slotWeights.isEmpty else { return progressViews(for: outerWeights, maxPages: 1) }
        return pageWidths.reduce(0) { largest, width in
            let maxPages = (slotWeights.count + width - 1)/width
            var largestPage = 0
            var page = 0
            for (index, slot) in slotWeights.enumerated() {
                let pageIndex = index/width
                page += progressViews(for: slot, maxPages: maxPages, currentPage: pageIndex)
                if (index + 1).isMultiple(of: width) || index == slotWeights.count - 1 {
                    let outerViews = progressViews(for: outerWeights, maxPages: maxPages, currentPage: pageIndex)
                    largestPage = max(largestPage, outerViews + page)
                    page = 0
                }
            }
            return max(largest, largestPage)
        }
    }

    private static func maxGroupedPageCost(_ costs: [Int], width: Int) -> Int {
        stride(from: 0, to: costs.count, by: width).reduce(0) { maximum, start in
            let end = min(start + width, costs.count)
            return max(maximum, costs[start..<end].reduce(0, +))
        }
    }

    private static func sharedProgressViews(
        outerWeights: [Int: Int],
        slotWeights: [[Int: Int]],
        distributions: [ActiveDistribution],
        persistedMaxPage: Int?,
        budget: inout ProgressWorkBudget
    ) -> Int? {
        let reachableByDistribution: [Set<Int>] = distributions.map { distribution in
            switch distribution.kind {
            case .oneByOne: return [1]
            case .grouped, .carousel: return distribution.pageWidths.union([1])
            }
        }
        let hasViewableItemsSupplier = distributions.contains { $0.kind.writesViewableItems }
        var supplierWidths: Set<Int> = []
        if hasViewableItemsSupplier {
            for (index, distribution) in distributions.enumerated() where distribution.kind.writesViewableItems {
                supplierWidths.formUnion(reachableByDistribution[index])
            }
        } else {
            supplierWidths = [1]
        }

        var supplierWidthsByPages: [Int: [Int]] = [:]
        for width in supplierWidths {
            let maxPages = (slotWeights.count + width - 1)/width
            supplierWidthsByPages[maxPages, default: []].append(width)
        }

        var largest = 0
        for (maxPages, widths) in supplierWidthsByPages {
            let pages: [(page: Int, freeOwner: Bool)]
            if let persistedMaxPage {
                let persistedCap = min(persistedMaxPage, maxPages - 1)
                var candidatePages: [(page: Int, freeOwner: Bool)] = [(persistedCap, true)]
                if persistedCap + 1 < maxPages {
                    candidatePages.append(contentsOf: ((persistedCap + 1)..<maxPages).map { ($0, false) })
                }
                pages = candidatePages
            } else {
                pages = (0..<maxPages).map { ($0, false) }
            }
            for (page, freeOwner) in pages {
                guard budget.consume(max(slotWeights.count, 1)) else { return nil }
                let costs = slotWeights.map { progressViews(for: $0, maxPages: maxPages, currentPage: page) }
                let outerViews = progressViews(for: outerWeights, maxPages: maxPages, currentPage: page)
                let carouselCost = costs.reduce(0, +)
                guard outerViews > 0 || carouselCost > 0 else { continue }
                var freeGroupedCosts = [1: costs.max() ?? 0]
                var ownerGroupedCosts: [Int: Int] = [:]
                for supplierWidth in widths {
                    guard budget.consume(max(distributions.count, 1)) else { return nil }
                    let views = sharedPageProgressViews(
                        outerViews: outerViews, costs: costs, carouselCost: carouselCost,
                        distributions: distributions,
                        reachableByDistribution: reachableByDistribution,
                        supplierWidth: supplierWidth, currentPage: page,
                        hasViewableItemsSupplier: hasViewableItemsSupplier,
                        hasPersistedProgressOwner: freeOwner,
                        freeGroupedCosts: &freeGroupedCosts,
                        ownerGroupedCosts: &ownerGroupedCosts
                    )
                    largest = max(largest, views)
                }
            }
        }
        return largest
    }

    private static func sharedPageProgressViews(
        outerViews: Int,
        costs: [Int],
        carouselCost: Int,
        distributions: [ActiveDistribution],
        reachableByDistribution: [Set<Int>],
        supplierWidth: Int,
        currentPage: Int,
        hasViewableItemsSupplier: Bool,
        hasPersistedProgressOwner: Bool,
        freeGroupedCosts: inout [Int: Int],
        ownerGroupedCosts: inout [Int: Int]
    ) -> Int {
        var totalFree = 0
        var bestOwner: (index: Int, delta: Int)?
        var secondOwner: (index: Int, delta: Int)?
        var bestSupplier: (index: Int, delta: Int)?
        var secondSupplier: (index: Int, delta: Int)?
        var bestSame: Int?

        func record(
            _ candidate: (index: Int, delta: Int),
            first: inout (index: Int, delta: Int)?,
            second: inout (index: Int, delta: Int)?
        ) {
            if let currentFirst = first {
                if candidate.delta > currentFirst.delta {
                    second = currentFirst
                    first = candidate
                } else if let currentSecond = second {
                    if candidate.delta > currentSecond.delta {
                        second = candidate
                    }
                } else {
                    second = candidate
                }
            } else {
                first = candidate
            }
        }

        func freeCost(forWidth width: Int) -> Int {
            if let cached = freeGroupedCosts[width] { return cached }
            let cost = maxGroupedPageCost(costs, width: width)
            freeGroupedCosts[width] = cost
            return cost
        }

        func ownerCost(forWidth width: Int) -> Int? {
            let start = currentPage * width
            guard start < costs.count else { return nil }
            if let cached = ownerGroupedCosts[width] { return cached }
            let end = min(start + width, costs.count)
            let cost = costs[start..<end].reduce(0, +)
            ownerGroupedCosts[width] = cost
            return cost
        }

        for (index, distribution) in distributions.enumerated() {
            let baseWidths = reachableByDistribution[index]
            let free: Int
            let owner: Int?
            let canSupply: Bool
            let supplierFree: Int
            let supplierOwner: Int?
            switch distribution.kind {
            case .oneByOne:
                free = freeCost(forWidth: 1)
                owner = !hasPersistedProgressOwner && currentPage < costs.count ? costs[currentPage] : nil
                canSupply = false
                supplierFree = 0
                supplierOwner = nil
            case .grouped:
                free = baseWidths.reduce(0) { max($0, freeCost(forWidth: $1)) }
                owner = hasPersistedProgressOwner ? nil : baseWidths.compactMap { ownerCost(forWidth: $0) }.max()
                canSupply = baseWidths.contains(supplierWidth)
                supplierFree = canSupply ? freeCost(forWidth: supplierWidth) : 0
                supplierOwner = !hasPersistedProgressOwner && canSupply ? ownerCost(forWidth: supplierWidth) : nil
            case .carousel:
                free = carouselCost
                let minWidth = baseWidths.min() ?? 1
                owner = !hasPersistedProgressOwner && currentPage * minWidth < costs.count ? carouselCost : nil
                canSupply = baseWidths.contains(supplierWidth)
                supplierFree = carouselCost
                supplierOwner = !hasPersistedProgressOwner && canSupply && currentPage * supplierWidth < costs.count
                    ? carouselCost : nil
            }
            totalFree += free
            if let owner {
                record((index, owner - free), first: &bestOwner, second: &secondOwner)
            }
            if hasViewableItemsSupplier, canSupply {
                record((index, supplierFree - free), first: &bestSupplier, second: &secondSupplier)
                if let supplierOwner {
                    let delta = supplierOwner - free
                    bestSame = bestSame.map { max($0, delta) } ?? delta
                }
            }
        }
        let bestDelta: Int?
        if hasPersistedProgressOwner {
            bestDelta = hasViewableItemsSupplier ? bestSupplier?.delta : 0
        } else if hasViewableItemsSupplier {
            var combinedBest = bestSame
            let owners = [bestOwner, secondOwner].compactMap { $0 }
            let suppliers = [bestSupplier, secondSupplier].compactMap { $0 }
            for owner in owners {
                for supplier in suppliers where owner.index != supplier.index {
                    let delta = owner.delta + supplier.delta
                    combinedBest = combinedBest.map { max($0, delta) } ?? delta
                }
            }
            bestDelta = combinedBest
        } else {
            bestDelta = bestOwner?.delta
        }
        guard let bestDelta else { return 0 }
        return outerViews + totalFree + bestDelta
    }

}

struct LayoutExpansion {
    let nodeCount: Int
    fileprivate let progressIndicators: [ProgressIndicatorEntry]
    fileprivate let predicatePool: PredicatePool
}

private struct ProgressWorkBudget {
    var remaining: Int

    mutating func consume(_ cost: Int) -> Bool {
        guard cost >= 0, cost <= remaining else {
            remaining = 0
            return false
        }
        remaining -= cost
        return true
    }
}

private struct PredicatePool {
    private struct Node {
        let parent: Int?
        let predicates: [WhenPredicate]
    }

    private var nodes: [Node] = []

    var nodeCount: Int { nodes.count }

    mutating func append(_ predicates: [WhenPredicate], parent: Int?) -> Int? {
        guard !predicates.isEmpty else { return parent }
        let index = nodes.count
        nodes.append(Node(parent: parent, predicates: predicates))
        return index
    }

    func parent(of index: Int) -> Int? {
        nodes[index].parent
    }

    func predicates(at index: Int) -> [WhenPredicate] {
        nodes[index].predicates
    }

    func forEachReachablePredicate(from roots: [Int?], _ body: (WhenPredicate) -> Void) {
        guard !nodes.isEmpty else { return }
        var visited = Array(repeating: false, count: nodes.count)
        for root in roots {
            var cursor = root
            while let current = cursor, !visited[current] {
                visited[current] = true
                for predicate in nodes[current].predicates {
                    body(predicate)
                }
                cursor = nodes[current].parent
            }
        }
    }

    func containsReachablePredicate(from roots: [Int?], where check: (WhenPredicate) -> Bool) -> Bool {
        guard !nodes.isEmpty else { return false }
        var visited = Array(repeating: false, count: nodes.count)
        for root in roots {
            var cursor = root
            while let current = cursor, !visited[current] {
                visited[current] = true
                if nodes[current].predicates.contains(where: check) {
                    return true
                }
                cursor = nodes[current].parent
            }
        }
        return false
    }
}

private struct PredicatePoolCache {
    private var results: [Bool?]

    init(nodeCount: Int) {
        results = Array(repeating: nil, count: nodeCount)
    }

    mutating func matches(
        _ pool: PredicatePool,
        at node: Int?,
        state: BranchState,
        breakpoints: BreakPoint?,
        slotPosition: Int? = nil,
        positionTotalOffers: Int = 0,
        budget: inout ProgressWorkBudget
    ) -> Bool? {
        guard let node else { return true }
        if let cached = results[node] { return cached }
        var chain: [Int] = []
        var cursor: Int? = node
        var baseMatch = true
        while let current = cursor {
            if let cached = results[current] {
                baseMatch = cached
                break
            }
            chain.append(current)
            cursor = pool.parent(of: current)
        }
        var currentMatch = baseMatch
        for index in chain.reversed() {
            if currentMatch {
                let predicates = pool.predicates(at: index)
                guard budget.consume(max(predicates.count, 1)) else { return nil }
                currentMatch = predicates.allSatisfy {
                    state.matches(
                        $0,
                        breakpoints: breakpoints,
                        slotPosition: slotPosition,
                        positionTotalOffers: positionTotalOffers
                    )
                }
            } else {
                guard budget.consume(1) else { return nil }
            }
            results[index] = currentMatch
        }
        return currentMatch
    }
}

private struct ProgressIndicatorEntry {
    let startIndex: Int
    let weight: Int
    let predicateNode: Int?
}

private enum LayoutDistributionKind {
    case oneByOne
    case grouped([UInt8])
    case carousel([UInt8])

    var writesViewableItems: Bool {
        switch self {
        case .oneByOne: return false
        case .grouped, .carousel: return true
        }
    }
}

private struct ActiveDistribution {
    let kind: LayoutDistributionKind
    let pageWidths: Set<Int>
}

private struct LayoutDistribution {
    let kind: LayoutDistributionKind
    let predicateNode: Int?
}

private enum WidthSample {
    case below(Double)
    case exact(Double)
    case between(Double, Double)
    case above(Double)

    func matches(_ predicate: BreakpointPredicate, target: Double) -> Bool {
        let comparison: ComparisonResult
        switch self {
        case .below:
            comparison = .orderedAscending
        case .exact(let value):
            comparison = value < target ? .orderedAscending : (value > target ? .orderedDescending : .orderedSame)
        case .between(let lower, _):
            comparison = target <= lower ? .orderedDescending : .orderedAscending
        case .above:
            comparison = .orderedDescending
        }
        switch predicate.condition {
        case .is: return comparison == .orderedSame
        case .isNot: return comparison != .orderedSame
        case .isAbove: return comparison == .orderedDescending
        case .isBelow: return comparison == .orderedAscending
        }
    }

    func canBeAtLeast(_ threshold: Float) -> Bool {
        guard threshold.isFinite else { return true }
        let target = Double(threshold).precised()
        guard target.isFinite else { return true }
        switch self {
        case .below(let upper): return target < upper
        case .exact(let value): return target <= value
        case .between(_, let upper): return target < upper
        case .above: return true
        }
    }

    func canBeBelow(_ threshold: Float) -> Bool {
        guard threshold.isFinite else { return true }
        let target = Double(threshold).precised()
        guard target.isFinite else { return true }
        switch self {
        case .below: return true
        case .exact(let value): return target >= value
        case .between(let lower, _): return target > lower
        case .above(let lower): return target > lower
        }
    }
}

private struct BranchState {
    let width: WidthSample?
    let isDarkMode: Bool?
    let globalCustomState: [String: Int]

    func matches(
        _ predicate: WhenPredicate,
        breakpoints: BreakPoint?,
        slotPosition: Int? = nil,
        positionTotalOffers: Int = 0
    ) -> Bool {
        switch predicate {
        case .breakpoint(let breakpointPredicate):
            guard let width,
                  let raw = breakpoints?[breakpointPredicate.value],
                  raw.isFinite
            else { return true }
            let target = Double(raw).precised()
            guard target.isFinite else { return true }
            return width.matches(breakpointPredicate, target: target)
        case .darkMode(let darkModePredicate):
            guard let isDarkMode else { return true }
            switch darkModePredicate.condition {
            case .is: return isDarkMode == darkModePredicate.value
            case .isNot: return isDarkMode != darkModePredicate.value
            }
        case .position(let positionPredicate):
            guard let slotPosition, let value = Int(positionPredicate.value) else { return true }
            let target = value >= 0 ? value : positionTotalOffers + value
            switch positionPredicate.condition {
            case .is: return slotPosition == target
            case .isNot: return slotPosition != target
            case .isAbove: return slotPosition > target
            case .isBelow: return slotPosition < target
            }
        case .customState(let customStatePredicate):
            guard let current = globalCustomState[customStatePredicate.key] else { return true }
            let target = Int(customStatePredicate.value)
            switch customStatePredicate.condition {
            case .is: return current == target
            case .isNot: return current != target
            case .isAbove: return current > target
            case .isBelow: return current < target
            }
        default:
            return true
        }
    }
}

private struct DropdownText {
    let optionWork: Int
    let optionBytes: Int
    let longestOptionBytes: Int
    let attributeLabelBytes: Int

    static func byAttribute(group: SelectCatalogItemGroup?, itemCount: Int) -> [Self?] {
        guard let group, let attributes = group.attributes else { return [] }
        let maxSelectedReferences = attributes.map { attribute in
            attribute.options?.lazy.map { $0.catalogItemIds?.count ?? 0 }.max() ?? 0
        }
        let selectedReferences = maxSelectedReferences.reduce(0) { SelectDecodeLimits.expandedCost($0, units: $1) }
        let baseWork = SelectDecodeLimits.expandedCost(group.catalogItemIds?.count ?? 0, units: itemCount)
        return attributes.enumerated().map { index, attribute in
            // The eligibility scan excludes the dropdown's own selected option.
            let otherReferences = selectedReferences == Int.max
                ? Int.max
                : selectedReferences - maxSelectedReferences[index]
            let eligibilityWork = SelectDecodeLimits.expandedCost(baseWork, units: otherReferences)
            return Self(attribute, eligibilityWork: eligibilityWork)
        }
    }

    private init?(_ attribute: SelectCatalogItemGroupAttribute, eligibilityWork: Int) {
        guard let options = attribute.options, options.count >= 2 else { return nil }
        var optionBytes = 0
        var longestOptionBytes = 0
        var optionWork = SelectDecodeLimits.expandedCost(eligibilityWork, units: options.count)
        for option in options {
            let bytes = option.label?.utf8.count ?? 0
            optionBytes = SelectDecodeLimits.expandedCost(optionBytes, units: bytes)
            longestOptionBytes = max(longestOptionBytes, bytes)
            optionWork = SelectDecodeLimits.expandedCost(optionWork, units: option.catalogItemIds?.count ?? 0)
        }
        self.optionWork = optionWork
        self.optionBytes = optionBytes
        self.longestOptionBytes = longestOptionBytes
        attributeLabelBytes = attribute.label?.utf8.count ?? 0
    }

    func cost(usesAttributeLabel: Bool) -> SelectSchemaParsing.DropdownOfferCost {
        let headBytes = max(longestOptionBytes, usesAttributeLabel ? attributeLabelBytes : 0)
        let bytes = SelectDecodeLimits.expandedCost(optionBytes, units: headBytes)
        return .init(textBytes: bytes, workUnits: optionWork)
    }
}

private struct FallbackOfferCosts {
    let withLabel: [SelectSchemaParsing.DropdownOfferCost]
    let withoutLabel: [SelectSchemaParsing.DropdownOfferCost]
    let byWork: [Int]

    init?(texts: [DropdownText]) {
        guard !texts.isEmpty else { return nil }
        withLabel = texts
            .map { $0.cost(usesAttributeLabel: true) }
            .sorted { $0.isRankedHigherByText(than: $1) }
        withoutLabel = texts
            .map { $0.cost(usesAttributeLabel: false) }
            .sorted { $0.isRankedHigherByText(than: $1) }
        byWork = texts.map(\.optionWork).sorted(by: >)
    }

    func cost(authoredBytes: Int, usesAttributeLabel: Bool, weight: Int) -> Int {
        let costs = usesAttributeLabel ? withLabel : withoutLabel
        return costs.prefix(weight).reduce(0) { total, offer in
            SelectDecodeLimits.expandedCost(total, units: offer.textUnits(authoredBytes: authoredBytes))
        }
    }

    func work(weight: Int) -> Int {
        byWork.prefix(weight).reduce(0) { total, units in
            SelectDecodeLimits.expandedCost(total, units: units)
        }
    }
}

/// Walks the original typed children without adapting catalog templates or allocating a second tree.
private struct LayoutNodeCounter {
    private enum Node {
        case layout(LayoutSchemaModel)
        case accessibility(AccessibilityGroupedLayoutChildren)
        case accessibilityContent(AccessibilityGroupedContentChildren)
        case catalogCard(CatalogCarouselCollectionTemplateNodeChildren)
        case catalogAction(CatalogCarouselCollectionNonInteractableChildren)
    }

    private enum ImageSource {
        case creative
        case catalogCombined
        case catalogPerItem
    }

    private struct Weight {
        // Structural work is counted even when a template renders no text.
        var nodes = 1
        var text = 1
        var renders = true
        var allowsCreativeResponse = true
        var canUseScopedDropdownOffer = true
        var combinedDropdownScope: Int?
        var imageSource: ImageSource = .creative
    }

    private struct PendingNode {
        let node: Node
        let weight: Weight
        let predicateNode: Int?
    }

    private var remaining = SelectDecodeLimits.maxLayoutNodeCount
    private var predicateBudget = SelectDecodeLimits.maxLayoutNodeCount
    private var styleBlockBudget = SelectDecodeLimits.maxLayoutStyleBlockCount
    private var pending: [PendingNode] = []
    private var nextCombinedDropdownIndices: [Int] = []
    // Node weight is bounded before each visit; text weight never exceeds it.
    private var weight = Weight()
    private var predicateNode: Int?
    private var predicatePool = PredicatePool()
    private let isOuter: Bool
    private let catalogItems: [SelectCatalogItem]
    private var catalogItemCount: Int { catalogItems.count }
    private lazy var catalogItemsWithImagesCount = catalogItems.reduce(0) { total, item in
        total + (item.images?.isEmpty == false ? 1 : 0)
    }
    private struct GalleryContentUnits {
        let maxItem: Int
        let total: Int
    }

    private lazy var maxCatalogImages = catalogItems.lazy.map { $0.images?.count ?? 0 }.max() ?? 0
    private lazy var totalCatalogImages = catalogItems.reduce(0) { total, item in
        SelectDecodeLimits.expandedCost(total, units: item.images?.count ?? 0)
    }
    private var cachedFirstGalleryContentUnitsWithInlineImages: Int?
    private var cachedFirstGalleryContentUnitsAltOnly: Int?
    private var cachedCollectionGalleryContentUnitsWithInlineImages: GalleryContentUnits?
    private var cachedCollectionGalleryContentUnitsAltOnly: GalleryContentUnits?
    private let creativeImages: [String: SelectImage]?
    private lazy var hasOversizedCreativeImageKey = creativeImages?.keys.contains {
        !$0.utf8.dropFirst(SelectDecodeLimits.maxImageKeyLength).isEmpty
    } ?? false
    private let hasRenderableOffer: Bool
    private let catalogItemGroup: SelectCatalogItemGroup?
    private lazy var dropdownTextByAttribute = DropdownText.byAttribute(
        group: catalogItemGroup, itemCount: catalogItemCount
    )
    private lazy var maxDropdownOffer = SelectSchemaParsing.FallbackOfferText(
        texts: dropdownTextByAttribute.compactMap { $0 }
    )
    // Outside combined templates the renderer can inherit an attribute index from earlier nodes.
    // Without a known index, only exempt copy if the scoped offer has no visible dropdowns.
    private lazy var scopedOfferHidesDropdowns = hasRenderableOffer && !(catalogItemGroup?.attributes?.contains {
        ($0.options?.count ?? 0) >= 2
    } ?? false)
    private let responseOptions: [String: SelectResponseOption]?
    private lazy var creativeResponseKeys: Set<String> = Self.availableResponseKeys(responseOptions)
    private let limit: Int
    private let checkExpandedLimit: Bool
    private let imageKeyLookupLimit: Int
    private let imageKeyLookupExceeded: SelectDecodeLimits.Exceeded
    private let includedStyleBlocksPerElement: Int
    /// Distribution nodes are counted as one node here; the caller charges their slot expansion.
    private(set) var distributionCount = 0
    private(set) var distributions: [LayoutDistribution] = []
    private var expandedNodeCost = 0
    private var expandedContentCost = 0
    private(set) var dropdownOptionWork = 0
    private(set) var imageKeyLookupWork = 0
    private(set) var galleryContentItemsScanned = 0
    /// Work deferred until the placement knows which offers may supply visible choices.
    private(set) var fallbackDropdowns: [SelectSchemaParsing.FallbackDropdownText] = []
    private var progressIndicators: [ProgressIndicatorEntry] = []
    private(set) var canSetFallbackDropdownOffer = false

    var expandedLayoutCost: Int {
        SelectDecodeLimits.expandedCost(expandedNodeCost, units: expandedContentCost)
    }

    var expansion: LayoutExpansion {
        LayoutExpansion(
            nodeCount: expandedNodeCost,
            progressIndicators: progressIndicators,
            predicatePool: predicatePool
        )
    }

    private var renderableCatalogItemCount: Int { hasRenderableOffer ? catalogItemCount : 0 }

    init(
        isOuter: Bool = false,
        offer: SelectOffer? = nil,
        limit: Int,
        checkExpandedLimit: Bool = true,
        imageKeyLookupLimit: Int = SelectDecodeLimits.maxImageKeyLookupWork,
        placementImageKeyLookupLimit: Int = SelectDecodeLimits.maxImageKeyLookupWork,
        imageKeyLookupExceeded: SelectDecodeLimits.Exceeded? = nil,
        includedStyleBlocksPerElement: Int = 1
    ) {
        self.isOuter = isOuter
        catalogItems = offer?.catalogItems ?? []
        let creative = offer?.creative
        creativeImages = creative?.images
        // The slot adapter drops offers without a creative.
        hasRenderableOffer = creative != nil
        weight.canUseScopedDropdownOffer = creative != nil
        catalogItemGroup = offer?.catalogItemGroup
        responseOptions = creative?.responseOptionsMap
        self.limit = limit
        self.checkExpandedLimit = checkExpandedLimit
        if !checkExpandedLimit {
            weight.text = 0
            weight.renders = false
        }
        self.imageKeyLookupLimit = imageKeyLookupLimit
        self.imageKeyLookupExceeded = imageKeyLookupExceeded
            ?? .imageKeyLookupWork(limit: placementImageKeyLookupLimit)
        self.includedStyleBlocksPerElement = max(includedStyleBlocksPerElement, 1)
    }

    private static func availableResponseKeys(_ options: [String: SelectResponseOption]?) -> Set<String> {
        guard let options else { return [] }
        var keys: Set<String> = []
        for option in options.values {
            keys.insert(option.creativeResponseKey.rawValue)
            if keys.count == 2 { break }
        }
        return keys
    }

    mutating func validate(_ root: LayoutSchemaModel) throws {
        try enqueue([root], as: Node.layout)
        while let entry = pending.popLast() {
            weight = entry.weight
            predicateNode = entry.predicateNode
            switch entry.node {
            case .layout(let model): try visitLayout(model)
            case .accessibility(let model): try visitAccessibility(model)
            case .accessibilityContent(let model): try visitAccessibilityContent(model)
            case .catalogCard(let model): try visitCatalogCard(model)
            case .catalogAction(let model): try visitCatalogAction(model)
            }
        }
    }

    private mutating func charge(_ count: Int) throws {
        guard remaining >= count else { throw SelectDecodeLimits.Exceeded.layoutNodes }
        remaining -= count
        try chargeExpandedNodes(count)
    }

    private mutating func chargeExpandedNodes(_ units: Int, weight nodeWeight: Int? = nil) throws {
        guard checkExpandedLimit else { return }
        expandedNodeCost = try SelectDecodeLimits.addExpandedCost(
            expandedNodeCost,
            units: units,
            weight: nodeWeight ?? weight.nodes,
            distributions: distributionCount,
            limit: limit
        )
    }

    private mutating func chargeText(_ value: String?) {
        guard weight.text > 0, let value else { return }
        chargeText(bytes: value.utf8.count)
    }

    private mutating func chargeText(bytes byteCount: Int) {
        guard weight.text > 0 else { return }
        let units = SelectSchemaParsing.textUnits(bytes: byteCount)
        expandedContentCost = SelectDecodeLimits.expandedCost(expandedContentCost, units: units, weight: weight.text)
    }

    private static func inlineImageUnits(light: String?, dark: String?) -> Int {
        SelectSchemaParsing.inlineImageUnits(light: light, dark: dark)
    }

    private static func inlineImageUnits(for image: SelectImage?) -> Int {
        image?.inlineImageUnits ?? 0
    }

    private mutating func chargeInlineImage(light: String?, dark: String?) {
        guard weight.renders, weight.text > 0 else { return }
        let units = Self.inlineImageUnits(light: light, dark: dark)
        guard units > 0 else { return }
        expandedContentCost = SelectDecodeLimits.expandedCost(expandedContentCost, units: units, weight: weight.text)
    }

    private mutating func chargeInlineImage(_ image: SelectImage?) {
        guard weight.renders, weight.text > 0 else { return }
        let units = Self.inlineImageUnits(for: image)
        guard units > 0 else { return }
        expandedContentCost = SelectDecodeLimits.expandedCost(expandedContentCost, units: units, weight: weight.text)
    }

    private mutating func chargeStaticImage<Predicates: Decodable>(_ image: StaticImageModel<Predicates>) {
        if image.accessibilityHidden != true { chargeText(image.alt) }
        chargeInlineImage(light: image.url.light, dark: image.url.dark)
    }

    private static func parsedImageKeys(for key: String) -> [String] {
        key.split(separator: "|").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    private mutating func findImage(for keys: [String], in images: [String: SelectImage]?) throws -> SelectImage? {
        guard let images, !images.isEmpty else { return nil }
        for imageKey in keys {
            try chargeImageKeyLookups(1)
            if let image = images[imageKey] {
                return image
            }
        }
        return nil
    }

    private mutating func chargeImageKeyLookups(_ count: Int) throws {
        let total = SelectDecodeLimits.expandedCost(imageKeyLookupWork, units: count)
        guard total <= imageKeyLookupLimit else {
            throw imageKeyLookupExceeded
        }
        imageKeyLookupWork = total
    }

    private mutating func chargeDataImage<Predicates: Decodable>(_ image: DataImageModel<Predicates>) throws {
        guard image.imageKey.utf8.count <= SelectDecodeLimits.maxImageKeyLength else {
            throw SelectDecodeLimits.Exceeded.imageKey
        }
        let chargesAltText = image.accessibilityHidden != true && weight.text > 0
        switch weight.imageSource {
        case .creative:
            guard let creativeImages, !creativeImages.isEmpty else { return }
            let imageKeys = Self.parsedImageKeys(for: image.imageKey)
            let matched = try findImage(for: imageKeys, in: creativeImages)
            if chargesAltText { chargeText(matched?.alt) }
            chargeInlineImage(matched)
        case .catalogCombined:
            guard catalogItemsWithImagesCount > 0 else { return }
            let imageKeys = Self.parsedImageKeys(for: image.imageKey)
            let chargesInlineImages = weight.renders && weight.text > 0
            var maxBytes = 0
            var maxInlineImageUnits = 0
            for item in catalogItems {
                if let matched = try findImage(for: imageKeys, in: item.images) {
                    if chargesAltText, let alt = matched.alt {
                        maxBytes = max(maxBytes, alt.utf8.count)
                    }
                    if chargesInlineImages {
                        maxInlineImageUnits = max(maxInlineImageUnits, Self.inlineImageUnits(for: matched))
                    }
                }
            }
            if chargesAltText { chargeText(bytes: maxBytes) }
            if chargesInlineImages, maxInlineImageUnits > 0 {
                expandedContentCost = SelectDecodeLimits.expandedCost(
                    expandedContentCost, units: maxInlineImageUnits, weight: weight.text
                )
            }
        case .catalogPerItem:
            guard renderableCatalogItemCount > 0, catalogItemsWithImagesCount > 0 else { return }
            let imageKeys = Self.parsedImageKeys(for: image.imageKey)
            let chargesInlineImages = weight.renders && weight.text > 0
            let outerWeight = (chargesAltText || chargesInlineImages) ? max(weight.text/renderableCatalogItemCount, 1) : 0
            var units = 0
            for item in catalogItems {
                let matched = try findImage(for: imageKeys, in: item.images)
                if chargesAltText, let alt = matched?.alt {
                    units = SelectDecodeLimits.expandedCost(
                        units, units: SelectSchemaParsing.textUnits(bytes: alt.utf8.count)
                    )
                }
                if chargesInlineImages, let matched {
                    units = SelectDecodeLimits.expandedCost(units, units: Self.inlineImageUnits(for: matched))
                }
            }
            if outerWeight > 0, units > 0 {
                expandedContentCost = SelectDecodeLimits.expandedCost(
                    expandedContentCost, units: units, weight: outerWeight
                )
            }
        }
    }

    private mutating func chargeCatalogImageGalleryNavigationIcons(
        backwardLight: String?,
        backwardDark: String?,
        forwardLight: String?,
        forwardDark: String?
    ) {
        guard weight.renders, weight.text > 0 else { return }
        let backwardUnits = Self.inlineImageUnits(light: backwardLight, dark: backwardDark)
        let forwardUnits = Self.inlineImageUnits(light: forwardLight, dark: forwardDark)
        let arrowUnits = SelectDecodeLimits.expandedCost(backwardUnits, units: forwardUnits)
        guard arrowUnits > 0 else { return }
        switch weight.imageSource {
        case .creative:
            guard (catalogItems.first?.images?.count ?? 0) > 1 else { return }
            expandedContentCost = SelectDecodeLimits.expandedCost(
                expandedContentCost, units: arrowUnits, weight: weight.text
            )
        case .catalogCombined:
            guard maxCatalogImages > 1 else { return }
            expandedContentCost = SelectDecodeLimits.expandedCost(
                expandedContentCost, units: arrowUnits, weight: weight.text
            )
        case .catalogPerItem:
            guard renderableCatalogItemCount > 0 else { return }
            let multiImageCount = catalogItems.filter { ($0.images?.count ?? 0) > 1 }.count
            guard multiImageCount > 0 else { return }
            let outerWeight = max(weight.text/renderableCatalogItemCount, 1)
            let totalArrowUnits = SelectDecodeLimits.expandedCost(0, units: arrowUnits, weight: multiImageCount)
            expandedContentCost = SelectDecodeLimits.expandedCost(
                expandedContentCost, units: totalArrowUnits, weight: outerWeight
            )
        }
    }

    private mutating func galleryItemContentUnits(
        _ item: SelectCatalogItem,
        includeInlineImages: Bool
    ) -> Int {
        galleryContentItemsScanned += 1
        guard let images = item.images else { return 0 }
        return images.values.reduce(0) { sum, image in
            let altUnits = SelectSchemaParsing.textUnits(bytes: image.alt?.utf8.count ?? 0)
            let imageUnits = includeInlineImages ? image.inlineImageUnits : 0
            let combined = SelectDecodeLimits.expandedCost(altUnits, units: imageUnits)
            return SelectDecodeLimits.expandedCost(sum, units: combined)
        }
    }

    private mutating func firstGalleryContentUnits(includeInlineImages: Bool) -> Int {
        if includeInlineImages, let cached = cachedFirstGalleryContentUnitsWithInlineImages {
            return cached
        }
        if !includeInlineImages, let cached = cachedFirstGalleryContentUnitsAltOnly {
            return cached
        }
        let units = catalogItems.first.map {
            galleryItemContentUnits($0, includeInlineImages: includeInlineImages)
        } ?? 0
        if includeInlineImages {
            cachedFirstGalleryContentUnitsWithInlineImages = units
        } else {
            cachedFirstGalleryContentUnitsAltOnly = units
        }
        return units
    }

    private mutating func collectionGalleryContentUnits(includeInlineImages: Bool) -> GalleryContentUnits {
        if includeInlineImages, let cached = cachedCollectionGalleryContentUnitsWithInlineImages {
            return cached
        }
        if !includeInlineImages, let cached = cachedCollectionGalleryContentUnitsAltOnly {
            return cached
        }
        var maxItem = 0
        var total = 0
        let cachedFirst = includeInlineImages
            ? cachedFirstGalleryContentUnitsWithInlineImages
            : cachedFirstGalleryContentUnitsAltOnly
        for (index, item) in catalogItems.enumerated() {
            let units: Int
            if index == 0, let cachedFirst {
                units = cachedFirst
            } else {
                units = galleryItemContentUnits(item, includeInlineImages: includeInlineImages)
                if index == 0 {
                    if includeInlineImages {
                        cachedFirstGalleryContentUnitsWithInlineImages = units
                    } else {
                        cachedFirstGalleryContentUnitsAltOnly = units
                    }
                }
            }
            maxItem = max(maxItem, units)
            total = SelectDecodeLimits.expandedCost(total, units: units)
        }
        let result = GalleryContentUnits(maxItem: maxItem, total: total)
        if includeInlineImages {
            cachedCollectionGalleryContentUnitsWithInlineImages = result
        } else {
            cachedCollectionGalleryContentUnitsAltOnly = result
        }
        return result
    }

    private mutating func chargeCatalogImageGalleryContent() {
        guard weight.text > 0 else { return }
        switch weight.imageSource {
        case .creative:
            guard !catalogItems.isEmpty else { return }
            let units = firstGalleryContentUnits(includeInlineImages: weight.renders)
            expandedContentCost = SelectDecodeLimits.expandedCost(
                expandedContentCost, units: units, weight: weight.text
            )
        case .catalogCombined:
            let contentUnits = collectionGalleryContentUnits(includeInlineImages: weight.renders)
            expandedContentCost = SelectDecodeLimits.expandedCost(
                expandedContentCost, units: contentUnits.maxItem, weight: weight.text
            )
        case .catalogPerItem:
            guard renderableCatalogItemCount > 0 else { return }
            let contentUnits = collectionGalleryContentUnits(includeInlineImages: weight.renders)
            let outerWeight = max(weight.text/renderableCatalogItemCount, 1)
            expandedContentCost = SelectDecodeLimits.expandedCost(
                expandedContentCost, units: contentUnits.total, weight: outerWeight
            )
        }
    }

    private mutating func chargePredicates(
        _ count: Int,
        includedInNode: Int = 0,
        nodeWeight: Int? = nil,
        requiresBuiltNode: Bool = false
    ) throws {
        guard count > 0 else { return }
        guard count <= predicateBudget else {
            throw SelectDecodeLimits.Exceeded.layoutNodes
        }
        predicateBudget -= count
        if requiresBuiltNode && weight.text == 0 { return }
        let extra = count - includedInNode
        if extra > 0 {
            try chargeExpandedNodes(extra, weight: nodeWeight)
        }
    }

    private mutating func chargeTransitionPredicates(_ count: Int?, nodeWeight: Int? = nil) throws {
        try chargePredicates(count ?? 0, nodeWeight: nodeWeight, requiresBuiltNode: true)
    }

    private mutating func chargeStyleBlocks<Elements: StyleBlockCounting, Transitions>(
        _ styles: LayoutStyle<Elements, Transitions>?
    ) throws {
        guard let extra = styles?.elements?.extraStyleBlockCount(
            allowedPerSlot: includedStyleBlocksPerElement
        ), extra > 0 else { return }
        guard extra <= styleBlockBudget else {
            throw SelectDecodeLimits.Exceeded.layoutStyleBlocks
        }
        styleBlockBudget -= extra
        try chargeExpandedNodes(extra)
    }

    private mutating func chargeInlineText(_ children: [NonInteractableInlineChildren]) throws {
        try charge(children.count)
        for child in children {
            switch child {
            case .basicText(let model):
                try chargeStyleBlocks(model.styles)
                try chargeTransitionPredicates(model.styles?.conditionalTransitions?.predicates.count)
                chargeText(model.value)
            }
        }
    }

    private mutating func chargeInlineText(_ children: [LayoutVariantNonInteractableInlineChildren]) throws {
        try charge(children.count)
        for child in children {
            switch child {
            case .basicText(let model):
                try chargeStyleBlocks(model.styles)
                try chargeTransitionPredicates(model.styles?.conditionalTransitions?.predicates.count)
                chargeText(model.value)
            }
        }
    }

    private mutating func enqueue<Child>(_ children: [Child], as wrap: (Child) -> Node) throws {
        try charge(children.count)
        for index in children.indices {
            // The stack runs combined templates in renderer order to assign the same attributes.
            let childIndex = weight.combinedDropdownScope == nil ? index : children.count - 1 - index
            pending.append(PendingNode(node: wrap(children[childIndex]), weight: weight, predicateNode: predicateNode))
        }
    }

    private static func staticPredicatesSatisfied(_ predicates: [WhenPredicate], isOuter: Bool) -> Bool {
        for predicate in predicates {
            switch predicate {
            case .staticBoolean(let p):
                switch p.condition {
                case .isTrue: if !p.value { return false }
                case .isFalse: if p.value { return false }
                }
            case .staticString(let p):
                switch p.condition {
                case .is: if p.input != p.value { return false }
                case .isNot: if p.input == p.value { return false }
                }
            case .position:
                if isOuter { return false }
            default:
                break
            }
        }
        return true
    }

    private static func hasFadeOut(_ transition: WhenTransition?) -> Bool {
        let firstFadeOut = transition?.outTransition?.compactMap {
            if case .fadeOut(let settings) = $0 { return Int(settings.duration) }
            return nil
        }.first ?? 0
        return firstFadeOut > 0
    }

    private static func isTrackedBranchPredicate(_ predicate: WhenPredicate, isOuter: Bool, hasFadeOut: Bool) -> Bool {
        guard !hasFadeOut else { return false }
        switch predicate {
        case .breakpoint, .darkMode: return true
        case .position: return !isOuter
        case .customState: return isOuter
        default: return false
        }
    }

    private mutating func recordDistribution(_ kind: LayoutDistributionKind) {
        distributionCount += 1
        if weight.renders {
            distributions.append(LayoutDistribution(kind: kind, predicateNode: predicateNode))
        }
    }

    /// A nil cost means the component will not show choices.
    private mutating func dropdownOfferCost(usesAttributeLabel: Bool) -> SelectSchemaParsing.DropdownOfferCost? {
        guard weight.canUseScopedDropdownOffer else { return SelectSchemaParsing.DropdownOfferCost.none }
        guard let scope = weight.combinedDropdownScope else {
            guard !scopedOfferHidesDropdowns else { return nil }
            return maxDropdownOffer.maxSingleCost(usesAttributeLabel: usesAttributeLabel)
        }
        let index = nextCombinedDropdownIndices[scope]
        nextCombinedDropdownIndices[scope] += 1
        guard dropdownTextByAttribute.indices.contains(index),
              let text = dropdownTextByAttribute[index] else { return nil }
        return text.cost(usesAttributeLabel: usesAttributeLabel)
    }

    private mutating func visitLayout(_ node: LayoutSchemaModel) throws {
        switch node {
        case .row(let model):
            try chargeStyleBlocks(model.styles)
            try chargeTransitionPredicates(model.styles?.conditionalTransitions?.predicates.count)
            try enqueue(model.children, as: Node.layout)
        case .column(let model):
            try chargeStyleBlocks(model.styles)
            try enqueue(model.children, as: Node.layout)
        case .scrollableRow(let model):
            try chargeStyleBlocks(model.styles)
            try chargeTransitionPredicates(model.styles?.conditionalTransitions?.predicates.count)
            try enqueue(model.children, as: Node.layout)
        case .scrollableColumn(let model):
            try chargeStyleBlocks(model.styles)
            try enqueue(model.children, as: Node.layout)
        case .zStack(let model):
            try chargeStyleBlocks(model.styles)
            try enqueue(model.children, as: Node.layout)
        case .overlay(let model):
            try chargeStyleBlocks(model.styles)
            try enqueue(model.children, as: Node.layout)
        case .bottomSheet(let model):
            try chargeStyleBlocks(model.styles)
            try enqueue(model.children, as: Node.layout)
        case .when(let model):
            try chargePredicates(model.predicates.count, includedInNode: 1)
            let fadesOut = Self.hasFadeOut(model.transition)
            if !fadesOut, !Self.staticPredicatesSatisfied(model.predicates, isOuter: isOuter) {
                weight.renders = false
            }
            let tracked = model.predicates.filter {
                Self.isTrackedBranchPredicate($0, isOuter: isOuter, hasFadeOut: fadesOut)
            }
            predicateNode = predicatePool.append(tracked, parent: predicateNode)
            try enqueue(model.children, as: Node.layout)
        case .staticLink(let model):
            try chargeStyleBlocks(model.styles)
            chargeText(model.a11yLabel)
            try enqueue(model.children, as: Node.layout)
        case .closeButton(let model):
            try chargeStyleBlocks(model.styles)
            try enqueue(model.children, as: Node.layout)
        case .progressControl(let model):
            try chargeStyleBlocks(model.styles)
            try enqueue(model.children, as: Node.layout)
        case .creativeResponse(let model):
            try chargeStyleBlocks(model.styles)
            if !weight.allowsCreativeResponse || weight.text == 0 || !creativeResponseKeys.contains(model.responseKey) {
                weight.text = 0
            }
            weight.allowsCreativeResponse = false
            try enqueue(model.children, as: Node.layout)
        case .toggleButtonStateTrigger(let model):
            try chargeStyleBlocks(model.styles)
            chargeText(model.a11yLabel)
            try enqueue(model.children, as: Node.layout)
        case .catalogResponseButton(let model):
            try chargeStyleBlocks(model.styles)
            chargeText(model.a11yLabel)
            try enqueue(model.children, as: Node.layout)
        case .catalogDevicePayButton(let model):
            try chargeStyleBlocks(model.styles)
            // The renderer builds the children but does not use the button's authored label.
            try enqueue(model.children, as: Node.layout)
        case .accessibilityGrouped(let model): try enqueue([model.child], as: Node.accessibility)
        case .catalogStackedCollection(let model):
            try chargeStyleBlocks(model.styles)
            if checkExpandedLimit {
                weight.nodes *= max(catalogItemCount, 1)
                weight.text *= renderableCatalogItemCount
            }
            weight.renders = weight.renders && hasRenderableOffer && catalogItemCount > 0
            weight.allowsCreativeResponse = false
            // Unlike combined templates, stacked templates can use the last offer in layout state.
            weight.canUseScopedDropdownOffer = false
            weight.combinedDropdownScope = nil
            weight.imageSource = .catalogPerItem
            try charge(1) // Template root.
            switch model.template {
            case .row(let row):
                try chargeStyleBlocks(row.styles)
                try chargeTransitionPredicates(row.styles?.conditionalTransitions?.predicates.count)
                try enqueue(row.children, as: Node.layout)
            case .column(let column):
                try chargeStyleBlocks(column.styles)
                try enqueue(column.children, as: Node.layout)
            }
        case .catalogCombinedCollection(let model):
            try chargeStyleBlocks(model.styles)
            // Combined collections write the fallback offer only in a generic slot context.
            if weight.allowsCreativeResponse && weight.canUseScopedDropdownOffer {
                canSetFallbackDropdownOffer = true
            }
            if renderableCatalogItemCount == 0 { weight.text = 0 }
            weight.renders = weight.renders && hasRenderableOffer && catalogItemCount > 0
            weight.allowsCreativeResponse = false
            weight.imageSource = .catalogCombined
            try charge(1)
            if weight.text > 0, weight.canUseScopedDropdownOffer, !scopedOfferHidesDropdowns {
                // The renderer resets the index each time it builds a combined template.
                weight.combinedDropdownScope = nextCombinedDropdownIndices.count
                nextCombinedDropdownIndices.append(0)
            }
            switch model.template {
            case .row(let row):
                try chargeStyleBlocks(row.styles)
                try chargeTransitionPredicates(row.styles?.conditionalTransitions?.predicates.count)
                try enqueue(row.children, as: Node.layout)
            case .column(let column):
                try chargeStyleBlocks(column.styles)
                try enqueue(column.children, as: Node.layout)
            }
        case .catalogCarouselCollection(let model):
            try chargeStyleBlocks(model.styles)
            try chargeTransitionPredicates(model.styles?.conditionalTransitions?.predicates.count)
            // Adaptation counts as structural work; only the rendered cards carry text.
            if checkExpandedLimit {
                weight.nodes *= catalogItemCount + 1
                weight.text *= renderableCatalogItemCount
            }
            weight.imageSource = .catalogPerItem
            try charge(1)
            switch model.template {
            case .row(let row):
                try chargeStyleBlocks(row.styles)
                try chargeTransitionPredicates(row.styles?.conditionalTransitions?.predicates.count)
                try enqueue(row.children, as: Node.catalogCard)
            case .column(let column):
                try chargeStyleBlocks(column.styles)
                try enqueue(column.children, as: Node.catalogCard)
            }
        case .inlineContainer(let model):
            try chargeStyleBlocks(model.styles)
            try chargeTransitionPredicates(model.styles?.conditionalTransitions?.predicates.count)
            chargeText(model.a11yLabel)
            try charge(model.children.count)
            for child in model.children {
                switch child {
                case .basicText(let text):
                    try chargeStyleBlocks(text.styles)
                    try chargeTransitionPredicates(text.styles?.conditionalTransitions?.predicates.count)
                    chargeText(text.value)
                case .staticLink(let link):
                    try chargeStyleBlocks(link.styles)
                    try chargeTransitionPredicates(link.styles?.conditionalTransitions?.predicates.count)
                    chargeText(link.a11yLabel)
                    try chargeInlineText(link.children)
                case .toggleButtonStateTrigger(let toggle):
                    try chargeStyleBlocks(toggle.styles)
                    try chargeTransitionPredicates(toggle.styles?.conditionalTransitions?.predicates.count)
                    chargeText(toggle.a11yLabel)
                    try chargeInlineText(toggle.children)
                }
            }
        case .oneByOneDistribution(let model):
            try chargeStyleBlocks(model.styles)
            recordDistribution(.oneByOne)
        case .groupedDistribution(let model):
            try chargeStyleBlocks(model.styles)
            recordDistribution(.grouped(model.viewableItems))
        case .carouselDistribution(let model):
            try chargeStyleBlocks(model.styles)
            recordDistribution(.carousel(model.viewableItems))
        case .catalogImageGallery(let model):
            try chargeStyleBlocks(model.styles)
            let images = maxCatalogImages
            if model.showIndicators == true,
               (model.indicatorType ?? .dots) == .counter,
               let transition = model.styles?.conditionalTransitions,
               transition.value.counterIndicator != nil {
                switch weight.imageSource {
                case .creative:
                    if (catalogItems.first?.images?.count ?? 0) > 1 {
                        try chargeTransitionPredicates(transition.predicates.count)
                    }
                case .catalogCombined:
                    if images > 1 {
                        try chargeTransitionPredicates(transition.predicates.count)
                    }
                case .catalogPerItem:
                    let multiImageCount = catalogItems.filter { ($0.images?.count ?? 0) > 1 }.count
                    if multiImageCount > 0 {
                        let outerWeight = max(weight.nodes/max(catalogItemCount, 1), 1)
                        let counterWeight = SelectDecodeLimits.expandedCost(0, units: multiImageCount, weight: outerWeight)
                        try chargeTransitionPredicates(transition.predicates.count, nodeWeight: counterWeight)
                    }
                }
            }
            switch weight.imageSource {
            case .creative, .catalogCombined:
                try chargeExpandedNodes(images)
            case .catalogPerItem:
                let outerWeight = max(weight.nodes/max(catalogItemCount, 1), 1)
                try chargeExpandedNodes(totalCatalogImages, weight: outerWeight)
            }
            if hasRenderableOffer {
                chargeText(model.a11yLabel)
                chargeCatalogImageGalleryNavigationIcons(
                    backwardLight: model.backwardImage?.light,
                    backwardDark: model.backwardImage?.dark,
                    forwardLight: model.forwardImage?.light,
                    forwardDark: model.forwardImage?.dark
                )
                chargeCatalogImageGalleryContent()
            }
        case .dataImageCarousel(let model):
            try chargeStyleBlocks(model.styles)
            guard model.imageKey.utf8.count <= SelectDecodeLimits.maxImageKeyLength,
                  !hasOversizedCreativeImageKey
            else { throw SelectDecodeLimits.Exceeded.imageKey }
            let alternatives = max(model.imageKey.split(separator: "|").count, 1)
            let comparisons = SelectDecodeLimits.expandedCost(0, units: creativeImages?.count ?? 0, weight: alternatives)
            try chargeExpandedNodes(comparisons)
            if weight.text > 0, weight.imageSource == .creative, let creativeImages, !creativeImages.isEmpty {
                let imageKeys = model.imageKey.split(separator: "|").map {
                    $0.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                for (key, image) in creativeImages where imageKeys.contains(where: { key.contains($0) }) {
                    chargeText(image.alt)
                    chargeInlineImage(image)
                }
            }
        case .richText(let model):
            try chargeStyleBlocks(model.styles)
            chargeText(model.value)
        case .basicText(let model):
            try chargeStyleBlocks(model.styles)
            chargeText(model.value)
        case .catalogDropdown(let model):
            try chargeStyleBlocks(model.styles)
            let usesAttributeLabel = model.placeholderValue == nil
            guard let offer = dropdownOfferCost(usesAttributeLabel: usesAttributeLabel), weight.text > 0 else { return }
            var textBytes = 0
            for copy in [model.a11yLabel, model.placeholderValue, model.unavailableValue] {
                textBytes = SelectDecodeLimits.expandedCost(textBytes, units: copy?.utf8.count ?? 0)
            }
            // The component registers only keyed fields and displays the first required message.
            if let field = model.validatorFieldConfig, !field.validationFieldKey.isEmpty,
               case .required(let validation)? = field.validators.first {
                textBytes = SelectDecodeLimits.expandedCost(textBytes, units: validation.message.utf8.count)
            }
            let dropdown = SelectSchemaParsing.FallbackDropdownText(
                authoredBytes: textBytes, usesAttributeLabel: usesAttributeLabel, weight: weight.text
            )
            if weight.canUseScopedDropdownOffer {
                expandedContentCost = dropdown.addingCost(to: expandedContentCost, offer: offer)
                dropdownOptionWork = dropdown.addingWork(to: dropdownOptionWork, offer: offer)
            } else {
                fallbackDropdowns.append(dropdown)
            }
        case .staticImage(let model):
            try chargeStyleBlocks(model.styles)
            chargeStaticImage(model)
        case .dataImage(let model):
            try chargeStyleBlocks(model.styles)
            try chargeDataImage(model)
        case .progressIndicator(let model):
            try chargeStyleBlocks(model.styles)
            let startIndex = max(1, Int(model.startPosition ?? 1)) - 1
            if weight.renders, startIndex < SelectDecodeLimits.maxSlotCount {
                let styleUnits = model.styles?.elements?.maxPerPageExtraStyleBlockCount(
                    allowedPerSlot: includedStyleBlocksPerElement
                ) ?? 0
                let nodeAndStyleWeight = SelectDecodeLimits.expandedCost(
                    weight.nodes,
                    units: styleUnits,
                    weight: weight.nodes
                )
                let textUnits = weight.text > 0 && !model.indicator.isEmpty
                    ? SelectSchemaParsing.textUnits(bytes: model.indicator.utf8.count)
                    : 0
                let rawWeight = SelectDecodeLimits.expandedCost(
                    nodeAndStyleWeight,
                    units: textUnits,
                    weight: weight.text
                )
                let pageWeight = min(rawWeight, limit + 1)
                progressIndicators.append(ProgressIndicatorEntry(
                    startIndex: startIndex,
                    weight: pageWeight,
                    predicateNode: predicateNode
                ))
            }
        }
    }

    private mutating func visitAccessibility(_ node: AccessibilityGroupedLayoutChildren) throws {
        switch node {
        case .row(let model):
            try chargeStyleBlocks(model.styles)
            try chargeTransitionPredicates(model.styles?.conditionalTransitions?.predicates.count)
            try enqueue(model.children, as: Node.accessibilityContent)
        case .column(let model):
            try chargeStyleBlocks(model.styles)
            try enqueue(model.children, as: Node.accessibilityContent)
        case .zStack(let model):
            try chargeStyleBlocks(model.styles)
            try enqueue(model.children, as: Node.accessibilityContent)
        }
    }

    private mutating func visitAccessibilityContent(_ node: AccessibilityGroupedContentChildren) throws {
        switch node {
        case .row(let model):
            try chargeStyleBlocks(model.styles)
            try chargeTransitionPredicates(model.styles?.conditionalTransitions?.predicates.count)
            try enqueue(model.children, as: Node.accessibilityContent)
        case .column(let model):
            try chargeStyleBlocks(model.styles)
            try enqueue(model.children, as: Node.accessibilityContent)
        case .zStack(let model):
            try chargeStyleBlocks(model.styles)
            try enqueue(model.children, as: Node.accessibilityContent)
        case .when(let model):
            try chargePredicates(model.predicates.count, includedInNode: 1)
            try enqueue(model.children, as: Node.accessibilityContent)
        case .basicText(let model):
            try chargeStyleBlocks(model.styles)
            chargeText(model.value)
        case .staticImage(let model):
            try chargeStyleBlocks(model.styles)
            chargeStaticImage(model)
        case .dataImage(let model):
            try chargeStyleBlocks(model.styles)
            try chargeDataImage(model)
        }
    }

    private mutating func visitCatalogCard(_ node: CatalogCarouselCollectionTemplateNodeChildren) throws {
        switch node {
        case .row(let model):
            try chargeStyleBlocks(model.styles)
            try chargeTransitionPredicates(model.styles?.conditionalTransitions?.predicates.count)
            try enqueue(model.children, as: Node.catalogCard)
        case .column(let model):
            try chargeStyleBlocks(model.styles)
            try enqueue(model.children, as: Node.catalogCard)
        case .zStack(let model):
            try chargeStyleBlocks(model.styles)
            try enqueue(model.children, as: Node.catalogCard)
        case .when(let model):
            try chargePredicates(model.predicates.count, includedInNode: 1)
            try enqueue(model.children, as: Node.catalogCard)
        case .staticLink(let model):
            try chargeStyleBlocks(model.styles)
            chargeText(model.a11yLabel)
            try enqueue(model.children, as: Node.catalogAction)
        case .toggleButtonStateTrigger(let model):
            try chargeStyleBlocks(model.styles)
            chargeText(model.a11yLabel)
            try enqueue(model.children, as: Node.catalogAction)
        case .catalogResponseButton(let model):
            try chargeStyleBlocks(model.styles)
            chargeText(model.a11yLabel)
            try enqueue(model.children, as: Node.catalogAction)
        case .inlineContainer(let model):
            try chargeStyleBlocks(model.styles)
            try chargeTransitionPredicates(model.styles?.conditionalTransitions?.predicates.count)
            chargeText(model.a11yLabel)
            try charge(model.children.count)
            for child in model.children {
                switch child {
                case .basicText(let text):
                    try chargeStyleBlocks(text.styles)
                    try chargeTransitionPredicates(text.styles?.conditionalTransitions?.predicates.count)
                    chargeText(text.value)
                case .staticLink(let link):
                    try chargeStyleBlocks(link.styles)
                    try chargeTransitionPredicates(link.styles?.conditionalTransitions?.predicates.count)
                    chargeText(link.a11yLabel)
                    try chargeInlineText(link.children)
                case .toggleButtonStateTrigger(let toggle):
                    try chargeStyleBlocks(toggle.styles)
                    try chargeTransitionPredicates(toggle.styles?.conditionalTransitions?.predicates.count)
                    chargeText(toggle.a11yLabel)
                    try chargeInlineText(toggle.children)
                }
            }
        case .richText(let model):
            try chargeStyleBlocks(model.styles)
            chargeText(model.value)
        case .basicText(let model):
            try chargeStyleBlocks(model.styles)
            chargeText(model.value)
        case .staticImage(let model):
            try chargeStyleBlocks(model.styles)
            chargeStaticImage(model)
        case .dataImage(let model):
            try chargeStyleBlocks(model.styles)
            try chargeDataImage(model)
        }
    }

    private mutating func visitCatalogAction(_ node: CatalogCarouselCollectionNonInteractableChildren) throws {
        switch node {
        case .row(let model):
            try chargeStyleBlocks(model.styles)
            try chargeTransitionPredicates(model.styles?.conditionalTransitions?.predicates.count)
            try enqueue(model.children, as: Node.catalogAction)
        case .column(let model):
            try chargeStyleBlocks(model.styles)
            try enqueue(model.children, as: Node.catalogAction)
        case .zStack(let model):
            try chargeStyleBlocks(model.styles)
            try enqueue(model.children, as: Node.catalogAction)
        case .when(let model):
            try chargePredicates(model.predicates.count, includedInNode: 1)
            try enqueue(model.children, as: Node.catalogAction)
        case .inlineContainer(let model):
            try chargeStyleBlocks(model.styles)
            try chargeTransitionPredicates(model.styles?.conditionalTransitions?.predicates.count)
            chargeText(model.a11yLabel)
            try chargeInlineText(model.children)
        case .richText(let model):
            try chargeStyleBlocks(model.styles)
            chargeText(model.value)
        case .basicText(let model):
            try chargeStyleBlocks(model.styles)
            chargeText(model.value)
        case .staticImage(let model):
            try chargeStyleBlocks(model.styles)
            chargeStaticImage(model)
        case .dataImage(let model):
            try chargeStyleBlocks(model.styles)
            try chargeDataImage(model)
        }
    }
}

private func extraStyleBlocks(_ count: Int?, allowedPerSlot: Int) -> Int {
    guard let count else { return 0 }
    return max(count - allowedPerSlot, 0)
}

private protocol StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int
}

extension BasicTextElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
    }
}

extension BottomSheetElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
            + extraStyleBlocks(wrapper.count, allowedPerSlot: allowedPerSlot)
    }
}

extension CarouselDistributionElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
    }
}

extension CatalogCarouselCollectionElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
    }
}

extension CatalogCombinedCollectionElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
    }
}

extension CatalogDevicePayButtonElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
    }
}

extension CatalogDropdownElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        var total = extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
        total += extraStyleBlocks(head?.count, allowedPerSlot: allowedPerSlot)
        total += extraStyleBlocks(icon?.count, allowedPerSlot: allowedPerSlot)
        total += extraStyleBlocks(optionList?.count, allowedPerSlot: allowedPerSlot)
        total += extraStyleBlocks(option?.count, allowedPerSlot: allowedPerSlot)
        total += extraStyleBlocks(error?.count, allowedPerSlot: allowedPerSlot)
        return total
    }
}

extension CatalogImageGalleryElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        var total = extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
        total += extraStyleBlocks(mainImage?.count, allowedPerSlot: allowedPerSlot)
        total += extraStyleBlocks(controlButton?.count, allowedPerSlot: allowedPerSlot)
        total += extraStyleBlocks(indicator?.count, allowedPerSlot: allowedPerSlot)
        total += extraStyleBlocks(activeIndicator?.count, allowedPerSlot: allowedPerSlot)
        total += extraStyleBlocks(seenIndicator?.count, allowedPerSlot: allowedPerSlot)
        total += extraStyleBlocks(progressIndicatorContainer?.count, allowedPerSlot: allowedPerSlot)
        total += extraStyleBlocks(counterIndicator?.count, allowedPerSlot: allowedPerSlot)
        return total
    }
}

extension CatalogResponseButtonElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
    }
}

extension CatalogStackedCollectionElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
    }
}

extension CloseButtonElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
    }
}

extension ColumnElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
    }
}

extension CreativeResponseElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
    }
}

extension DataImageCarouselElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        var total = extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
        total += extraStyleBlocks(indicator?.count, allowedPerSlot: allowedPerSlot)
        total += extraStyleBlocks(activeIndicator?.count, allowedPerSlot: allowedPerSlot)
        total += extraStyleBlocks(seenIndicator?.count, allowedPerSlot: allowedPerSlot)
        total += extraStyleBlocks(progressIndicatorContainer?.count, allowedPerSlot: allowedPerSlot)
        return total
    }
}

extension DataImageElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
    }
}

extension GroupedDistributionElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
    }
}

extension InlineBasicTextElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
    }
}

extension InlineContainerElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
    }
}

extension InlineStaticLinkElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
    }
}

extension InlineToggleButtonStateTriggerElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
    }
}

extension OneByOneDistributionElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
    }
}

extension OverlayElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
            + extraStyleBlocks(wrapper.count, allowedPerSlot: allowedPerSlot)
    }
}

extension ProgressControlElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
    }
}

extension ProgressIndicatorElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        var total = extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
        total += extraStyleBlocks(indicator.count, allowedPerSlot: allowedPerSlot)
        total += extraStyleBlocks(activeIndicator?.count, allowedPerSlot: allowedPerSlot)
        total += extraStyleBlocks(seenIndicator?.count, allowedPerSlot: allowedPerSlot)
        return total
    }

    func maxPerPageExtraStyleBlockCount(allowedPerSlot: Int) -> Int {
        max(
            extraStyleBlocks(indicator.count, allowedPerSlot: allowedPerSlot),
            extraStyleBlocks(activeIndicator?.count, allowedPerSlot: allowedPerSlot),
            extraStyleBlocks(seenIndicator?.count, allowedPerSlot: allowedPerSlot)
        )
    }
}

extension RichTextElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
            + extraStyleBlocks(link?.count, allowedPerSlot: allowedPerSlot)
    }
}

extension RowElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
    }
}

extension ScrollableColumnElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
    }
}

extension ScrollableRowElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
    }
}

extension StaticImageElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
    }
}

extension StaticLinkElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
    }
}

extension ToggleButtonStateTriggerElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
    }
}

extension ZStackElements: StyleBlockCounting {
    func extraStyleBlockCount(allowedPerSlot: Int) -> Int {
        extraStyleBlocks(own.count, allowedPerSlot: allowedPerSlot)
    }
}
