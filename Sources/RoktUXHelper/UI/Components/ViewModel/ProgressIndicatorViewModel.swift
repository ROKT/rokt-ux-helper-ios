import SwiftUI
import DcuiSchema
import Combine

@available(iOS 15, *)
class ProgressIndicatorViewModel: Identifiable, Hashable, ObservableObject {
    enum IndicatorRole: Equatable {
        case seen
        case active
        case inactive
    }

    private struct PageTextEntry {
        var role: IndicatorRole
        let model: RichTextViewModel
    }

    let id: UUID = UUID()

    let indicator: String
    @Published private(set) var dataBinding: DataBinding = .value("")

    let defaultStyle: [ProgressIndicatorStyles]?
    let indicatorStyle: [IndicatorStyles]?
    let activeIndicatorStyle: [IndicatorStyles]?
    let seenIndicatorStyle: [IndicatorStyles]?
    let startPosition: Int32?
    let accessibilityHidden: Bool?
    weak var eventService: EventDiagnosticServicing?
    weak var layoutState: (any LayoutStateRepresenting)?
    let textBudget: BNFPlacementTextBudget?
    let textExpansion: BNFPlacementTextBudget.Reservation?
    private var budgetRefundObserver: AnyCancellable?
    private var refusedMappingLimit: Int?
    private var retryableValueResolver: ((Int) -> BNFExpander.Result)?
    private var hasReportedTruncation = false
    private var pageModels: [Int: PageTextEntry] = [:]
    var imageLoader: RoktUXImageLoader? {
        layoutState?.imageLoader
    }

    var currentIndex: Binding<Int>
    var viewableItems: Binding<Int>

    var totalOffer: Int {
        layoutState?.items[LayoutState.totalItemsKey] as? Int ?? 1
    }
    private var cancellable: AnyCancellable?

    init(
        indicator: String,
        defaultStyle: [ProgressIndicatorStyles]?,
        indicatorStyle: [IndicatorStyles]?,
        activeIndicatorStyle: [IndicatorStyles]?,
        seenIndicatorStyle: [IndicatorStyles]?,
        startPosition: Int32?,
        accessibilityHidden: Bool?,
        layoutState: any LayoutStateRepresenting,
        eventService: EventDiagnosticServicing?,
        textBudget: BNFPlacementTextBudget? = nil
    ) {
        self.indicator = indicator

        self.defaultStyle = defaultStyle
        self.indicatorStyle = indicatorStyle
        self.seenIndicatorStyle = seenIndicatorStyle
        self.activeIndicatorStyle = activeIndicatorStyle
        self.startPosition = startPosition
        self.accessibilityHidden = accessibilityHidden
        self.layoutState = layoutState
        self.eventService = eventService
        self.textBudget = textBudget
        self.textExpansion = textBudget.map { BNFPlacementTextBudget.Reservation($0) }
        self.viewableItems = layoutState.items[LayoutState.viewableItemsKey] as? Binding<Int> ?? .constant(1)
        self.currentIndex = layoutState.items[LayoutState.currentProgressKey] as? Binding<Int> ?? .constant(0)

        cancellable = layoutState.itemsPublisher.sink { [weak self] newValue in
            guard let self else { return }
            self.viewableItems = newValue[LayoutState.viewableItemsKey] as? Binding<Int> ?? .constant(1)
            self.currentIndex = newValue[LayoutState.currentProgressKey] as? Binding<Int> ?? .constant(0)
        }
    }

    deinit {
        cancellable?.cancel()
        cancellable = nil
        budgetRefundObserver?.cancel()
        budgetRefundObserver = nil
    }

    func updateDataBinding(dataBinding: DataBinding<String>) {
        switch dataBinding {
        case .state:
            refusedMappingLimit = nil
            retryableValueResolver = nil
            updateBudgetRefundObserver()
            pageModels.removeAll()
            _ = textExpansion?.retainDisplay(length: 0, baseLength: 0)
            self.dataBinding = dataBinding
        case .value(let rawText):
            let indicator = self.indicator
            applyValueBinding { limit in
                let clipped = BNFExpander.clip(rawText, baseLength: indicator.utf16.count, maxLength: limit)
                return RichTextViewModel.removePartialMarkup(clipped, template: indicator)
            }
        }
    }

    private func applyValueBinding(_ resolve: @escaping (Int) -> BNFExpander.Result) {
        budgetRefundObserver = nil
        pageModels.removeAll()
        var attemptLimit: Int?
        let expansion = expandMappedText { limit in
            attemptLimit = limit
            return resolve(limit)
        }
        let maxPassLimit = max(indicator.utf16.count, BNFExpansionLimits.maxExpandedLength)
        if expansion.truncation == .expandedLength,
           textExpansion != nil,
           let attemptLimit,
           attemptLimit < maxPassLimit {
            refusedMappingLimit = attemptLimit
            retryableValueResolver = resolve
        } else {
            refusedMappingLimit = nil
            retryableValueResolver = nil
        }
        self.dataBinding = .value(expansion.text)
        updateBudgetRefundObserver()
        reportExpansionTruncation(expansion.truncation)
    }

    private func expandMappedText(_ bound: (Int) -> BNFExpander.Result) -> BNFExpander.Result {
        textExpansion?.expand(base: indicator, bound) ?? bound(BNFExpansionLimits.maxExpandedLength)
    }

