import SwiftUI
import Combine
import DcuiSchema

class RichTextViewModel: Hashable, Identifiable, ObservableObject, ScreenSizeAdaptive {
    // `value` is used by our BNF transformer to update `dataBinding`
    private(set) var value: String?
    let catalogItemContext: CatalogItemContext?
    private let textExpansion: BNFPlacementTextBudget.Field?
    private let attributedDisplay: BNFPlacementTextBudget.Reservation?
    private let plainDisplay: BNFPlacementTextBudget.Reservation?
    private let authoredLength: Int
    private(set) var dataBinding: DataBinding = .value("")
    // Post-mapper text retained as the template for reactive `%^DATA.catalogRuntime.<key>^%`
    // resolution. See `BasicTextViewModel` for the same pattern.
    private var postMapperTemplate: String?
    private var hasReportedTruncation = false
    private struct RenderRequest {
        var colorScheme: ColorScheme?
    }

    private let renderRequestLock = NSLock()
    private var pendingRender: RenderRequest?
    // Read and written only on the main render queue.
    private var lastRenderColorScheme: ColorScheme?
    private var bag = Set<AnyCancellable>()
    private var budgetRefundObserver: AnyCancellable?
    private var refusedDisplayLimit: Int?
    private var refusedPlainDisplayLimit: Int?
    private var refusedRuntimeLimit: Int?
    private var refusedMappingLimit: Int?
    private var retryableMappingBase: String?
    private var retryableMappingSteps: [(String, Int) -> BNFExpander.Result] = []
    private weak var transferredMappingReservation: BNFPlacementTextBudget.Reservation?
    // this closure performs the STATE-based data expansion (eg. progress indicator component owning a rich text child)
    private var stateDataExpansionClosure: ((String?) -> String?)?
    private weak var eventService: EventDiagnosticServicing?

    let id: UUID = UUID()
    private(set) var defaultStyle: [RichTextStyle]?
    let linkStyle: [InLineTextStyle]?
    let openLinks: LinkOpenTarget?
    weak var layoutState: (any LayoutStateRepresenting)?

    // extracted data from `dataBinding` that's published externally
    @LazyPublished var boundValue = ""
    @LazyPublished var breakpointIndex = 0
    @LazyPublished var breakpointLinkIndex = 0
    @LazyPublished var attributedString = NSAttributedString("")
    /// Cached plain-text fallback shown while waiting for the attributed render.
    @LazyPublished private(set) var stateReplacedText = ""
    @LazyPublished private(set) var styleVersion = 0

    var imageLoader: RoktUXImageLoader? {
        layoutState?.imageLoader
    }

    var viewableItems: Binding<Int>
    var currentIndex: Binding<Int>
    var totalOffer: Int {
        catalogItemContext?.totalOffers ?? layoutState?.items[LayoutState.totalItemsKey] as? Int ?? 1
    }
    private var cancellable: AnyCancellable?

    var totalPages: Int {
        return Int(ceil(Double(totalOffer)/Double(viewableItems.wrappedValue)))
    }

    var stateReplacedAttributedString: NSAttributedString {
        TextComponentBNFHelper.replaceStates(attributedString,
                                             currentOffer: "\(currentIndex.wrappedValue + 1)",
                                             totalOffers: "\(totalPages)")
    }

    private var stateResolvedPlainText: String {
        TextComponentBNFHelper.replaceStates(boundValue,
                                             currentOffer: "\(currentIndex.wrappedValue + 1)",
                                             totalOffers: "\(totalPages)")
    }

    // Checking visibility must not reserve space for a fallback that is not displayed.
    var hasDisplayText: Bool { !stateResolvedPlainText.isEmpty }

    func refreshPlainTextIfNeeded(
        breakpointIndex: Int? = nil,
        currentIndex: Int? = nil,
        viewableItems: Int? = nil
    ) {
        guard attributedString.length == 0 else { return }
        refreshPlainText(
            breakpointIndex: breakpointIndex,
            currentIndex: currentIndex,
            viewableItems: viewableItems
        )
    }

