import Combine
import Foundation
import DcuiSchema

/// The counter pill's conditional style: the `counterIndicator` part of the gallery's
/// `conditionalTransitions`, applied over the authored counter style while its predicates hold.
@available(iOS 15, *)
struct CatalogImageGalleryCounterTransition {
    let duration: TimeInterval
    let style: CatalogImageGalleryCounterIndicatorStyles
    let predicates: [WhenPredicate]

    init?(_ transition: ConditionalStyleTransition<CatalogImageGalleryTransitions, WhenPredicate>?) {
        guard let transition, let style = transition.value.counterIndicator else { return nil }
        self.init(duration: Double(transition.duration)/1000.0, style: style, predicates: transition.predicates)
    }

    init(duration: TimeInterval, style: CatalogImageGalleryCounterIndicatorStyles, predicates: [WhenPredicate]) {
        self.duration = duration
        self.style = style
        self.predicates = predicates
    }
}

/// Works out whether the counter's conditional style applies, the way `RowViewModel` does for a row:
/// it re-checks the predicates whenever the layout state changes, and when the gallery's width changes.
@available(iOS 15, *)
final class GalleryCounterTransitionViewModel: ObservableObject, PredicateHandling {
    weak var layoutState: (any LayoutStateRepresenting)?
    let transition: CatalogImageGalleryCounterTransition?
    let globalBreakPoints: BreakPoint?
    let offers: [OfferModel?]
    /// The catalog item card and offer the gallery sits in, so placeholder and creative-copy
    /// predicates resolve against them rather than the layout's current offer.
    let catalogItemContext: CatalogItemContext?
    let predicateOfferIndex: Int?
    var componentConfig: ComponentConfig?
    var cancellable: AnyCancellable?
    let placeholderPredicateCache: PlaceholderPredicateCache?

    var predicates: [WhenPredicate]? { transition?.predicates }

    var width: CGFloat = 0 {
        didSet {
            guard width != oldValue else { return }
            refresh()
        }
    }

    /// True while the conditional style applies.
    @Published var animate: Bool = false

    init(
        transition: CatalogImageGalleryCounterTransition?,
        layoutState: (any LayoutStateRepresenting)?,
        globalBreakPoints: BreakPoint?,
        offers: [OfferModel?],
        catalogItemContext: CatalogItemContext? = nil,
        predicateOfferIndex: Int? = nil
    ) {
        self.transition = transition
        self.layoutState = layoutState
        self.globalBreakPoints = globalBreakPoints
        self.offers = transition == nil ? [] : offers
        self.catalogItemContext = transition == nil ? nil : catalogItemContext
        self.predicateOfferIndex = transition == nil ? nil : predicateOfferIndex
        self.placeholderPredicateCache = PlaceholderPredicateCache.make(for: transition?.predicates)

        guard transition != nil else { return }
        refresh()
        cancellable = layoutState?.itemsPublisher
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
    }

    func refresh() {
        let applies = transition != nil && shouldApply()
        if animate != applies {
            animate = applies
        }
    }

    deinit {
        cancellable?.cancel()
        cancellable = nil
    }
}

@available(iOS 13, *)
extension CatalogImageGalleryCounterIndicatorStyles {
    /// `style` with every property `diff` sets replacing its own, property by property, as
    /// `BaseStyles.union` does for other components.
    static func union(
        _ style: CatalogImageGalleryCounterIndicatorStyles?,
        diff: CatalogImageGalleryCounterIndicatorStyles?
    ) -> CatalogImageGalleryCounterIndicatorStyles? {
        guard let diff else { return style }
        return CatalogImageGalleryCounterIndicatorStyles(
            container: try? StyleTransformer.updatedContainer(style?.container, newStyle: diff.container),
            background: try? StyleTransformer.updatedBackground(style?.background, newStyle: diff.background),
            border: try? StyleTransformer.updatedBorder(style?.border, newStyle: diff.border),
            dimension: StyleTransformer.updatedDimension(style?.dimension, newStyle: diff.dimension),
            spacing: StyleTransformer.updatedSpacing(style?.spacing, newStyle: diff.spacing),
            text: try? StyleTransformer.updatedText(style?.text, newStyle: diff.text)
        )
    }
}
