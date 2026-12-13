import Foundation
import SwiftUI
import DcuiSchema
import Combine

@available(iOS 15, *)
class WhenViewModel: Identifiable, Hashable, PredicateHandling, ObservableObject {

    let id: UUID = UUID()

    var children: [LayoutSchemaViewModel]?
    let predicates: [WhenPredicate]?
    let transition: WhenTransition?
    let offers: [OfferModel?]
    let catalogItemContext: CatalogItemContext?
    let predicateOfferIndex: Int?
    let globalBreakPoints: BreakPoint?
    weak var layoutState: (any LayoutStateRepresenting)?
    var componentConfig: ComponentConfig?
    var width: CGFloat = 0
    var cancellable: AnyCancellable?
    var placeholderResolver: PlaceholderPredicateResolver { .shared }
    let placeholderPredicateCache: PlaceholderPredicateCache?
    @Published var animate: Bool = false

    init(children: [LayoutSchemaViewModel]? = nil,
         predicates: [WhenPredicate]?,
         transition: WhenTransition?,
         offers: [OfferModel?],
         globalBreakPoints: BreakPoint?,
         layoutState: (any LayoutStateRepresenting)?,
         catalogItemContext: CatalogItemContext? = nil,
         predicateOfferIndex: Int? = nil) {
        self.children = children
        self.predicates = predicates
        self.transition = transition
        self.offers = offers
        self.globalBreakPoints = globalBreakPoints
        self.layoutState = layoutState
        self.catalogItemContext = catalogItemContext
        self.predicateOfferIndex = predicateOfferIndex
        self.placeholderPredicateCache = PlaceholderPredicateCache.make(for: predicates)

        cancellable = layoutState?.itemsPublisher
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                animate = predicates?.isEmpty == false && shouldApply()
            }
    }

    var fadeInDuration: Double {
        transition?.inTransition.map { transitions in
            transitions.compactMap {
                if case let .fadeIn(settings) = $0 {
                    return Double(settings.duration)/1000
                }
                return nil
            }
        }?.first ?? 0
    }

    var fadeOutDuration: Double {
        transition?.outTransition.map { transitions in
            transitions.compactMap {
                if case let .fadeOut(settings) = $0 {
                    return Double(settings.duration)/1000
                }
                return nil
            }
        }?.first ?? 0
    }

    deinit {
        cancellable?.cancel()
        cancellable = nil
    }
}