    private func refreshPlainText(
        replacing previous: BNFPlacementTextBudget.Reservation? = nil,
        breakpointIndex: Int? = nil,
        currentIndex: Int? = nil,
        viewableItems: Int? = nil
    ) {
        guard !boundValue.isEmpty else {
            refusedPlainDisplayLimit = nil
            _ = plainDisplay?.retainDisplay(length: 0, baseLength: 0, replacing: previous)
            stateReplacedText = ""
            updateBudgetRefundObserver()
            return
        }
        let resolvedBreakpoint = breakpointIndex ?? self.breakpointIndex
        let resolvedIndex = currentIndex ?? self.currentIndex.wrappedValue
        let resolvedViewable = viewableItems ?? self.viewableItems.wrappedValue
        let pages = Int(ceil(Double(totalOffer)/Double(max(1, resolvedViewable))))
        let text = TextComponentBNFHelper.replaceStates(
            boundValue,
            currentOffer: "\(resolvedIndex + 1)",
            totalOffers: "\(pages)"
        )
        guard !Self.mightContainMarkup(text) else {
            refusedPlainDisplayLimit = nil
            _ = plainDisplay?.retainDisplay(length: 0, baseLength: 0, replacing: previous)
            stateReplacedText = ""
            updateBudgetRefundObserver()
            return
        }
        let styled = BasicTextViewModel.transform(
            text,
            using: breakpointDefaultStyle(at: resolvedBreakpoint)?.text?.textTransform
        )
        guard let plainDisplay else {
            refusedPlainDisplayLimit = nil
            stateReplacedText = styled
            return
        }
        let baseLength = displayBaseLength
        let limit = plainDisplay.displayLimit(baseLength: baseLength, replacing: previous)
        if plainDisplay.retainDisplay(length: styled.utf16.count, baseLength: baseLength, replacing: previous) {
            refusedPlainDisplayLimit = nil
            stateReplacedText = styled
        } else if plainDisplay.retainDisplay(length: text.utf16.count, baseLength: baseLength, replacing: previous) {
            refusedPlainDisplayLimit = limit
            stateReplacedText = text
        } else {
            _ = plainDisplay.retainDisplay(length: 0, baseLength: 0, replacing: previous)
            refusedPlainDisplayLimit = limit
            stateReplacedText = ""
        }
        updateBudgetRefundObserver()
    }

    private func breakpointDefaultStyle(at index: Int) -> RichTextStyle? {
        guard let defaultStyle, !defaultStyle.isEmpty else { return nil }
        let clampedIndex = min(index, defaultStyle.count - 1)
        return clampedIndex >= 0 ? defaultStyle[clampedIndex] : nil
    }

    private var breakpointDefaultStyle: RichTextStyle? {
        breakpointDefaultStyle(at: breakpointIndex)
    }

    init(
        value: String?,
        defaultStyle: [RichTextStyle]?,
        linkStyle: [InLineTextStyle]? = nil,
        openLinks: LinkOpenTarget?,
        stateDataExpansionClosure: ((String?) -> String?)? = nil,
        layoutState: (any LayoutStateRepresenting)?,
        eventService: EventDiagnosticServicing?,
        catalogItemContext: CatalogItemContext? = nil,
        textBudget: BNFPlacementTextBudget? = nil
    ) {
        self.value = value
        self.catalogItemContext = catalogItemContext
        textExpansion = textBudget.map { BNFPlacementTextBudget.Field($0) }
        attributedDisplay = textBudget.map { BNFPlacementTextBudget.Reservation($0) }
        plainDisplay = textBudget.map { BNFPlacementTextBudget.Reservation($0) }
        authoredLength = value?.utf16.count ?? 0
        self.boundValue = value ?? ""

        self.defaultStyle = defaultStyle
        self.linkStyle = linkStyle
        self.openLinks = openLinks
        self.stateDataExpansionClosure = stateDataExpansionClosure
        self.layoutState = layoutState
        self.eventService = eventService
        self.viewableItems = catalogItemContext == nil
            ? layoutState?.items[LayoutState.viewableItemsKey] as? Binding<Int> ?? .constant(1) : .constant(1)
        self.currentIndex = catalogItemContext.map { Binding<Int>.constant($0.offerIndex) }
            ?? layoutState?.items[LayoutState.currentProgressKey] as? Binding<Int> ?? .constant(0)
        cancellable = layoutState?.itemsPublisher.sink { [weak self] newValue in
            guard let self else { return }
            self.viewableItems = self.catalogItemContext == nil
                ? newValue[LayoutState.viewableItemsKey] as? Binding<Int> ?? .constant(1) : .constant(1)
            self.currentIndex = self.catalogItemContext.map { Binding<Int>.constant($0.offerIndex) }
                ?? newValue[LayoutState.currentProgressKey] as? Binding<Int> ?? .constant(0)
            self.reapplyCatalogRuntimeResolution()
        }
        $breakpointIndex.dropFirst().sink { [weak self] breakpointIndex in
            self?.refreshPlainTextIfNeeded(breakpointIndex: breakpointIndex)
        }
        .store(in: &bag)
        refreshPlainText()
    }

