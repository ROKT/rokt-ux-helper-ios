/// Resolves placement dropdowns together, since they edit one visible offer's selection.
final class CatalogPlacementDropdowns {
    struct Resolution {
        let scope: CatalogTemplateScope
        let attributeIndex: Int
    }

    private struct Slot {
        let scope: CatalogTemplateScope
        let firstTrailingIndex: Int
        let selectableDropdownCount: Int
    }

    /// One offer distribution and the placement dropdowns resolved against it.
    private struct Group {
        let order: Int
        let branch: [Int]
        let templateCounts: [Int: Int]
        var leadingCount = 0
        var trailingCount = 0
        var slots: [Int: Slot] = [:]
    }

    private struct Dropdown {
        let order: Int
        let branch: [Int]
        var group: Int?
        var isLeading = false
        var index = 0
    }

    private let slotIndexes: [Int]
    private var order = 0
    private var branch: [Int] = []
    private var branchCount = 0
    private var dropdowns: [Dropdown] = []
    private var groups: [Group] = []

    init(slotIndexes: [Int]) {
        self.slotIndexes = slotIndexes
    }

    /// Transforms one `when` node's children, which may hold their own distribution, such as one per breakpoint.
    func withinBranch<T>(_ transform: () throws -> T) rethrows -> T {
        branch.append(branchCount.advanceAndReturnPrevious())
        defer { branch.removeLast() }
        return try transform()
    }

    func appendDropdown() -> Int {
        dropdowns.append(Dropdown(order: order.advanceAndReturnPrevious(), branch: branch))
        return dropdowns.count - 1
    }

    func recordDistribution(templateCounts: [Int: Int]) {
        groups.append(Group(order: order.advanceAndReturnPrevious(), branch: branch, templateCounts: templateCounts))
    }

    func prepare(scopes: [Int: CatalogTemplateScope]) {
        guard !groups.isEmpty, !dropdowns.isEmpty else { return }
        for id in dropdowns.indices {
            // Use a distribution in the same `when` branch or an enclosing one: the nearest before the
            // dropdown, else the first after it.
            let dropdown = dropdowns[id]
            let related = groups.indices.filter {
                groups[$0].branch.starts(with: dropdown.branch) || dropdown.branch.starts(with: groups[$0].branch)
            }
            let candidates = related.isEmpty ? Array(groups.indices) : related
            let group = candidates.last { groups[$0].order < dropdown.order } ?? candidates[0]
            dropdowns[id].group = group
            dropdowns[id].isLeading = dropdown.order < groups[group].order
            dropdowns[id].index = dropdowns[id].isLeading
                ? groups[group].leadingCount.advanceAndReturnPrevious()
                : groups[group].trailingCount.advanceAndReturnPrevious()
        }
        var stockByAttribute: [Int: [Int: Bool]] = [:]
        for index in groups.indices {
            groups[index].slots = slots(for: groups[index], scopes: scopes, stockByAttribute: &stockByAttribute)
        }
    }

    private func slots(
        for group: Group,
        scopes: [Int: CatalogTemplateScope],
        stockByAttribute: inout [Int: [Int: Bool]]
    ) -> [Int: Slot] {
        let leadingCount = group.leadingCount
        let trailingCount = group.trailingCount
        guard leadingCount + trailingCount > 0 else { return [:] }
        let referenceCount = scopes.compactMap { index, scope -> Int? in
            let count = group.templateCounts[index, default: 0]
            let attributes = scope.offer.catalogItemGroup?.attributes ?? []
            return count > 0 && max(leadingCount, count) + trailingCount <= attributes.count ? count : nil
        }.min() ?? 0

        var slots: [Int: Slot] = [:]
        for (index, scope) in scopes {
            let attributes = scope.offer.catalogItemGroup?.attributes ?? []
            let templateCount = group.templateCounts[index, default: 0]
            // A slot with its own dropdowns supplies its own offset. For a slot without dropdowns, keep
            // the shared attribute when every trailing control lands on a real choice there.
            let alignedIndex = max(leadingCount, referenceCount)
            let alignedRange = alignedIndex..<(alignedIndex + trailingCount)
            let usesAlignedIndex = templateCount == 0 && alignedRange.upperBound <= attributes.count &&
                attributes[alignedRange].allSatisfy { ($0.options?.count ?? 0) > 1 }
            let firstTrailingIndex = usesAlignedIndex ? alignedIndex : max(leadingCount, templateCount)
            var hasDropdown = false
            var selectableDropdownCount = 0
            let leadingEnd = min(leadingCount, attributes.count)
            let trailingStart = min(firstTrailingIndex, attributes.count)
            let trailingEnd = min(firstTrailingIndex + trailingCount, attributes.count)
            for range in [0..<leadingEnd, trailingStart..<trailingEnd] {
                for attributeIndex in range {
                    guard let options = attributes[attributeIndex].options, options.count > 1 else { continue }
                    hasDropdown = true
                    let hasStock: Bool
                    if let cached = stockByAttribute[index]?[attributeIndex] {
                        hasStock = cached
                    } else {
                        let computed = options.contains { $0.hasStock(in: scope.inStockItemIDs) }
                        stockByAttribute[index, default: [:]][attributeIndex] = computed
                        hasStock = computed
                    }
                    if hasStock {
                        selectableDropdownCount += 1
                    }
                }
            }
            if hasDropdown {
                slots[index] = Slot(scope: scope, firstTrailingIndex: firstTrailingIndex,
                                    selectableDropdownCount: selectableDropdownCount)
            }
        }
        return slots
    }

    /// The visible offer and attribute that placement dropdown `id` edits.
    func resolve(_ id: Int, in items: [String: Any], restoredIndex: Int) -> Resolution? {
        guard dropdowns.indices.contains(id), let groupIndex = dropdowns[id].group else { return nil }
        let dropdown = dropdowns[id]
        let group = groups[groupIndex]
        let initialIndex = min(max(0, restoredIndex), max(0, slotIndexes.count - 1))
        let visible = items[LayoutState.visibleOfferIndexesKey] as? [Int] ?? [initialIndex]
        // Distribution indexes refer to rendered children. Slots without a layout have no child.
        let candidates = visible.compactMap { index in
            slotIndexes.indices.contains(index) ? group.slots[slotIndexes[index]] : nil
        }
        // Prefer the most usable controls and keep visible order on ties, including all sold out.
        guard let slot = candidates.max(by: { $0.selectableDropdownCount < $1.selectableDropdownCount }) else {
            return nil
        }
        return Resolution(scope: slot.scope,
                          attributeIndex: dropdown.isLeading ? dropdown.index : slot.firstTrailingIndex + dropdown.index)
    }
}
