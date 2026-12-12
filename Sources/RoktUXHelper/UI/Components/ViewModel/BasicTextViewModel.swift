import SwiftUI
import Combine
import DcuiSchema

protocol DataBindingImplementable {
    associatedtype T: Hashable
    var dataBinding: DataBinding<T> { get }
    func updateDataBinding(dataBinding: DataBinding<T>)
}

class BasicTextViewModel: Hashable, Identifiable, ObservableObject, DataBindingImplementable {
    private var bag = Set<AnyCancellable>()

    let id: UUID = UUID()

    // `value` is used by our BNF transformer to update `dataBinding`
    private(set) var value: String?
    let catalogItemContext: CatalogItemContext?
    let textExpansion: BNFPlacementTextBudget.Field?
    private let styledDisplay: BNFPlacementTextBudget.Reservation?
    private let stateDisplay: BNFPlacementTextBudget.Reservation?
    private let rendersInline: Bool
    private(set) var dataBinding: DataBinding<String> = .value("")

    // Post-mapper text retained as the template for reactive catalog-runtime resolution. Mappers
    // resolve their own namespaces and write the partially-resolved text here; on every
    // `LayoutState.itemsPublisher` emission we re-resolve `%^DATA.catalogRuntime.<key>^%`
    // against the latest catalog-runtime dictionary so live values from the host SDK appear
    // without re-running the layout transformer.
    private var postMapperTemplate: String?
    private var hasReportedTruncation = false
    private var budgetRefundObserver: AnyCancellable?
    private var refusedRuntimeLimit: Int?

    // extracted data from `dataBinding` that's published externally
    @LazyPublished var boundValue = ""
    @LazyPublished private(set) var stateReplacedText = ""
    // `boundValue` before the style's text transform. Each style change transforms this,
    // so it never re-transforms the previous style's output.
    private var untransformedValue: String

    @LazyPublished var styleState = StyleState.default
    @LazyPublished var breakpointIndex = 0
    var currentStylingProperties: BasicTextStyle? {
        stylingProperties(for: styleState, breakpointIndex: breakpointIndex)
    }

    private func stylingProperties(for styleState: StyleState, breakpointIndex: Int) -> BasicTextStyle? {
        switch styleState {
        case .hovered:
            return hoveredStyle?.count ?? -1 > breakpointIndex ? hoveredStyle?[breakpointIndex] : nil
        case .pressed:
            return pressedStyle?.count ?? -1 > breakpointIndex ? pressedStyle?[breakpointIndex] : nil
        case .disabled:
            return disabledStyle?.count ?? -1 > breakpointIndex ? disabledStyle?[breakpointIndex] : nil
        default:
            return defaultStyle?.count ?? -1 > breakpointIndex ? defaultStyle?[breakpointIndex] : nil
        }
    }

    let defaultStyle: [BasicTextStyle]?
    let pressedStyle: [BasicTextStyle]?
    let hoveredStyle: [BasicTextStyle]?
    let disabledStyle: [BasicTextStyle]?
    weak var layoutState: (any LayoutStateRepresenting)?
    weak var diagnosticService: DiagnosticServicing?
    // this closure performs the STATE-based data expansion (eg. progress indicator component owning a rich text child)
    private var stateDataExpansionClosure: ((String?) -> String?)?
    private var cancellable: AnyCancellable?

    var imageLoader: RoktUXImageLoader? {
        layoutState?.imageLoader
    }

    var currentIndex: Binding<Int> = .constant(0)
    var viewableItems: Binding<Int> = .constant(1)

    var totalOffer: Int {
        catalogItemContext?.totalOffers ?? layoutState?.items[LayoutState.totalItemsKey] as? Int ?? 1
    }