    deinit {
        cancellable?.cancel()
        cancellable = nil
        budgetRefundObserver?.cancel()
        bag.removeAll()
    }

    func updateDataBinding(dataBinding: DataBinding<String>) {
        updateDataBinding(dataBinding: dataBinding, preservingRetryableMapping: false)
    }

    private func updateDataBinding(dataBinding: DataBinding<String>, preservingRetryableMapping: Bool) {
        if !preservingRetryableMapping {
            refusedMappingLimit = nil
            retryableMappingBase = nil
            retryableMappingSteps = []
            transferredMappingReservation = nil
        }
        self.dataBinding = dataBinding
        if case .value(let v) = dataBinding {
            postMapperTemplate = v
        } else {
            postMapperTemplate = nil
            refusedRuntimeLimit = nil
            if let textExpansion {
                _ = textExpansion.template.retainDisplay(length: 0, baseLength: 0, replacing: textExpansion.runtime)
            }
        }
        clearDisplay()
        runDataExpansion()
        refreshPlainText()
        transformValueToAttributedString()
    }

    /// Template text for chained mappers: the post-previous-mapper output if any mapper has
    /// already written to `dataBinding`, otherwise the raw template. Distinguishes "no prior
    /// mapping" (postMapperTemplate == nil) from "prior mapping resolved to empty"
    /// (postMapperTemplate == ""), so an empty mapper output is preserved instead of
    /// reintroducing the raw placeholders for a later finalize pass to zero the line.
    var currentTemplateText: String {
        postMapperTemplate ?? value ?? ""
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

    }

    private func reapplyCatalogRuntimeResolution() {
        if let template = postMapperTemplate {
            let previousLimit = refusedRuntimeLimit
            let resolved = applyCatalogRuntimeResolution(to: template, replacingDisplay: true)
            // HTML source can differ even when Swift strings are canonically equivalent.
            if !resolved.utf8.elementsEqual(boundValue.utf8) {
                boundValue = resolved
                refreshPlainTextIfNeeded()
                transformValueToAttributedString()
                return
            }
            if previousLimit != refusedRuntimeLimit {
                refreshPlainTextIfNeeded()
                transformValueToAttributedString()
                return
            }
        }
        refreshPlainTextIfNeeded()
        retryDisplayIfRoomReturned()
    }

    private func retryAfterBudgetRefund() {
        if let refusedMappingLimit, let base = retryableMappingBase, !retryableMappingSteps.isEmpty,
           let template = textExpansion?.template,
           template.expansionLimit(
               baseLength: authoredLength, replacingDisplays: retryMappingReservations
           ) > refusedMappingLimit {
            retryMappedText(from: base, steps: retryableMappingSteps)
            return
        }
        if let refusedRuntimeLimit, let template = postMapperTemplate, let runtime = textExpansion?.runtime,
           runtime.expansionLimit(
               baseLength: template.utf16.count, replacingDisplays: displayReservations
           ) > refusedRuntimeLimit {
            reapplyCatalogRuntimeResolution()
        } else {
            if let refusedPlainDisplayLimit, attributedString.length == 0,
               let plainDisplay,
               plainDisplay.displayLimit(baseLength: displayBaseLength) > refusedPlainDisplayLimit {
                refreshPlainText()
            }
            retryDisplayIfRoomReturned()
        }
    }

    private func retryMappedText(from base: String, steps: [(String, Int) -> BNFExpander.Result]) {
        var current = base
        var nextRefusedLimit: Int?
        var remainingSteps: [(String, Int) -> BNFExpander.Result] = []
        for (index, step) in steps.enumerated() {
            var attemptLimit: Int?
            let expansion = expandMappedText(
                template: current,
                replacingDisplays: displayReservations,
                transferring: transferredMappingReservation
            ) { limit in
                attemptLimit = limit
                return step(current, limit)
            }
            if expansion.truncation == .expandedLength, textExpansion != nil, expansion.text.isEmpty {
                retryableMappingBase = current
                remainingSteps = Array(steps[index...])
                nextRefusedLimit = attemptLimit
                current = ""
                break
            }
            current = expansion.text
        }
        refusedMappingLimit = nextRefusedLimit
        retryableMappingSteps = remainingSteps
        if nextRefusedLimit == nil {
            retryableMappingBase = nil
            transferredMappingReservation = nil
        }
        updateDataBinding(dataBinding: .value(current), preservingRetryableMapping: nextRefusedLimit != nil)
    }

