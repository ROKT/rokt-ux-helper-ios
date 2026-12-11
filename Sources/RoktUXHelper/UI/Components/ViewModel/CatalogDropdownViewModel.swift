import Foundation
import DcuiSchema
import Combine

@available(iOS 15, *)
class CatalogDropdownViewModel: Identifiable, Hashable, ScreenSizeAdaptive, ObservableObject {
    let id: UUID = UUID()

    let ownStyles: [FormStateStylingBlock<CatalogDropdownStyles>]?
    let headStyles: [FormStateStylingBlock<CatalogDropdownStyles>]?
    let iconStyles: [FormStateStylingBlock<CatalogDropdownStyles>]?
    let optionListStyles: [FormStateStylingBlock<CatalogDropdownStyles>]?
    let optionStyles: [FormStateStylingBlock<CatalogDropdownStyles>]?
    let errorStyles: [FormStateStylingBlock<CatalogDropdownStyles>]?

    let placeholderValue: String?
    let unavailableValue: String?
    let validatorFieldConfig: ValidatorFieldConfig?
    let a11yLabel: String?

    /// The attribute index inside an offer, or the order of this dropdown in the placement.
    private let attributeIndex: Int

    /// A dropdown inside an offer keeps its scope as the distribution scrolls.
    private let templateScope: CatalogTemplateScope?
    private let placementDropdowns: CatalogPlacementDropdowns?
    private var stateSubscription: AnyCancellable?
    weak var layoutState: (any LayoutStateRepresenting)?
    weak var eventService: EventServicing?

    // ScreenSizeAdaptive conformance
    var defaultStyle: [CatalogDropdownStyles]? {
        ownStyles?.compactMap { $0.default }
    }

    var imageLoader: RoktUXImageLoader? {
        layoutState?.imageLoader
    }