    init(
        value: String?,
        defaultStyle: [BasicTextStyle]?,
        pressedStyle: [BasicTextStyle]?,
        hoveredStyle: [BasicTextStyle]?,
        disabledStyle: [BasicTextStyle]?,
        stateDataExpansionClosure: ((String?) -> String?)? = nil,
        layoutState: (any LayoutStateRepresenting)?,
        diagnosticService: DiagnosticServicing?,
        catalogItemContext: CatalogItemContext? = nil,
        textBudget: BNFPlacementTextBudget? = nil,
        rendersInline: Bool = false
    ) {
        self.value = value
        self.catalogItemContext = catalogItemContext
        textExpansion = textBudget.map { BNFPlacementTextBudget.Field($0) }
        styledDisplay = rendersInline ? nil : textBudget.map { BNFPlacementTextBudget.Reservation($0) }
        stateDisplay = textBudget.map { BNFPlacementTextBudget.Reservation($0) }
        self.rendersInline = rendersInline

        self.boundValue = value ?? ""
        self.untransformedValue = value ?? ""

        self.defaultStyle = defaultStyle
        self.pressedStyle = pressedStyle
        self.hoveredStyle = hoveredStyle
        self.disabledStyle = disabledStyle

        self.stateDataExpansionClosure = stateDataExpansionClosure
        self.layoutState = layoutState
        self.diagnosticService = diagnosticService
        self.viewableItems = catalogItemContext == nil
            ? layoutState?.items[LayoutState.viewableItemsKey] as? Binding<Int> ?? .constant(1) : .constant(1)
        self.currentIndex = catalogItemContext.map { Binding<Int>.constant($0.offerIndex) }
            ?? layoutState?.items[LayoutState.currentProgressKey] as? Binding<Int> ?? .constant(0)
        performStyleStateBinding()

        cancellable = layoutState?.itemsPublisher.sink { [weak self] newValue in
            guard let self else { return }
            self.viewableItems = self.catalogItemContext == nil
                ? newValue[LayoutState.viewableItemsKey] as? Binding<Int> ?? .constant(1) : .constant(1)
            self.currentIndex = self.catalogItemContext.map { Binding<Int>.constant($0.offerIndex) }
                ?? newValue[LayoutState.currentProgressKey] as? Binding<Int> ?? .constant(0)
            // Re-resolve `%^DATA.catalogRuntime.<key>^%` against the latest catalog-runtime dict so the
            // confirmation screen picks up subtotal/tax/shipping/total values pushed at runtime.
            self.reapplyCatalogRuntimeResolution()
        }
    }

    deinit {
        cancellable?.cancel()
        budgetRefundObserver?.cancel()
        bag.removeAll()
    }

    func updateDataBinding(dataBinding: DataBinding<String>) {
        self.dataBinding = dataBinding
        if case .value(let v) = dataBinding {
            postMapperTemplate = v
        } else {
            postMapperTemplate = nil
            refusedRuntimeLimit = nil
            updateBudgetRefundObserver()
            if let textExpansion {
                _ = textExpansion.template.retainDisplay(length: 0, baseLength: 0, replacing: textExpansion.runtime)
            }
            _ = stateDisplay?.retainDisplay(length: 0, baseLength: 0, replacing: styledDisplay)
        }
        runDataExpansion()
    }

    /// Template text for chained mappers: the post-previous-mapper output if any mapper has
    /// already written to `dataBinding`, otherwise the raw template. Distinguishes "no prior
    /// mapping" (postMapperTemplate == nil) from "prior mapping resolved to empty"
    /// (postMapperTemplate == ""), so an empty mapper output is preserved instead of
    /// reintroducing the raw placeholders for a later finalize pass to zero the line.
    var currentTemplateText: String {
        postMapperTemplate ?? value ?? ""
    }

    var inlineResolvedValue: String {
        if case .value = dataBinding {
            // Use the output charged by the latest binding update, not a second resolution.
            return postMapperTemplate == nil ? applyCatalogRuntimeResolution(to: currentTemplateText) : untransformedValue
        }
        return boundValue
    }

    private func runDataExpansion() {
        switch dataBinding {
        case .value(let data):
            boundValue = applyCatalogRuntimeResolution(to: data)
        case .state(let data):
            var isStateIndicatorPosition = false

            // if the input is `%^STATE.IndicatorPosition^%`, associated value `data` = `IndicatorPosition`
            if DataBindingStateKeys.isValidKey(data) {
                isStateIndicatorPosition = true
            }

            // if the input is `%^STATE.IndicatorPosition^%`, becomes `IndicatorPosition`
            // if the input is `Hello`, becomes `Hello`
            boundValue = data

            // perform data expansion on initialiser argument `value` if the DataBinding is STATE
            processStateValue(value, isStateIndicatorPosition: isStateIndicatorPosition)
        }

        updateBoundValueWithStyling()
    }

    private func reapplyCatalogRuntimeResolution() {
        guard let template = postMapperTemplate else {
            refreshStateDisplay()
            return
        }
        boundValue = applyCatalogRuntimeResolution(to: template)
        updateBoundValueWithStyling()
    }