    private func updateBudgetRefundObserver() {
        if refusedDisplayLimit != nil || refusedPlainDisplayLimit != nil
            || refusedRuntimeLimit != nil || refusedMappingLimit != nil {
            if budgetRefundObserver == nil {
                budgetRefundObserver = attributedDisplay?.refunds.sink { [weak self] in
                    self?.retryAfterBudgetRefund()
                }
                // The placement may have refunded space before the render installed its observer.
                DispatchQueue.main.async { [weak self] in self?.retryAfterBudgetRefund() }
            }
        } else {
            budgetRefundObserver = nil
        }
    }

    private func retryDisplayIfRoomReturned() {
        if let refusedDisplayLimit, styledDisplayLimit > refusedDisplayLimit {
            transformValueToAttributedString()
        }
    }

    func applyMappedText(
        transferring parentReservation: BNFPlacementTextBudget.Reservation? = nil,
        _ expand: @escaping (String, Int) -> BNFExpander.Result
    ) {
        if refusedMappingLimit != nil {
            if let parentReservation { transferredMappingReservation = parentReservation }
            retryableMappingSteps.append(expand)
            return
        }
        let template = currentTemplateText
        var attemptLimit: Int?
        let expansion = expandMappedText(
            template: template,
            replacingDisplays: displayReservations,
            transferring: parentReservation
        ) { limit in
            attemptLimit = limit
            return expand(template, limit)
        }
        if expansion.truncation == .expandedLength, textExpansion != nil, expansion.text.isEmpty {
            retryableMappingBase = template
            retryableMappingSteps = [expand]
            transferredMappingReservation = parentReservation
            refusedMappingLimit = attemptLimit
        }
        updateDataBinding(dataBinding: .value(expansion.text), preservingRetryableMapping: refusedMappingLimit != nil)
        reportExpansionTruncation(expansion.truncation)
    }

    func expandMappedText(_ expand: (Int) -> BNFExpander.Result) -> BNFExpander.Result {
        expandMappedText(template: currentTemplateText, replacingDisplays: displayReservations, expand)
    }

    private func expandMappedText(
        template: String,
        replacingDisplays displays: [BNFPlacementTextBudget.Reservation] = [],
        transferring parentReservation: BNFPlacementTextBudget.Reservation? = nil,
        _ expand: (Int) -> BNFExpander.Result
    ) -> BNFExpander.Result {
        func expandWithoutPartialMarkup(_ limit: Int) -> BNFExpander.Result {
            Self.removePartialMarkup(expand(limit), template: template)
        }
        return textExpansion?.template.expand(
            base: value ?? "",
            replacingDisplays: displays,
            transferring: parentReservation,
            expandWithoutPartialMarkup
        ) ?? expandWithoutPartialMarkup(BNFExpansionLimits.maxExpandedLength)
    }

    private var displayReservations: [BNFPlacementTextBudget.Reservation] {
        [attributedDisplay, plainDisplay].compactMap { $0 }
    }

    private var retryMappingReservations: [BNFPlacementTextBudget.Reservation] {
        displayReservations + [transferredMappingReservation].compactMap { $0 }
    }

    private func applyCatalogRuntimeResolution(to text: String, replacingDisplay: Bool = false) -> String {
        let data = layoutState?.items[LayoutState.catalogRuntimeDataKey] as? [String: String]
        var attemptLimit: Int?
        func expand(_ limit: Int) -> BNFExpander.Result {
            attemptLimit = limit
            let result = CatalogRuntimePlaceholderResolver.expand(text: text, catalogRuntimeData: data, maxLength: limit)
            return Self.removePartialMarkup(result, template: text)
        }
        let expansion = textExpansion?.runtime.expand(
            base: text,
            replacingDisplays: replacingDisplay ? displayReservations : [],
            currentText: replacingDisplay ? boundValue : nil,
            expand
        ) ?? expand(BNFExpansionLimits.maxExpandedLength)
        refusedRuntimeLimit = expansion.truncation == .expandedLength && textExpansion != nil ? attemptLimit : nil
        reportExpansionTruncation(expansion.truncation)
        return expansion.text
    }