    private func retryAfterBudgetRefund() {
        guard let refusedMappingLimit,
              let resolver = retryableValueResolver,
              let textExpansion else {
            updateBudgetRefundObserver()
            return
        }
        if textExpansion.expansionLimit(baseLength: indicator.utf16.count, replacingDisplays: []) > refusedMappingLimit {
            applyValueBinding(resolver)
        }
    }

    private func updateBudgetRefundObserver() {
        if refusedMappingLimit != nil {
            if budgetRefundObserver == nil {
                budgetRefundObserver = textExpansion?.refunds.sink { [weak self] in
                    self?.retryAfterBudgetRefund()
                }
                // The placement may have refunded space before the observer was installed.
                DispatchQueue.main.async { [weak self] in self?.retryAfterBudgetRefund() }
            }
        } else {
            budgetRefundObserver = nil
        }
    }

    private func reportExpansionTruncation(_ truncation: BNFExpander.Truncation?) {
        guard let truncation, !hasReportedTruncation else { return }
        hasReportedTruncation = true
        BNFExpander.reportTruncation(truncation, to: eventService)
    }

    func indicatorStyles(for role: IndicatorRole) -> [IndicatorStyles]? {
        switch role {
        case .seen:
            return seenIndicatorStyle
        case .active:
            return activeIndicatorStyle
        case .inactive:
            return indicatorStyle
        }
    }

    func clearPageModels() {
        guard !pageModels.isEmpty else { return }
        let removed = Array(pageModels.values)
        pageModels.removeAll()
        // Release outside SwiftUI body evaluation so budget refunds never publish mid-update.
        DispatchQueue.main.async { _ = removed }
    }

    func resolvePageTextModels(
        for range: Range<Int>,
        currentIndex: Int,
        screenWidth: CGFloat? = nil
    ) -> [RichTextViewModel] {
        if !pageModels.isEmpty {
            let removed = pageModels.filter { !range.contains($0.key) }.map(\.value)
            if !removed.isEmpty {
                pageModels = pageModels.filter { range.contains($0.key) }
                // Release outside SwiftUI body evaluation so budget refunds never publish mid-update.
                DispatchQueue.main.async { _ = removed }
            }
        }

        var authoredMarkupVisibleLength: Int?
        var computedAuthoredMarkupLength = false

        return range.map { index in
            let role: IndicatorRole = index < currentIndex ? .seen : (index == currentIndex ? .active : .inactive)
            if var existing = pageModels[index] {
                if existing.role != role {
                    existing.role = role
                    existing.model.updateDefaultStyle(
                        Self.toTextStyleModel(indicatorStyles(for: role)),
                        screenWidth: screenWidth
                    )
                    pageModels[index] = existing
                }
                return existing.model
            }

            if !computedAuthoredMarkupLength {
                computedAuthoredMarkupLength = true
                if textBudget != nil,
                   case .value(let text) = dataBinding,
                   text.utf8.elementsEqual(indicator.utf8),
                   RichTextViewModel.mightContainMarkup(text) {
                    authoredMarkupVisibleLength = LightweightHTMLParser.parse(html: text, baseFont: nil).length
                }
            }

            let created = Self.createAndBindRichTextUIModel(
                value: "\(index)",
                dataBinding: dataBinding,
                defaultStyle: indicatorStyles(for: role),
                layoutState: layoutState,
                eventService: eventService,
                textBudget: textBudget,
                parentReservation: textExpansion,
                authoredMarkupVisibleLength: authoredMarkupVisibleLength
            )
            pageModels[index] = PageTextEntry(role: role, model: created)
            return created
        }
    }

    static func performDataExpansion(value: String?) -> String? {
        guard let value,
              let valueAsInt = Int(value)
        else { return value }

        return "\(valueAsInt + 1)"
    }

    private static func createAndBindRichTextUIModel(
        value: String?,
        dataBinding: DataBinding<String>,
        defaultStyle: [IndicatorStyles]?,
        layoutState: (any LayoutStateRepresenting)?,
        eventService: EventDiagnosticServicing?,
        textBudget: BNFPlacementTextBudget?,
        parentReservation: BNFPlacementTextBudget.Reservation?,
        authoredMarkupVisibleLength: Int?
    ) -> RichTextViewModel {
        let model = RichTextViewModel(
            value: value,
            defaultStyle: toTextStyleModel(defaultStyle),
            linkStyle: nil,
            openLinks: nil,
            stateDataExpansionClosure: ProgressIndicatorViewModel.performDataExpansion,
            layoutState: layoutState,
            eventService: eventService,
            textBudget: textBudget
        )

        switch dataBinding {
        case .value(let text):
            model.applyMappedText(transferring: parentReservation) { _, limit in
                if let authoredMarkupVisibleLength {
                    guard authoredMarkupVisibleLength <= limit else {
                        return BNFExpander.Result(text: "", truncation: .expandedLength)
                    }
                    return BNFExpander.Result(
                        text: text,
                        truncation: nil,
                        chargedLength: authoredMarkupVisibleLength
                    )
                }
                guard BNFExpander.fits(text, maxLength: limit) else {
                    return BNFExpander.Result(text: "", truncation: .expandedLength)
                }
                return BNFExpander.Result(text: text, truncation: nil)
            }
        case .state:
            model.updateDataBinding(dataBinding: dataBinding)
        }

        return model
    }

    private static func toTextStyleModel(_ styles: [IndicatorStyles]?) -> [RichTextStyle]? {
        guard let styles else { return nil }
        return styles.map { style in
            RichTextStyle(
                dimension: style.dimension,
                flexChild: style.flexChild,
                spacing: style.spacing,
                background: style.background,
                text: style.text
            )
        }
    }
}
