import SwiftUI
import DcuiSchema
import Combine

@available(iOS 15, *)
class ProgressIndicatorViewModel: Identifiable, Hashable, ObservableObject {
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

    static func performDataExpansion(value: String?) -> String? {
        guard let value,
              let valueAsInt = Int(value)
        else { return value }

        return "\(valueAsInt + 1)"
    }
}