    static func mightContainMarkup(_ text: String, clippedUTF16Ends: Set<Int> = []) -> Bool {
        LightweightHTMLParser.containsTagOrComment(in: text, clippedUTF16Ends: clippedUTF16Ends)
            || LightweightHTMLParser.containsEntity(in: text, clippedUTF16Ends: clippedUTF16Ends)
    }

    /// A capped substitution can change an href or leave invalid markup. Plain text can
    /// keep the bounded result because there is no markup to interpret.
    static func removePartialMarkup(_ expansion: BNFExpander.Result, template: String) -> BNFExpander.Result {
        let clippedEnds = expansion.clippedUTF16Ends
        guard let truncation = expansion.truncation,
              mightContainMarkup(template) || mightContainMarkup(expansion.text, clippedUTF16Ends: clippedEnds) else {
            return expansion
        }
        return BNFExpander.Result(text: "", truncation: truncation)
    }

    /// Sends one diagnostic per text node the first time any expansion pass truncates it, so a
    /// node re-resolved on every layout-state change does not repeat the event.
    func reportExpansionTruncation(_ truncation: BNFExpander.Truncation?) {
        guard let truncation, !hasReportedTruncation else { return }
        hasReportedTruncation = true
        BNFExpander.reportTruncation(truncation, to: eventService)
    }

    /// Called by the layout transformer after every mapper has had its turn. Substitutes
    /// `|` defaults for any placeholder no mapper claimed, and zeroes the line if a
    /// mandatory placeholder is still unresolved. Deferred namespaces (`DATA.catalogRuntime`,
    /// `STATE.*`) are left intact.
    func finalizePlaceholders() {
        if refusedMappingLimit != nil {
            retryableMappingSteps.append { template, limit in
                OrphanedPlaceholderResolver.expand(text: template, maxLength: limit) ?? .init(text: "", truncation: nil)
            }
            updateBudgetRefundObserver()
            return
        }
        guard postMapperTemplate != nil else { return }
        applyMappedText { template, limit in
            OrphanedPlaceholderResolver.expand(text: template, maxLength: limit) ?? .init(text: "", truncation: nil)
        }
    }

    // only runs if the DataBinding is STATE. this is where we do a STATE operation (eg. adding + 1)
    private func processStateValue(_ value: String?, isStateIndicatorPosition: Bool) {
        guard isStateIndicatorPosition,
              let stateDataExpansionClosure,
              let expandedValue = stateDataExpansionClosure(value)
        else { return }

        boundValue = expandedValue
    }

    func transformValueToAttributedString(_ colorMode: RoktUXConfig.ColorMode?, colorScheme: ColorScheme? = nil) {
        let customColorScheme: ColorScheme = colorScheme ?? UITraitCollection.getConfigColorSchema(colorMode: colorMode)
        transformValueToAttributedString(customColorScheme)
    }

    private func transformValueToAttributedString(_ colorScheme: ColorScheme? = nil) {
        renderRequestLock.lock()
        let shouldSchedule = pendingRender == nil
        pendingRender = RenderRequest(colorScheme: colorScheme ?? pendingRender?.colorScheme)
        renderRequestLock.unlock()

        guard shouldSchedule else { return }
        DispatchQueue.main.async { [weak self] in
            self?.renderPendingRequest()
        }
    }

    private func renderPendingRequest() {
        renderRequestLock.lock()
        let request = pendingRender
        pendingRender = nil
        renderRequestLock.unlock()

        // Only consume the current binding and breakpoints, not snapshots held by callers.
        if let colorScheme = request?.colorScheme { lastRenderColorScheme = colorScheme }
        guard !boundValue.isEmpty else {
            clearDisplay()
            updateBudgetRefundObserver()
            return
        }
        let colorScheme = lastRenderColorScheme ?? UITraitCollection.getConfigColorSchema(colorMode: layoutState?.colorMode)
        lastRenderColorScheme = colorScheme
        renderAttributedString(colorScheme)
    }

    // The parser charges authored text, and the mapper/runtime reservations charge later source growth.
    private var displayBaseLength: Int {
        authoredLength + min(max(0, boundValue.utf16.count - authoredLength), textExpansion?.chargedGrowth ?? 0)
    }