    init(
        ownStyles: [FormStateStylingBlock<CatalogDropdownStyles>]?,
        headStyles: [FormStateStylingBlock<CatalogDropdownStyles>]?,
        iconStyles: [FormStateStylingBlock<CatalogDropdownStyles>]?,
        optionListStyles: [FormStateStylingBlock<CatalogDropdownStyles>]?,
        optionStyles: [FormStateStylingBlock<CatalogDropdownStyles>]?,
        errorStyles: [FormStateStylingBlock<CatalogDropdownStyles>]?,
        placeholderValue: String?,
        unavailableValue: String?,
        validatorFieldConfig: ValidatorFieldConfig?,
        a11yLabel: String?,
        attributeIndex: Int = 0,
        templateScope: CatalogTemplateScope? = nil,
        placementDropdowns: CatalogPlacementDropdowns? = nil,
        layoutState: (any LayoutStateRepresenting)?,
        eventService: EventServicing?
    ) {
        self.ownStyles = ownStyles
        self.headStyles = headStyles
        self.iconStyles = iconStyles
        self.optionListStyles = optionListStyles
        self.optionStyles = optionStyles
        self.errorStyles = errorStyles
        self.placeholderValue = placeholderValue
        self.unavailableValue = unavailableValue
        self.validatorFieldConfig = validatorFieldConfig
        self.a11yLabel = a11yLabel
        self.attributeIndex = attributeIndex
        self.templateScope = templateScope
        self.placementDropdowns = placementDropdowns
        self.layoutState = layoutState
        self.eventService = eventService
        stateSubscription = layoutState?.itemsPublisher
            .compactMap { [weak self] items in self?.selectionState(in: items) }
            .removeDuplicates()
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.objectWillChange.send() }
    }

    // MARK: - Data Access

    private struct Binding {
        let offer: OfferModel
        let scope: CatalogTemplateScope?
        let attributeIndex: Int

        var selectionKey: String {
            scope?.dropdownSelectionKey ?? LayoutState.catalogDropdownSelectedIndexKey
        }

        var attribute: CatalogItemGroupAttribute? {
            guard let attributes = offer.catalogItemGroup?.attributes,
                  attributes.indices.contains(attributeIndex) else { return nil }
            return attributes[attributeIndex]
        }
    }

    private struct SelectionState: Equatable {
        let scopeId: String?
        let hasOffer: Bool
        let selections: [Int: Int]
    }

    private func selectionState(in items: [String: Any]) -> SelectionState {
        let binding = binding(in: items)
        return SelectionState(
            scopeId: binding?.scope?.id,
            hasOffer: binding != nil,
            selections: binding.flatMap { items[$0.selectionKey] as? [Int: Int] } ?? [:]
        )
    }

    private func binding(in items: [String: Any]) -> Binding? {
        if let templateScope {
            return Binding(offer: templateScope.offer, scope: templateScope, attributeIndex: attributeIndex)
        }
        if items[LayoutState.catalogDropdownScopesKey] != nil {
            let restoredIndex = layoutState?.initialPluginViewState?.offerIndex ?? 0
            guard let resolved = placementDropdowns?.resolve(attributeIndex, in: items, restoredIndex: restoredIndex) else {
                return nil
            }
            return Binding(offer: resolved.scope.offer, scope: resolved.scope, attributeIndex: resolved.attributeIndex)
        }
        let scope = items[LayoutState.fullOfferScopeKey] as? CatalogTemplateScope
        guard let offer = scope?.offer ?? items[LayoutState.fullOfferKey] as? OfferModel else { return nil }
        return Binding(offer: offer, scope: scope, attributeIndex: attributeIndex)
    }

    var currentScopeId: String? {
        binding(in: layoutState?.items ?? [:])?.scope?.id
    }

    var attribute: CatalogItemGroupAttribute? {
        binding(in: layoutState?.items ?? [:])?.attribute
    }

    var options: [CatalogItemGroupOption] {
        attribute?.options ?? []
    }

    var attributeLabel: String? {
        attribute?.label
    }

    /// An option with stock remains selectable even when another attribute has a conflicting pick.
    func isOptionDisabled(at index: Int) -> Bool {
        disabledOptionIndices().contains(index)
    }

    func disabledOptionIndices() -> Set<Int> {
        guard let binding = binding(in: layoutState?.items ?? [:]), let options = binding.attribute?.options else {
            return []
        }
        let inStock = binding.scope?.inStockItemIDs ?? CatalogTemplateScope.inStockItemIDs(for: binding.offer)
        return Set(options.indices.filter {
            !options[$0].hasStock(in: inStock)
        })
    }

    // MARK: - Selection State

    /// Selection state keyed by attribute index: `[attributeIndex: optionIndex]`
    var persistedSelectedIndex: Int? {
        let items = layoutState?.items ?? [:]
        guard let binding = binding(in: items) else { return nil }
        let selections = items[binding.selectionKey] as? [Int: Int]
        return selections?[binding.attributeIndex]
    }

    func displayText(for selectedIndex: Int?) -> String {
        if let index = selectedIndex, options.indices.contains(index) {
            let option = options[index]
            if isOptionDisabled(at: index) {
                return unavailableValue ?? option.label ?? ""
            }
            return option.label ?? ""
        }
        return placeholderValue ?? attributeLabel ?? ""
    }

    func selectItem(at index: Int) {
        guard let layoutState else { return }
        var items = layoutState.items
        guard let binding = binding(in: items), let group = binding.offer.catalogItemGroup,
              let attributes = group.attributes, let options = binding.attribute?.options,
              options.indices.contains(index) else { return }
        let attributeIndex = binding.attributeIndex
        let groupIds = Set(group.catalogItemIds)
        let candidateIds = groupIds.intersection(options[index].catalogItemIds ?? group.catalogItemIds)
        let candidates = (binding.offer.catalogItems ?? []).filter { candidateIds.contains($0.catalogItemId) && $0.isInStock }
        let key = binding.selectionKey
        var selections = items[key] as? [Int: Int] ?? [:]
        selections.removeValue(forKey: attributeIndex)
        var selectedIds: [Int: Set<String>] = [:]
        for (attribute, option) in selections {
            guard attributes.indices.contains(attribute), let options = attributes[attribute].options,
                  options.indices.contains(option), let ids = options[option].catalogItemIds else { continue }
            selectedIds[attribute] = Set(ids)
        }
        // Keep as many existing choices as possible, using catalog order to break ties.
        let ranked = candidates.map { item in
            (item: item, matches: selectedIds.values.filter { $0.contains(item.catalogItemId) }.count)
        }
        guard let selectedItem = ranked.max(by: { $0.matches < $1.matches })?.item else { return }
        selections = selections.filter { selectedIds[$0.key]?.contains(selectedItem.catalogItemId) ?? true }
        selections[attributeIndex] = index
        items[key] = selections
        items[LayoutState.activeCatalogItemScopeKey] = binding.scope?.id
        items[LayoutState.activeCatalogItemKey] = selectedItem
        layoutState.items = items
        eventService?.cartItemUserInteraction(catalogItem: selectedItem, action: .DropDownItemSelected, context: .CatalogDropDown)
    }

    // MARK: - Hashable

    static func == (lhs: CatalogDropdownViewModel, rhs: CatalogDropdownViewModel) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