    private func retryAfterBudgetRefund() {
        guard let refusedRuntimeLimit, let template = postMapperTemplate, let runtime = textExpansion?.runtime else {
            updateBudgetRefundObserver()
            return
        }
        let displays = [styledDisplay, stateDisplay].compactMap { $0 }
        if runtime.expansionLimit(baseLength: template.utf16.count, replacingDisplays: displays) > refusedRuntimeLimit {
            reapplyCatalogRuntimeResolution()
        }
    }

    private func updateBudgetRefundObserver() {
        if refusedRuntimeLimit != nil {
            if budgetRefundObserver == nil {
                budgetRefundObserver = textExpansion?.runtime.refunds.sink { [weak self] in
                    self?.retryAfterBudgetRefund()
                }
                // The placement may have refunded space before the observer was installed.
                DispatchQueue.main.async { [weak self] in self?.retryAfterBudgetRefund() }
            }
        } else {
            budgetRefundObserver = nil
        }
    }

    func expandMappedText(_ expand: (Int) -> BNFExpander.Result) -> BNFExpander.Result {
        textExpansion?.template.expand(base: value ?? "", expand) ?? expand(BNFExpansionLimits.maxExpandedLength)
    }

    private func applyCatalogRuntimeResolution(to text: String) -> String {
        let data = layoutState?.items[LayoutState.catalogRuntimeDataKey] as? [String: String]
        var attemptLimit: Int?
        func expand(_ limit: Int) -> BNFExpander.Result {
            attemptLimit = limit
            return CatalogRuntimePlaceholderResolver.expand(text: text, catalogRuntimeData: data, maxLength: limit)
        }
        let displays = [styledDisplay, stateDisplay].compactMap { $0 }
        let expansion = textExpansion?.runtime.expand(
            base: text, replacingDisplays: displays, currentText: untransformedValue, expand
        ) ?? expand(BNFExpansionLimits.maxExpandedLength)
        refusedRuntimeLimit = expansion.truncation == .expandedLength && textExpansion != nil ? attemptLimit : nil
        updateBudgetRefundObserver()
        reportExpansionTruncation(expansion.truncation)
        return expansion.text
    }

    /// Sends one diagnostic per text node the first time any expansion pass truncates it, so a
    /// node re-resolved on every layout-state change does not repeat the event.
    func reportExpansionTruncation(_ truncation: BNFExpander.Truncation?) {
        guard let truncation, !hasReportedTruncation else { return }
        hasReportedTruncation = true
        BNFExpander.reportTruncation(truncation, to: diagnosticService)
    }

    /// Called by the layout transformer after every mapper has had its turn. Substitutes
    /// `|` defaults for any placeholder no mapper claimed, and zeroes the line if a
    /// mandatory placeholder is still unresolved. Deferred namespaces (`DATA.catalogRuntime`,
    /// `STATE.*`) are left intact.
    func finalizePlaceholders() {
        guard let template = postMapperTemplate else { return }
        let expansion = expandMappedText { limit in
            OrphanedPlaceholderResolver.expand(text: template, maxLength: limit) ?? .init(text: "", truncation: nil)
        }
        reportExpansionTruncation(expansion.truncation)
        updateDataBinding(dataBinding: .value(expansion.text))
    }

    // update the text to display if State changes
    private func performStyleStateBinding() {
        // The publishers emit before the backing storage changes, so use the emitted value.
        $styleState.sink { [weak self] styleState in
            guard let self else { return }
            self.applyTextTransform(for: styleState, breakpointIndex: self.breakpointIndex)
        }
        .store(in: &bag)
        $breakpointIndex.dropFirst().sink { [weak self] breakpointIndex in
            guard let self else { return }
            self.applyTextTransform(for: self.styleState, breakpointIndex: breakpointIndex)
        }
        .store(in: &bag)
    }

    // only runs if the DataBinding is STATE. this is where we do a STATE operation (eg. adding + 1)
    func processStateValue(_ value: String?, isStateIndicatorPosition: Bool) {
        guard isStateIndicatorPosition,
              let stateDataExpansionClosure,
              let expandedValue = stateDataExpansionClosure(value)
        else { return }

        boundValue = expandedValue
    }

    /// Call after writing new, untransformed text to `boundValue`.
    private func updateBoundValueWithStyling() {
        untransformedValue = boundValue
        applyTextTransform(for: styleState, breakpointIndex: breakpointIndex)
    }