    private var styledDisplayLimit: Int {
        attributedDisplay?.displayLimit(baseLength: displayBaseLength, replacing: plainDisplay) ?? .max
    }

    private func clearDisplay() {
        refusedDisplayLimit = nil
        refusedPlainDisplayLimit = nil
        _ = attributedDisplay?.retainDisplay(length: 0, baseLength: 0, replacing: plainDisplay)
        if attributedString.length > 0 { attributedString = NSAttributedString(string: "") }
        stateReplacedText = ""
    }

    private func renderAttributedString(_ colorScheme: ColorScheme) {
        let style = breakpointDefaultStyle?.text
        let shouldSelectLink = linkStyle != nil && linkStyle?.count ?? -1 > breakpointLinkIndex
        let breakpointLinkStyle = shouldSelectLink ? linkStyle?[breakpointLinkIndex] : nil
        let baseLength = displayBaseLength
        let limit = attributedDisplay?.displayLimit(baseLength: baseLength, replacing: plainDisplay) ?? .max
        var refused = false
        let rendered = boundValue.htmlToAttributedString(
            textColorHex: style?.textColor?.getAdaptiveColor(colorScheme),
            uiFont: style?.styledUIFont,
            textTransform: style?.textTransform,
            linkStyles: breakpointLinkStyle?.text,
            colorScheme: colorScheme,
            blockSpacerHeight: style?.lineHeight?.getAsScaledFontSize(),
            maximumStyledLength: limit,
            retainDisplay: { length in
                attributedDisplay?.retainDisplay(length: length, baseLength: baseLength, replacing: plainDisplay) ?? true
            },
            onOverflow: { refused = true }
        )

        // The fallback must take over the charge before observers see the empty attributed result.
        if rendered.length == 0 {
            refreshPlainText(replacing: attributedDisplay)
        } else {
            refusedPlainDisplayLimit = nil
            stateReplacedText = ""
        }
        refusedDisplayLimit = refused ? min(limit, styledDisplayLimit) : nil
        updateBudgetRefundObserver()
        attributedString = rendered
        if refused { reportExpansionTruncation(.expandedLength) }
    }

    func updateAttributedString(_ colorScheme: ColorScheme) {
        transformValueToAttributedString(colorScheme)
    }

    /// Breakpoint callbacks are deferred and must not restore an older color scheme.
    func refreshAttributedString() {
        transformValueToAttributedString()
    }

    func updateDefaultStyle(_ defaultStyle: [RichTextStyle]?, screenWidth: CGFloat? = nil) {
        let bothNil = self.defaultStyle == nil && defaultStyle == nil
        self.defaultStyle = defaultStyle
        guard !bothNil else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if let screenWidth {
                self.breakpointIndex = self.updateBreakpointIndex(for: screenWidth)
            }
            self.styleVersion &+= 1
            self.refreshPlainTextIfNeeded()
            self.refreshAttributedString()
        }
    }

    func validateFont(textStyle: TextStylingProperties?) {
        if let fontFamily = textStyle?.fontFamily,
            UIFont(name: fontFamily,
                   size: CGFloat(textStyle?.fontSize ?? 17)) == nil {
            eventService?.sendFontDiagnostics(fontFamily)
        }
    }

    func dispatchLink(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(),
              !scheme.isEmpty,
              !["javascript", "data", "file"].contains(scheme) else { return false }

        let isWebScheme = scheme == "http" || scheme == "https"
        if isWebScheme, url.host?.isEmpty != false { return false }

        let openType: RoktUXOpenURLType
        if openLinks == .passthrough {
            openType = .passthrough
        } else if isWebScheme {
            openType = .init(openLinks)
        } else {
            openType = .externally
        }

        eventService?.openURL(url: url, type: openType, completionHandler: {})
        return true
    }

    func updateBreakpointLinkIndex(for newSize: CGFloat?) -> Int {
        let linkIndex = min(layoutState?.getGlobalBreakpointIndex(newSize) ?? 0,
                            (linkStyle?.count ?? 1) - 1)
        return linkIndex >= 0 ? linkIndex : 0
    }

    func onAppear(textStyle: RichTextStyle?) {
        if attributedString.length == 0 && !hasDisplayText {
            eventService?.sendDiagnostics(message: kViewErrorCode, callStack: kInvalidHTMLFormatError)
        }
        validateFont(textStyle: textStyle?.text)
    }
}