    private func applyTextTransform(for styleState: StyleState, breakpointIndex: Int) {
        guard !rendersInline else {
            boundValue = untransformedValue
            stateReplacedText = ""
            return
        }
        let styled = Self.transform(
            untransformedValue,
            using: stylingProperties(for: styleState, breakpointIndex: breakpointIndex)?.text?.textTransform
        )
        boundValue = Self.admitDisplay(styled, fallback: untransformedValue,
                                       baseLength: untransformedValue.utf16.count, using: styledDisplay)
            ?? untransformedValue
        refreshStateDisplay()
    }

    func refreshStateDisplay(currentIndex: Int? = nil, viewableItems: Int? = nil) {
        guard !rendersInline else {
            stateReplacedText = ""
            return
        }
        let resolvedIndex = currentIndex ?? self.currentIndex.wrappedValue
        let resolvedViewable = viewableItems ?? self.viewableItems.wrappedValue
        let pages = Int(ceil(Double(totalOffer)/Double(max(1, resolvedViewable))))
        stateReplacedText = resolveDisplay(
            boundValue,
            currentOffer: "\(resolvedIndex + 1)",
            totalOffers: "\(pages)",
            style: nil
        )
    }

    func inlineDisplay(currentOffer: String, totalOffers: String, style: TextTransform?) -> String {
        resolveDisplay(inlineResolvedValue, currentOffer: currentOffer, totalOffers: totalOffers, style: style)
    }

    private func resolveDisplay(_ base: String, currentOffer: String, totalOffers: String, style: TextTransform?) -> String {
        let baseLength = base.utf16.count
        let limit = stateDisplay?.displayLimit(baseLength: baseLength) ?? BNFExpansionLimits.maxExpandedLength
        func replaceStates(maxLength: Int) -> String {
            TextComponentBNFHelper.replaceStates(base, currentOffer: currentOffer,
                                                 totalOffers: totalOffers, maxLength: maxLength)
        }
        let resolved = replaceStates(maxLength: limit)
        let styled = Self.transform(resolved, using: style)
        return Self.admitDisplay(styled, fallback: resolved, baseLength: baseLength, using: stateDisplay)
            ?? replaceStates(maxLength: baseLength)
    }

    private static func admitDisplay(_ styled: String, fallback: String, baseLength: Int,
                                     using reservation: BNFPlacementTextBudget.Reservation?) -> String? {
        guard let reservation else { return styled }
        if reservation.retainDisplay(length: styled.utf16.count, baseLength: baseLength) { return styled }
        if reservation.retainDisplay(length: fallback.utf16.count, baseLength: baseLength) { return fallback }
        _ = reservation.retainDisplay(length: baseLength, baseLength: baseLength)
        return nil
    }

    static func transform(_ value: String, using transform: TextTransform?) -> String {
        switch transform {
        case .uppercase:
            return value.uppercased()
        case .lowercase:
            return value.lowercased()
        case .capitalize:
            var inWord = false
            return capitalize(value, inWord: &inWord)
        default: return value
        }
    }

    /// Transforms one piece of a longer text. `inWord` says whether the text before
    /// `value` ended inside a word and is advanced past `value`, so a word split
    /// across pieces is capitalized once.
    static func transform(_ value: String, using transform: TextTransform?, inWord: inout Bool) -> String {
        if transform == .capitalize {
            return capitalize(value, inWord: &inWord)
        }
        inWord = value.reduce(inWord) { continuesWord($1, inWord: $0) }
        return Self.transform(value, using: transform)
    }

    /// Matches CSS: capitalizes the first letter of each word and keeps the rest.
    private static func capitalize(_ value: String, inWord: inout Bool) -> String {
        var result = ""
        for character in value {
            if !inWord, character.isLetter {
                result += String(character).capitalized
            } else {
                result.append(character)
            }
            inWord = continuesWord(character, inWord: inWord)
        }
        return result
    }

    /// CSS word rule: letters, digits and "_" join a word, and an apostrophe joins one
    /// only mid-word. Anything else, including other punctuation, ends the word.
    private static func continuesWord(_ character: Character, inWord: Bool) -> Bool {
        character.isLetter || character.isNumber || character == "_"
            || (inWord && (character == "'" || character == "\u{2019}"))
    }

    func validateFont(textStyle: TextStylingProperties?) {
        if let fontFamily = textStyle?.fontFamily,
            UIFont(name: fontFamily,
                   size: CGFloat(textStyle?.fontSize ?? 17)) == nil {
            diagnosticService?.sendFontDiagnostics(fontFamily)
        }
    }
}
