import Foundation
import DcuiSchema

/// Bounds how deep the layout transform is allowed to recurse.
///
/// A reference type because `LayoutTransformer` is a struct that copies itself into the escaping
/// catalog `childBuilder`, and because the depth has to survive the recursion rather than every
/// `transform` signature having to carry it.
///
/// The bound protects the rich-text pass as much as the transform itself: the transform runs on a
/// wide stack, but `AttributedStringTransformer` walks the same tree afterwards on the caller's
/// 1 MB main stack, so the tree has to be shallow enough for the narrower of the two.
///
/// One counter belongs to one transform, which runs on one thread at a time, so the count needs no
/// synchronisation.
final class LayoutDepthCounter {

    /// Far beyond any authored layout, and chosen against the narrower of the two stacks: the
    /// rich-text pass measures under ~4 KB per level, so this bound occupies roughly a quarter of a
    /// device main thread. Foundation's JSON parser independently refuses more than 512 nested
    /// containers, which caps a decodable layout at around 170 levels regardless.
    static let maxNestingDepth = 64

    private var depth = 0

    func enter() throws {
        guard depth < Self.maxNestingDepth else {
            throw LayoutTransformerError.layoutTooDeep(depth: Self.maxNestingDepth)
        }
        depth += 1
    }

    func exit() {
        depth -= 1
    }
}

struct LayoutTransformer<
    CreativeSyntaxMapper: SyntaxMapping,
    AddToCartMapper: SyntaxMapping,
    TransactionMapper: SyntaxMapping,
    Extractor: DataExtracting
>
where CreativeSyntaxMapper.Context == CreativeContext,
      AddToCartMapper.Context == CatalogItem,
      TransactionMapper.Context == TransactionData {

    /// `indirect` so the payload lives in a box and a copy is a retain rather than a ~700-byte
    /// struct copy. Every builder and every `get…` takes a `Context`, and at `-Onone` each of those
    /// argument copies is its own stack slot, so the inline representation was reserving more of
    /// the transform's frame than anything else — 31 copies of it in `transform` alone.
    indirect enum Context {
        case outer([OfferModel?])
        case inner(Inner)

        enum Inner {
            case positive(OfferModel, offerIndex: Int? = nil)
            case negative(OfferModel, offerIndex: Int? = nil)
            case generic(OfferModel?, offerIndex: Int? = nil)
            case addToCart(CatalogItem)
            case catalogItem(CatalogItemContext)
        }

        var catalogItemContext: CatalogItemContext? {
            if case .inner(.catalogItem(let context)) = self { return context }
            return nil
        }

        var offerIndex: Int? {
            switch self {
            case .inner(.generic(_, let index)), .inner(.positive(_, let index)), .inner(.negative(_, let index)):
                return index
            default: return catalogItemContext?.offerIndex
            }
        }
    }

    private final class ScopeCache {
        var scopes: [Int: CatalogTemplateScope] = [:]
    }

    let layoutPlugin: LayoutPlugin
    let layoutState: LayoutState
    private let textBudget: BNFPlacementTextBudget
    let eventService: EventDiagnosticServicing?
    let creativeMapper: CreativeSyntaxMapper
    let addToCartMapper: AddToCartMapper
    let transactionDataMapper: TransactionMapper
    let extractor: Extractor
    let depthCounter: LayoutDepthCounter
    let placementDropdowns: CatalogPlacementDropdowns
    private let offerCatalogScopes = ScopeCache()
    private let slotOffers: [OfferModel?]
    let slotsContainNewAction: Bool

    var moduleName: String? {
        layoutPlugin.slots.first?.layoutVariant?.moduleName
    }

    init(
        layoutPlugin: LayoutPlugin,
        creativeMapper: CreativeSyntaxMapper = CreativeMapper(),
        addToCartMapper: AddToCartMapper = CatalogMapper(),
        transactionDataMapper: TransactionMapper = TransactionDataMapper(),
        extractor: Extractor = CreativeDataExtractor(),
        layoutState: LayoutState = LayoutState(),
        eventService: EventDiagnosticServicing? = nil,
        depthCounter: LayoutDepthCounter = LayoutDepthCounter(),
        textBudget: BNFPlacementTextBudget = BNFPlacementTextBudget()
    ) {
        self.layoutPlugin = layoutPlugin
        self.textBudget = textBudget
        self.depthCounter = depthCounter
        self.creativeMapper = creativeMapper
        self.addToCartMapper = addToCartMapper
        self.transactionDataMapper = transactionDataMapper
        self.extractor = extractor
        self.layoutState = layoutState
        self.eventService = eventService
        slotOffers = layoutPlugin.slots.map(\.offer)
        placementDropdowns = CatalogPlacementDropdowns(slotIndexes: layoutPlugin.slots.indices.filter {
            layoutPlugin.slots[$0].layoutVariant?.layoutVariantSchema != nil
        })
        slotsContainNewAction = SchemaInteractionValidation.containsNewAction(
            in: layoutPlugin.slots.compactMap { $0.layoutVariant?.layoutVariantSchema }
        )
    }

    /// Pulls `transactionData` off the active offer (if any) so text mappers can resolve
    /// `%^DATA.transactionData.*^%` placeholders for order summaries / shipping cards.
    private var activeTransactionData: TransactionData? {
        activeOffer?.transactionData
    }

    /// The offer whose catalog template is being built, else the last offer stored in layout state.
    private var activeOffer: OfferModel? {
        layoutState.catalogTemplateScope?.offer ?? layoutState.items[LayoutState.fullOfferKey] as? OfferModel
    }

    /// The offer a catalog node belongs to: the template being built, else the offer slot it sits in.
    private func catalogScope(for context: Context) -> CatalogTemplateScope? {
        if let scope = layoutState.catalogTemplateScope { return scope }
        switch context {
        case .inner(.generic(.some(let offer), let offerIndex)),
             .inner(.positive(let offer, let offerIndex)),
             .inner(.negative(let offer, let offerIndex)):
            return cachedCatalogScope(for: offer, offerIndex: offerIndex)
        default:
            return nil
        }
    }

    private func cachedCatalogScope(for offer: OfferModel, offerIndex: Int?) -> CatalogTemplateScope {
        if let offerIndex, let cached = offerCatalogScopes.scopes[offerIndex] {
            return cached
        }
        let scope = CatalogTemplateScope(offer: offer, offerIndex: offerIndex)
        if let offerIndex {
            offerCatalogScopes.scopes[offerIndex] = scope
        }
        return scope
    }

    private func transactionData(for context: Context) -> TransactionData? {
        if let card = context.catalogItemContext { return card.offer.transactionData }
        return activeTransactionData
    }

    func transform() throws -> LayoutSchemaViewModel? {
        guard let layout = layoutPlugin.layout else { return nil}

        // The descent recurses once per nesting level and would otherwise run on the caller's
        // 1 MB main-thread stack. The call still blocks, so ordering is unchanged.
        // Nodes write layout state as they are built; batching publishes once at the end instead
        // of re-running every view model built so far on each write.
        let transformedUIModels = try WideStack.run(named: "com.rokt.layout-transform") {
            try layoutState.performBatchUpdates {
                let transformed = try transform(layout, context: .outer(slotOffers))
                let scopes = layoutState.items[LayoutState.catalogDropdownScopesKey] as? [Int: CatalogTemplateScope]
                placementDropdowns.prepare(scopes: scopes ?? [:])
                return transformed
            }
        }

        // Stays on the caller's thread: this pass reaches `UITraitCollection.current`, which is
        // main-thread only. It is kept in bounds by the depth guard instead.
        AttributedStringTransformer.convertRichTextHTMLIfExists(uiModel: transformedUIModels, config: layoutState.config)

        return transformedUIModels
    }

    func transform<T: Decodable>(_ layout: T, context: Context) throws -> LayoutSchemaViewModel {
        if let layout = layout as? LayoutSchemaModel {
            return try transform(layout, context: context)
        } else if let layout = layout as? AccessibilityGroupedLayoutChildren {
            return try transform(layout, context: context)
        } else if let layout = layout as? AccessibilityGroupedContentChildren {
            return try transform(layout, context: context)
        } else if let layout = layout as? any CatalogCardSchemaNode {
            return try withSchemaValidation { try transform(layout.commonLayout(), context: context) }
        } else {
            return .empty
        }
    }

    /// The recursive step: dispatches one layout node to the builder for its kind.
    ///
    /// This is the frame that is paid again at every level of nesting, so it holds as little as
    /// possible. It switches on `nodeKind`, which carries no payload, and the builder re-matches
    /// the node to bind its own — so neither the payloads nor the temporaries that build a view
    /// model are reserved here. Building all 31 inline reserved roughly 80 KB per level, which is
    /// what exhausted a 1 MB device main thread at a depth the schema allows.
    ///
    /// Bodies live in `LayoutTransformer+Nodes.swift`; the exhaustive switch that makes a new
    /// schema node a compile error is in `LayoutNodeKind.swift`.
    func transform(_ layout: LayoutSchemaModel, context: Context) throws -> LayoutSchemaViewModel {
        // Every nested node reaches the descent through here, so one guard bounds the whole tree.
        try depthCounter.enter()
        defer { depthCounter.exit() }

        return switch layout.nodeKind {
        case .row: try transformRow(layout, context: context)
        case .column: try transformColumn(layout, context: context)
        case .zStack: try transformZStack(layout, context: context)
        case .basicText: try transformBasicText(layout, context: context)
        case .staticImage: try transformStaticImage(layout, context: context)
        case .richText: try transformRichText(layout, context: context)
        case .dataImage: try transformDataImage(layout, context: context)
        case .progressIndicator: try transformProgressIndicator(layout, context: context)
        case .creativeResponse: try transformCreativeResponse(layout, context: context)
        case .oneByOneDistribution: try transformOneByOneDistribution(layout, context: context)
        case .overlay: try transformOverlay(layout, context: context)
        case .bottomSheet: try transformBottomSheet(layout, context: context)
        case .when: try transformWhen(layout, context: context)
        case .staticLink: try transformStaticLink(layout, context: context)
        case .closeButton: try transformCloseButton(layout, context: context)
        case .carouselDistribution: try transformCarouselDistribution(layout, context: context)
        case .groupedDistribution: try transformGroupedDistribution(layout, context: context)
        case .progressControl: try transformProgressControl(layout, context: context)
        case .accessibilityGrouped: try transformAccessibilityGrouped(layout, context: context)
        case .scrollableColumn: try transformScrollableColumn(layout, context: context)
        case .scrollableRow: try transformScrollableRow(layout, context: context)
        case .toggleButtonStateTrigger: try transformToggleButtonStateTrigger(layout, context: context)
        case .dataImageCarousel: try transformDataImageCarousel(layout, context: context)
        case .catalogStackedCollection: try transformCatalogStackedCollection(layout, context: context)
        case .catalogResponseButton: try transformCatalogResponseButton(layout, context: context)
        case .catalogDevicePayButton: try transformCatalogDevicePayButton(layout, context: context)
        case .catalogDropdown: try transformCatalogDropdown(layout, context: context)
        case .catalogImageGallery: try transformCatalogImageGallery(layout, context: context)
        case .catalogCombinedCollection: try transformCatalogCombinedCollection(layout, context: context)
        case .inlineContainer: try transformInlineContainer(layout, context: context)
        case .catalogCarouselCollection: try transformCatalogCarouselCollection(layout, context: context)
        }
    }

    func transform(
        _ layout: AccessibilityGroupedLayoutChildren,
        context: Context
    ) throws -> LayoutSchemaViewModel {
        switch layout {
        case .row(let rowModel):
                .row(try getRow(rowModel.styles, children: transformChildren(rowModel.children, context: context),
                                catalogItemContext: context.catalogItemContext))
        case .column(let columnModel):
            .column(
                try getColumn(
                    columnModel.styles,
                    children: transformChildren(columnModel.children, context: context)
                )
            )
        case .zStack(let zStackModel):
            .zStack(
                try getZStack(
                    zStackModel.styles,
                    children: transformChildren(zStackModel.children, context: context)
                )
            )
        }
    }

    /// Content inside an accessibility group. Nested rows, columns and stacks combine their own
    /// children too: a nested container that only contained them would keep its text out of the
    /// group's combined label. Other nodes render as they do anywhere else.
    func transform(
        _ layout: AccessibilityGroupedContentChildren,
        context: Context
    ) throws -> LayoutSchemaViewModel {
        // Grouped containers recurse here rather than through `transform(_: LayoutSchemaModel)`,
        // so they count toward the nesting-depth guard themselves. Leaves are counted there.
        let isContainer = switch layout {
        case .row, .column, .zStack, .when: true
        case .staticImage, .dataImage, .basicText: false
        }
        if isContainer { try depthCounter.enter() }
        defer { if isContainer { depthCounter.exit() } }

        switch layout {
        case .row(let rowModel):
            return .row(try getRow(rowModel.styles,
                                   children: transformChildren(rowModel.children, context: context),
                                   accessibilityGrouped: true,
                                   catalogItemContext: context.catalogItemContext))
        case .column(let columnModel):
            return .column(try getColumn(columnModel.styles,
                                         children: transformChildren(columnModel.children, context: context),
                                         accessibilityGrouped: true))
        case .zStack(let zStackModel):
            return .zStack(try getZStack(zStackModel.styles,
                                         children: transformChildren(zStackModel.children, context: context),
                                         accessibilityGrouped: true))
        case .when(let whenModel):
            guard whenModel.hide != .visually else {
                throw LayoutTransformerError.unsupportedFeature("accessibilityGrouped.When.hide.visually")
            }
            // Children stay grouped content, so containers under a condition combine too.
            return .when(getWhenNode(children: try transformChildren(whenModel.children, context: context),
                                     predicates: whenModel.predicates,
                                     transition: whenModel.transition,
                                     catalogItemContext: context.catalogItemContext,
                                     predicateOfferIndex: context.offerIndex))
        case .staticImage, .dataImage, .basicText:
            return try transform(layout.layoutSchemaModel, context: context)
        }
    }

    /// The descent's own step, for the case every nested layout takes.
    ///
    /// Almost every child list in the schema is `[LayoutSchemaModel]`, and overload resolution
    /// picks this one for them. It matters because it is on the recursive path: routing those
    /// children through the type-erased overload below put four more frames between one level and
    /// the next — this function, the `map` closure, `Collection.map` itself, and `transform<T>` —
    /// and every one of them was reserved again at every level of nesting. A `for` loop calling
    /// the concrete `transform` leaves two.
    func transformChildren(_ layouts: [LayoutSchemaModel]?, context: Context) throws -> [LayoutSchemaViewModel]? {
        guard let layouts else { return nil }
        var children = [LayoutSchemaViewModel]()
        children.reserveCapacity(layouts.count)
        for layout in layouts {
            children.append(try transform(layout, context: context))
        }
        return children
    }

    /// The descent's step inside an accessibility group. Grouped rows, columns and stacks can nest
    /// down to the depth cap too, so this is a second recursive path, and it gets the same concrete
    /// loop as the one above: through the type-erased overload below, `transform<T>` would add a
    /// frame at every level. `tools/frame_budget.py` measures this path alongside the main one.
    func transformChildren(
        _ layouts: [AccessibilityGroupedContentChildren]?,
        context: Context
    ) throws -> [LayoutSchemaViewModel]? {
        guard let layouts else { return nil }
        var children = [LayoutSchemaViewModel]()
        children.reserveCapacity(layouts.count)
        for layout in layouts {
            children.append(try transform(layout, context: context))
        }
        return children
    }

    /// For the remaining child types that are not `LayoutSchemaModel`: the top of an accessibility
    /// group and the catalog card nodes. Neither nests, so the extra frames it costs are paid a
    /// bounded number of times rather than once per level.
    func transformChildren<T: Decodable>(_ layouts: [T]?, context: Context) throws -> [LayoutSchemaViewModel]? {
        guard let layouts else { return nil }
        var children = [LayoutSchemaViewModel]()
        children.reserveCapacity(layouts.count)
        for layout in layouts {
            children.append(try transform(layout, context: context))
        }
        return children
    }

    private func transformOfferSlots(context: Context) throws -> [LayoutSchemaViewModel] {
        guard case .outer = context else { throw LayoutTransformerError.InvalidMapping() }
        let enclosingIndex = layoutState.nextCatalogDropdownAttributeIndex
        defer { layoutState.nextCatalogDropdownAttributeIndex = enclosingIndex }
        var templateCounts: [Int: Int] = [:]
        let children: [LayoutSchemaViewModel] = try layoutPlugin.slots.enumerated().compactMap { index, slot in
            guard let innerLayout = slot.layoutVariant?.layoutVariantSchema else { return nil }
            layoutState.nextCatalogDropdownAttributeIndex = 0
            let child = try transform(innerLayout, context: .inner(.generic(slot.offer, offerIndex: index)))
            templateCounts[index] = layoutState.nextCatalogDropdownAttributeIndex
            return child
        }
        placementDropdowns.recordDistribution(templateCounts: templateCounts)
        return children
    }

    func getOneByOne(oneByOneModel: OneByOneDistributionModel<WhenPredicate>, context: Context) throws -> OneByOneViewModel {
        let children = try transformOfferSlots(context: context)
        let updateStyles = try StyleTransformer.updatedStyles(oneByOneModel.styles?.elements?.own)
        return OneByOneViewModel(children: children,
                                 defaultStyle: updateStyles.compactMap {$0.default},
                                 transition: oneByOneModel.transition,
                                 eventService: eventService,
                                 slots: layoutPlugin.slots,
                                 layoutState: layoutState)
    }

    func getCarousel(carouselModel: CarouselDistributionModel<WhenPredicate>, context: Context) throws -> CarouselViewModel {
        let children = try transformOfferSlots(context: context)
        let updateStyles = try StyleTransformer.updatedStyles(carouselModel.styles?.elements?.own)
        return CarouselViewModel(children: children,
                                 defaultStyle: updateStyles.compactMap {$0.default},
                                 viewableItems: carouselModel.viewableItems,
                                 peekThroughSize: carouselModel.peekThroughSize,
                                 eventService: eventService,
                                 slots: layoutPlugin.slots,
                                 layoutState: layoutState)
    }

    func getGroupedDistribution(
        groupedModel: GroupedDistributionModel<WhenPredicate>,
        context: Context
    ) throws -> GroupedDistributionViewModel {
        let children = try transformOfferSlots(context: context)
        let updateStyles = try StyleTransformer.updatedStyles(groupedModel.styles?.elements?.own)
        return GroupedDistributionViewModel(children: children,
                                            defaultStyle: updateStyles.compactMap {$0.default},
                                            viewableItems: groupedModel.viewableItems,
                                            transition: groupedModel.transition,
                                            eventService: eventService,
                                            slots: layoutPlugin.slots,
                                            layoutState: layoutState)
    }

    // MARK: Component Models

    func getStaticImage(_ imageModel: StaticImageModel<WhenPredicate>) throws -> StaticImageViewModel {
        let updatedStyles = try StyleTransformer.updatedStyles(imageModel.styles?.elements?.own, transform: BaseStyles.init)
        return StaticImageViewModel(url: imageModel.url,
                                    alt: imageModel.alt,
                                    stylingProperties: updatedStyles,
                                    accessibilityHidden: imageModel.accessibilityHidden ?? false,
                                    layoutState: layoutState)
    }

    func getStaticLink(src: String,
                       open: LinkOpenTarget,
                       styles: LayoutStyle<StaticLinkElements,
                                           ConditionalStyleTransition<StaticLinkTransitions, WhenPredicate>>?,
                       children: [LayoutSchemaViewModel]?,
                       accessibilityLabel: ResolvedAccessibilityLabel? = nil) throws -> StaticLinkViewModel {
        let updateStyles = try StyleTransformer.updatedStyles(styles?.elements?.own)
        return StaticLinkViewModel(children: children,
                                   src: src,
                                   open: open,
                                   defaultStyle: updateStyles.compactMap {$0.default},
                                   pressedStyle: updateStyles.compactMap {$0.pressed},
                                   hoveredStyle: updateStyles.compactMap {$0.hovered},
                                   disabledStyle: updateStyles.compactMap {$0.disabled},
                                   layoutState: layoutState,
                                   eventService: eventService,
                                   accessibilityLabel: accessibilityLabel?.text,
                                   accessibilityLabelExpansion: accessibilityLabel?.expansion)
    }

    func getCloseButton(styles: LayoutStyle<CloseButtonElements,
                                            ConditionalStyleTransition<CloseButtonTransitions, WhenPredicate>>?,
                        children: [LayoutSchemaViewModel]?,
                        dismissalMethod: String? = nil) throws -> CloseButtonViewModel {
        let updateStyles = try StyleTransformer.updatedStyles(styles?.elements?.own)
        return CloseButtonViewModel(children: children,
                                    defaultStyle: updateStyles.compactMap {$0.default},
                                    pressedStyle: updateStyles.compactMap {$0.pressed},
                                    hoveredStyle: updateStyles.compactMap {$0.hovered},
                                    disabledStyle: updateStyles.compactMap {$0.disabled},
                                    dismissalMethod: dismissalMethod,
                                    layoutState: layoutState,
                                    eventService: eventService)
    }

    func getCatalogDropdown(
        model: CatalogDropdownModel<WhenPredicate>,
        attributeIndex: Int = 0,
        context: Context? = nil
    ) throws -> CatalogDropdownViewModel {
        let elements = model.styles?.elements
        let ownStyles = try StyleTransformer.updatedStyles(elements?.own)
        let headStyles = try StyleTransformer.updatedStyles(elements?.head)
        let iconStyles = try StyleTransformer.updatedStyles(elements?.icon)
        let optionListStyles = try StyleTransformer.updatedStyles(elements?.optionList)
        let optionStyles = try StyleTransformer.updatedStyles(elements?.option)
        let errorStyles = try StyleTransformer.updatedStyles(elements?.error)
        let placement: CatalogPlacementDropdowns?
        if case .outer = context {
            placement = placementDropdowns
        } else {
            placement = nil
        }

        return CatalogDropdownViewModel(
            ownStyles: ownStyles.isEmpty ? nil : ownStyles,
            headStyles: headStyles.isEmpty ? nil : headStyles,
            iconStyles: iconStyles.isEmpty ? nil : iconStyles,
            optionListStyles: optionListStyles.isEmpty ? nil : optionListStyles,
            optionStyles: optionStyles.isEmpty ? nil : optionStyles,
            errorStyles: errorStyles.isEmpty ? nil : errorStyles,
            placeholderValue: model.placeholderValue,
            unavailableValue: model.unavailableValue,
            validatorFieldConfig: model.validatorFieldConfig,
            a11yLabel: model.a11yLabel,
            attributeIndex: attributeIndex,
            templateScope: context.flatMap(catalogScope(for:)) ?? layoutState.catalogTemplateScope,
            placementDropdowns: placement,
            layoutState: layoutState,
            eventService: eventService
        )
    }

    func getCatalogImageGallery(
        model: CatalogImageGalleryModel<WhenPredicate>,
        context: Context
    ) throws -> CatalogImageGalleryViewModel {
        let elements = model.styles?.elements

        let ownStyles = try StyleTransformer.updatedStyles(elements?.own)
        let mainImageStyles = try StyleTransformer.updatedStyles(elements?.mainImage)
        let controlButtonStyles = try StyleTransformer.updatedStyles(elements?.controlButton)
        let indicatorStyles = try StyleTransformer.updatedStyles(elements?.indicator)
        let activeIndicatorStyles = try StyleTransformer.updatedStyles(elements?.activeIndicator)
        let seenIndicatorStyles = try StyleTransformer.updatedStyles(elements?.seenIndicator)
        let progressIndicatorContainer = try StyleTransformer.updatedStyles(elements?.progressIndicatorContainer)
        let counterIndicatorStyles = try StyleTransformer.updatedStyles(elements?.counterIndicator)

        let imageDefaultStyle = mainImageStyles.compactMap { $0.default.asDataImageStyles }
        let imagePressedStyle = mainImageStyles.compactMap { $0.pressed?.asDataImageStyles }
        let imageHoveredStyle = mainImageStyles.compactMap { $0.hovered?.asDataImageStyles }
        let imageDisabledStyle = mainImageStyles.compactMap { $0.disabled?.asDataImageStyles }

        let catalogItem: CatalogItem?
        let galleryOfferIndex: Int?
        switch context {
        case let .inner(.addToCart(item)):
            catalogItem = item
            galleryOfferIndex = layoutState.catalogTemplateScope?.offerIndex
        case .inner(.generic(let offer?, _)),
                .inner(.negative(let offer, _)),
                .inner(.positive(let offer, _)):
            catalogItem = offer.catalogItems?.first
            galleryOfferIndex = context.offerIndex
        default:
            throw LayoutTransformerError.missingData
        }
        let images = catalogItem?.images
            .sorted { $0.key < $1.key }
            .compactMap { DataImageViewModel(
                image: $0.value,
                defaultStyle: imageDefaultStyle.isEmpty ? nil : imageDefaultStyle,
                pressedStyle: imagePressedStyle.isEmpty ? nil : imagePressedStyle,
                hoveredStyle: imageHoveredStyle.isEmpty ? nil : imageHoveredStyle,
                disabledStyle: imageDisabledStyle.isEmpty ? nil : imageDisabledStyle,
                layoutState: layoutState
            ) } ?? []

        let indicatorType = model.indicatorType ?? .dots
        let showIndicators = model.showIndicators ?? (indicatorType != .counter)
        let counterTransition = showIndicators && indicatorType == .counter && images.count > 1
            ? CatalogImageGalleryCounterTransition(model.styles?.conditionalTransitions)
            : nil
        let galleryItemContext = counterTransition.flatMap { _ in
            catalogItem.flatMap { catalogItemContext(for: $0, offerIndex: galleryOfferIndex) }
        }

        return CatalogImageGalleryViewModel(
            images: images,
            defaultStyle: ownStyles.compactMap { $0.default },
            mainImageStyles: mainImageStyles.isEmpty ? nil : mainImageStyles,
            controlButtonStyles: controlButtonStyles.isEmpty ? nil : controlButtonStyles,
            indicatorStyle: indicatorStyles.isEmpty ? nil : indicatorStyles,
            activeIndicatorStyle: activeIndicatorStyles.isEmpty ? nil : activeIndicatorStyles,
            seenIndicatorStyle: seenIndicatorStyles.isEmpty ? nil : seenIndicatorStyles,
            progressIndicatorContainer: progressIndicatorContainer.isEmpty ? nil : progressIndicatorContainer,
            showIndicators: showIndicators,
            indicatorType: indicatorType,
            counterIndicatorStyles: counterIndicatorStyles.isEmpty ? nil : counterIndicatorStyles,
            counterTransition: counterTransition,
            backwardImage: model.backwardImage,
            forwardImage: model.forwardImage,
            a11yLabel: model.a11yLabel,
            layoutState: layoutState,
            eventService: eventService,
            globalBreakPoints: layoutPlugin.breakpoints,
            offers: slotOffers,
            catalogItemContext: galleryItemContext,
            predicateOfferIndex: context.offerIndex ?? galleryItemContext?.offerIndex,
            catalogItem: catalogItem
        )
    }

    /// The card of the catalog item a gallery shows, so the counter's style predicates read that
    /// item rather than whichever item is active elsewhere in the layout.
    private func catalogItemContext(for catalogItem: CatalogItem, offerIndex: Int?) -> CatalogItemContext? {
        let slots = layoutPlugin.slots
        let candidates: Range<Int>
        if let offerIndex {
            guard slots.indices.contains(offerIndex) else { return nil }
            candidates = offerIndex..<(offerIndex + 1)
        } else {
            candidates = slots.indices
        }
        for index in candidates {
            if let itemIndex = slots[index].offer?.catalogItems?.firstIndex(where: {
                $0.catalogItemId == catalogItem.catalogItemId
            }) {
                return CatalogItemContext(slots: slots, offerIndex: index, itemIndex: itemIndex)
            }
        }
        return nil
    }

    func getCatalogCombinedCollection(
        model: CatalogCombinedCollectionModel<CatalogCombinedCollectionLayoutSchemaTemplateNode, WhenPredicate>,
        context: Context
    ) throws -> CatalogCombinedCollectionViewModel {
        guard case let .inner(.generic(.some(offer), _)) = context else {
            throw LayoutTransformerError.InvalidMapping()
        }

        // Set the first catalog item as active.
        let templateScope = cachedCatalogScope(for: offer, offerIndex: context.offerIndex)
        if let firstCatalogItem = offer.catalogItems?.first {
            layoutState.publishActiveCatalogItem(firstCatalogItem, scopeId: templateScope.id)
        }

        let updateStyles = try StyleTransformer.updatedStyles(model.styles?.elements?.own)

        // Resets the dropdown counter so dropdowns inside the template get consistent indices
        // across rebuilds, then transforms the template for one catalog item.
        let buildTemplate: (CatalogItem) throws -> [LayoutSchemaViewModel] = { catalogItem in
            self.layoutState.nextCatalogDropdownAttributeIndex = 0
            let enclosingScope = self.layoutState.catalogTemplateScope
            self.layoutState.catalogTemplateScope = templateScope
            defer { self.layoutState.catalogTemplateScope = enclosingScope }
            switch model.template {
            case .column(let templateModel):
                let transformedChildren = try self.transformChildren(
                    templateModel.children,
                    context: .inner(.addToCart(catalogItem))
                )
                return [
                    .column(
                        try self.getColumn(
                            templateModel.styles,
                            children: transformedChildren
                        )
                    )
                ]
            case .row(let templateModel):
                let transformedChildren = try self.transformChildren(
                    templateModel.children,
                    context: .inner(.addToCart(catalogItem))
                )
                return [
                    .row(
                        try self.getRow(
                            templateModel.styles,
                            children: transformedChildren
                        )
                    )
                ]
            }
        }

        // The initial build already runs on the transform's wide stack and propagates failure.
        let ownedItems = offer.catalogItems ?? []
        let nextSlotIndex = layoutState.nextCatalogDropdownAttributeIndex
        let (initialChildren, initialCard) = try textBudget.buildCard {
            try ownedItems.first.map(buildTemplate) ?? []
        }
        layoutState.nextCatalogDropdownAttributeIndex = max(
            nextSlotIndex,
            layoutState.nextCatalogDropdownAttributeIndex
        )
        var activeCard = initialCard

        // The view model only passes this offer's own items. A rebuild has its own wide stack
        // and spends the outgoing card's allowance only if the replacement succeeds.
        let childBuilder: (CatalogItem) -> [LayoutSchemaViewModel]? = { catalogItem in
            let outgoingCard = activeCard
            let rebuilt = try? WideStack.run(named: "com.rokt.layout-transform") {
                let enclosingIndex = self.layoutState.nextCatalogDropdownAttributeIndex
                defer { self.layoutState.nextCatalogDropdownAttributeIndex = enclosingIndex }
                return try self.textBudget.buildCard(replacing: outgoingCard) { try buildTemplate(catalogItem) }
            }
            guard let (children, card) = rebuilt else { return nil }
            activeCard = card
            return children
        }

        var updatedItems = layoutState.items
        updatedItems[LayoutState.fullOfferKey] = offer
        updatedItems[LayoutState.fullOfferScopeKey] = templateScope
        if let offerIndex = templateScope.offerIndex {
            var scopes = updatedItems[LayoutState.catalogDropdownScopesKey] as? [Int: CatalogTemplateScope] ?? [:]
            scopes[offerIndex] = templateScope
            updatedItems[LayoutState.catalogDropdownScopesKey] = scopes
        }
        layoutState.items = updatedItems

        return CatalogCombinedCollectionViewModel(
            children: initialChildren,
            defaultStyle: updateStyles.compactMap { $0.default },
            layoutState: layoutState,
            eventService: eventService,
            ownedItems: ownedItems,
            scopeId: templateScope.id,
            childBuilder: childBuilder
        )
    }

    func getCatalogDevicePayButton(
        model: CatalogDevicePayButtonModel<LayoutSchemaModel, WhenPredicate>,
        children: [LayoutSchemaViewModel]?,
        context: Context
    ) throws -> CatalogDevicePayButtonViewModel {
        guard case let .inner(.addToCart(catalogItem)) = context else {
            throw LayoutTransformerError.InvalidMapping()
        }

        let transactionData = activeTransactionData
        let updateStyles = try StyleTransformer.updatedStyles(model.styles?.elements?.own)
        return CatalogDevicePayButtonViewModel(
            catalogItem: catalogItem,
            children: children,
            provider: model.provider,
            layoutState: layoutState,
            eventService: eventService,
            defaultStyle: updateStyles.compactMap { $0.default },
            pressedStyle: updateStyles.compactMap { $0.pressed },
            hoveredStyle: updateStyles.compactMap { $0.hovered },
            disabledStyle: updateStyles.compactMap { $0.disabled },
            validatorTriggerConfig: model.validatorTriggerConfig,
            transactionData: transactionData
        )
    }

    func getProgressControl(styles: LayoutStyle<ProgressControlElements,
                                                ConditionalStyleTransition<ProgressControlTransitions, WhenPredicate>>?,
                            direction: ProgressionDirection,
                            children: [LayoutSchemaViewModel]?) throws -> ProgressControlViewModel {
        let updateStyles = try StyleTransformer.updatedStyles(styles?.elements?.own)
        return ProgressControlViewModel(children: children,
                                        defaultStyle: updateStyles.compactMap {$0.default},
                                        pressedStyle: updateStyles.compactMap {$0.pressed},
                                        hoveredStyle: updateStyles.compactMap {$0.hovered},
                                        disabledStyle: updateStyles.compactMap {$0.disabled},
                                        direction: direction,
                                        layoutState: layoutState)
    }

    func getDataImage(_ imageModel: DataImageModel<WhenPredicate>, context: Context) throws -> DataImageViewModel {
        var creativeImage: CreativeImage?
        switch context {
        case .inner(.generic(.some(let offer), _)),
                .inner(.negative(let offer, _)),
                .inner(.positive(let offer, _)):
            creativeImage = findImage(for: imageModel.imageKey, in: offer.creative.images)
        case let .inner(.addToCart(catalogItem)):
            creativeImage = findImage(for: imageModel.imageKey, in: catalogItem.images)
        case let .inner(.catalogItem(card)):
            creativeImage = findImage(for: imageModel.imageKey, in: card.catalogItem.images)
        default:
            throw LayoutTransformerError.missingData
        }
        let updateStyles = try StyleTransformer.updatedStyles(imageModel.styles?.elements?.own)
        return DataImageViewModel(image: creativeImage,
                                  defaultStyle: updateStyles.compactMap {$0.default},
                                  pressedStyle: updateStyles.compactMap {$0.pressed},
                                  hoveredStyle: updateStyles.compactMap {$0.hovered},
                                  disabledStyle: updateStyles.compactMap {$0.disabled},
                                  accessibilityHidden: imageModel.accessibilityHidden ?? false,
                                  layoutState: layoutState)
    }

    func getBasicText(_ basicTextModel: BasicTextModel<WhenPredicate>, context: Context,
                      rendersInline: Bool = false) throws -> BasicTextViewModel {
        let updateStyles = try StyleTransformer.updatedStyles(basicTextModel.styles?.elements?.own)
        let vm = BasicTextViewModel(value: basicTextModel.value,
                                    defaultStyle: updateStyles.compactMap {$0.default},
                                    pressedStyle: updateStyles.compactMap {$0.pressed},
                                    hoveredStyle: updateStyles.compactMap {$0.hovered},
                                    disabledStyle: updateStyles.compactMap {$0.disabled},
                                    layoutState: layoutState,
                                    diagnosticService: eventService,
                                    catalogItemContext: context.catalogItemContext,
                                    textBudget: textBudget,
                                    rendersInline: rendersInline)
        if case .inner = context, let bnfContext = context.mapToCreativeContext {
            creativeMapper.map(consumer: .basicText(vm), context: bnfContext)
        }
        if let catalogItem = context.catalogItemContext?.catalogItem {
            addToCartMapper.map(consumer: .basicText(vm), context: catalogItem)
        } else if case let .inner(.addToCart(catalogItem)) = context {
            addToCartMapper.map(consumer: .basicText(vm), context: catalogItem)
        }
        let transactionData = transactionData(for: context)
        if case .inner = context, let transactionData {
            transactionDataMapper.map(consumer: .basicText(vm), context: transactionData)
        }
        // Final pass after the whole mapper chain: substitute `|` defaults for any
        // placeholder no mapper resolved, or zero the line if a mandatory orphan remains.
        vm.finalizePlaceholders()
        return vm
    }

    func getRichText(_ richTextModel: RichTextModel<WhenPredicate>, context: Context) throws -> RichTextViewModel {
        let updateStyles = try StyleTransformer.updatedStyles(richTextModel.styles?.elements?.own)
        let updateLinkStyles = try StyleTransformer.updatedStyles(richTextModel.styles?.elements?.link)
        let vm = RichTextViewModel(value: richTextModel.value,
                                   defaultStyle: updateStyles.compactMap {$0.default},
                                   linkStyle: updateLinkStyles.compactMap {$0.default},
                                   openLinks: richTextModel.openLinks,
                                   layoutState: layoutState,
                                   eventService: eventService,
                                   catalogItemContext: context.catalogItemContext,
                                   textBudget: textBudget)

        if case .inner = context, let bnfContext = context.mapToCreativeContext {
            creativeMapper.map(consumer: .richText(vm), context: bnfContext)
        }
        if let catalogItem = context.catalogItemContext?.catalogItem {
            addToCartMapper.map(consumer: .richText(vm), context: catalogItem)
        } else if case let .inner(.addToCart(catalogItem)) = context {
            addToCartMapper.map(consumer: .richText(vm), context: catalogItem)
        }
        let transactionData = transactionData(for: context)
        if case .inner = context, let transactionData {
            transactionDataMapper.map(consumer: .richText(vm), context: transactionData)
        }
        vm.finalizePlaceholders()
        return vm
    }

    func getColumn(_ styles: LayoutStyle<ColumnElements, ConditionalStyleTransition<ColumnTransitions, WhenPredicate>>?,
                   children: [LayoutSchemaViewModel]?,
                   accessibilityGrouped: Bool = false) throws -> ColumnViewModel {
        let updateStyles = try StyleTransformer.updatedStyles(styles?.elements?.own)
        return ColumnViewModel(children: children,
                               defaultStyle: updateStyles.compactMap {$0.default},
                               pressedStyle: updateStyles.compactMap {$0.pressed},
                               hoveredStyle: updateStyles.compactMap {$0.hovered},
                               disabledStyle: updateStyles.compactMap {$0.disabled},
                               accessibilityGrouped: accessibilityGrouped,
                               layoutState: layoutState)
    }

    func getScrollableColumn(_ styles: LayoutStyle<ScrollableColumnElements,
                                                   ConditionalStyleTransition<ScrollableColumnTransitions, WhenPredicate>>?,
                             children: [LayoutSchemaViewModel]?,
                             accessibilityGrouped: Bool = false) throws -> ColumnViewModel {
        let updateStyles = try StyleTransformer.updatedStyles(styles?.elements?.own)
        return ColumnViewModel(children: children,
                               defaultStyle: updateStyles.compactMap {
            StyleTransformer.convertToColumnStyles($0.default)
        },
                               pressedStyle: updateStyles.compactMap {
            StyleTransformer.convertToColumnStyles($0.pressed)
        },
                               hoveredStyle: updateStyles.compactMap {
            StyleTransformer.convertToColumnStyles($0.hovered)
        },
                               disabledStyle: updateStyles.compactMap {
            StyleTransformer.convertToColumnStyles($0.disabled)
        },
                               accessibilityGrouped: accessibilityGrouped,
                               layoutState: layoutState)
    }

    func getRow(_ styles: LayoutStyle<RowElements, ConditionalStyleTransition<RowTransitions, WhenPredicate>>?,
                children: [LayoutSchemaViewModel]?,
                accessibilityGrouped: Bool = false,
                catalogItemContext: CatalogItemContext? = nil) throws -> RowViewModel {
        let updatedStyles = try StyleTransformer.updatedStyles(styles?.elements?.own, transform: BaseStyles.init)

        return RowViewModel(
            children: children,
            stylingProperties: updatedStyles,
            animatableStyle: AnimationStyle(
                transition: styles?.conditionalTransitions,
                transform: { $0.own.map(BaseStyles.init) }
            ),
            accessibilityGrouped: accessibilityGrouped,
            layoutState: layoutState,
            predicates: styles?.conditionalTransitions?.predicates,
            globalBreakPoints: layoutPlugin.breakpoints,
            offers: slotOffers,
            catalogItemContext: catalogItemContext
        )
    }

    func getScrollableRow(_ styles: LayoutStyle<ScrollableRowElements,
                                                ConditionalStyleTransition<ScrollableRowTransitions, WhenPredicate>>?,
                          children: [LayoutSchemaViewModel]?,
                          accessibilityGrouped: Bool = false,
                          catalogItemContext: CatalogItemContext? = nil) throws -> RowViewModel {
        let updatedStyles = try StyleTransformer.updatedStyles(styles?.elements?.own, transform: BaseStyles.init)

        return RowViewModel(
            children: children,
            stylingProperties: updatedStyles,
            animatableStyle: AnimationStyle(
                transition: styles?.conditionalTransitions,
                transform: { $0.own.map(BaseStyles.init) }
            ),
            accessibilityGrouped: accessibilityGrouped,
            layoutState: layoutState,
            predicates: styles?.conditionalTransitions?.predicates,
            globalBreakPoints: layoutPlugin.breakpoints,
            offers: slotOffers,
            catalogItemContext: catalogItemContext
        )
    }

    func getZStack(_ styles: LayoutStyle<ZStackElements, ConditionalStyleTransition<ZStackTransitions, WhenPredicate>>?,
                   children: [LayoutSchemaViewModel]?,
                   accessibilityGrouped: Bool = false) throws -> ZStackViewModel {
        let updateStyles = try StyleTransformer.updatedStyles(styles?.elements?.own)
        return ZStackViewModel(children: children,
                               defaultStyle: updateStyles.compactMap {$0.default},
                               pressedStyle: updateStyles.compactMap {$0.pressed},
                               hoveredStyle: updateStyles.compactMap {$0.hovered},
                               disabledStyle: updateStyles.compactMap {$0.disabled},
                               accessibilityGrouped: accessibilityGrouped,
                               layoutState: layoutState)
    }

    func getAccessibilityGrouped(child: AccessibilityGroupedLayoutChildren,
                                 context: Context) throws -> LayoutSchemaViewModel {
        switch child {
        case .column(let columnModel):
            return .column(try getColumn(columnModel.styles,
                                         children: transformChildren(columnModel.children, context: context),
                                         accessibilityGrouped: true))
        case .row(let rowModel):
            return .row(try getRow(rowModel.styles,
                                   children: transformChildren(rowModel.children, context: context),
                                   accessibilityGrouped: true,
                                   catalogItemContext: context.catalogItemContext))
        case .zStack(let zStackModel):
            return .zStack(try getZStack(zStackModel.styles,
                                         children: transformChildren(zStackModel.children, context: context),
                                         accessibilityGrouped: true))
        }
    }

    func getOverlay(_ styles: LayoutStyle<OverlayElements,
                                          ConditionalStyleTransition<OverlayTransitions, WhenPredicate>>?,
                    allowBackdropToClose: Bool?,
                    children: [LayoutSchemaViewModel]?) throws -> OverlayViewModel {
        let updateStyles = try StyleTransformer.updatedStyles(styles?.elements?.own)
        let updateWrapperStyles = try StyleTransformer.updatedStyles(styles?.elements?.wrapper)
        return OverlayViewModel(children: children,
                                allowBackdropToClose: allowBackdropToClose,
                                defaultStyle: updateStyles.compactMap {$0.default},
                                wrapperStyle: updateWrapperStyles.compactMap {$0.default},
                                eventService: eventService,
                                layoutState: layoutState)
    }

    func getBottomSheet(_ styles: LayoutStyle<BottomSheetElements,
                                              ConditionalStyleTransition<BottomSheetTransitions, WhenPredicate>>?,
                        allowBackdropToClose: Bool?,
                        children: [LayoutSchemaViewModel]?) throws -> BottomSheetViewModel {
        let updateStyles = try StyleTransformer.updatedStyles(styles?.elements?.own)
        return BottomSheetViewModel(children: children,
                                    allowBackdropToClose: allowBackdropToClose,
                                    defaultStyle: updateStyles.compactMap {$0.default},
                                    eventService: eventService,
                                    layoutState: layoutState)
    }

    func getCreativeResponse(model: CreativeResponseModel<LayoutSchemaModel, WhenPredicate>,
                             context: Context) throws -> LayoutSchemaViewModel {
        try validateNonInteractiveChildren(model.children)
        guard case let .inner(.generic(offer, _)) = context, let offer else {
            throw LayoutTransformerError.InvalidMapping()
        }
        var updatedContext: Context
        if model.responseKey == BNFNamespace.CreativeResponseKey.positive.rawValue,
           offer.creative.responseOptionsMap?.positive != nil {
            updatedContext = .inner(.positive(offer, offerIndex: context.offerIndex))
        } else if model.responseKey == BNFNamespace.CreativeResponseKey.negative.rawValue,
                  offer.creative.responseOptionsMap?.negative != nil {
            updatedContext = .inner(.negative(offer, offerIndex: context.offerIndex))
        } else {
            return .empty
        }
        let children = try transformChildren(model.children, context: updatedContext)
        return .creativeResponse(try getCreativeResponseUIModel(responseKey: model.responseKey,
                                                                openLinks: model.openLinks,
                                                                styles: model.styles,
                                                                children: children,
                                                                offer: offer))
    }

    func getCreativeResponseUIModel(
        responseKey: String,
        openLinks: LinkOpenTarget?,
        styles: LayoutStyle<CreativeResponseElements,
                            ConditionalStyleTransition<CreativeResponseTransitions, WhenPredicate>>?,
        children: [LayoutSchemaViewModel]?,
        offer: OfferModel
    ) throws -> CreativeResponseViewModel {
        var responseOption: RoktUXResponseOption?
        var creativeResponseKey = BNFNamespace.CreativeResponseKey.positive

        if responseKey == BNFNamespace.CreativeResponseKey.positive.rawValue {
            responseOption = offer.creative.responseOptionsMap?.positive
            creativeResponseKey = .positive
        }

        if responseKey == BNFNamespace.CreativeResponseKey.negative.rawValue {
            responseOption = offer.creative.responseOptionsMap?.negative
            creativeResponseKey = .negative
        }
        let updateStyles = try StyleTransformer.updatedStyles(styles?.elements?.own)
        return CreativeResponseViewModel(children: children,
                                         responseKey: creativeResponseKey,
                                         responseOptions: responseOption,
                                         openLinks: openLinks,
                                         layoutState: layoutState,
                                         eventService: eventService,
                                         defaultStyle: updateStyles.compactMap {$0.default},
                                         pressedStyle: updateStyles.compactMap {$0.pressed},
                                         hoveredStyle: updateStyles.compactMap {$0.hovered},
                                         disabledStyle: updateStyles.compactMap {$0.disabled})
    }

    func getCatalogStackedCollectionModel(
        model: CatalogStackedCollectionModel<CatalogStackedCollectionLayoutSchemaTemplateNode, WhenPredicate>,
        context: Context,
        accessibilityGrouped: Bool = false
    ) throws -> CatalogStackedCollectionViewModel {
        guard case let .inner(.generic(.some(offer), _)) = context else {
            throw LayoutTransformerError.InvalidMapping()
        }

        let updateStyles = try StyleTransformer.updatedStyles(model.styles?.elements?.own)
        let children: [LayoutSchemaViewModel]? = try offer.catalogItems?.map { catalogItem in
            switch model.template {
            case .column(let model):
                return .column(
                    try getColumn(
                        model.styles,
                        children: transformChildren(
                            model.children,
                            context: .inner(.addToCart(catalogItem))
                        )
                    )
                )
            case .row(let model):
                return .row(
                    try getRow(
                        model.styles,
                        children: transformChildren(
                            model.children,
                            context: .inner(.addToCart(catalogItem))
                        )
                    )
                )
            }
        }
        return CatalogStackedCollectionViewModel(
            children: children,
            defaultStyle: updateStyles.compactMap {$0.default},
            layoutState: layoutState
        )
    }

    func getCatalogResponseButtonModel(
        style: LayoutStyle<
            CatalogResponseButtonElements,
            ConditionalStyleTransition<CatalogResponseButtonTransitions, WhenPredicate>
        >?,
        children: [LayoutSchemaViewModel]?,
        context: Context,
        responseKey: String? = nil,
        accessibilityLabel: String? = nil
    ) throws -> CatalogResponseButtonViewModel {
        let catalogItem: CatalogItem
        switch context {
        case .inner(.addToCart(let item)): catalogItem = item
        case .inner(.catalogItem(let card)): catalogItem = card.catalogItem
        default: throw LayoutTransformerError.InvalidMapping()
        }

        let transactionData = transactionData(for: context)
        let updateStyles = try StyleTransformer.updatedStyles(style?.elements?.own)
        let label = try resolveAccessibilityLabel(accessibilityLabel, context: context)
        let model = CatalogResponseButtonViewModel(
            catalogItem: catalogItem,
            children: children,
            layoutState: layoutState,
            eventService: eventService,
            defaultStyle: updateStyles.compactMap { $0.default },
            pressedStyle: updateStyles.compactMap { $0.pressed },
            hoveredStyle: updateStyles.compactMap { $0.hovered },
            disabledStyle: updateStyles.compactMap { $0.disabled },
            transactionData: transactionData,
            catalogItemContext: context.catalogItemContext,
            responseKey: responseKey,
            accessibilityLabel: label?.text,
            accessibilityLabelExpansion: label?.expansion
        )
        if let context = context.catalogItemContext {
            let response = CatalogProductResponseViewModel(context: context, responseKey: responseKey,
                                                           eventService: eventService, layoutState: layoutState)
            model.productResponse = { _, _ in response.handleResponse() }
        }
        return model
    }

    func getProgressIndicatorUIModel(
        _ progressIndicatorModel: ProgressIndicatorModel<WhenPredicate>,
        context: Context
    ) throws -> ProgressIndicatorViewModel {
        let updateStyles = try StyleTransformer.updatedStyles(progressIndicatorModel.styles?.elements?.own)
        let indicatorStyle = try StyleTransformer.updatedStyles(progressIndicatorModel.styles?.elements?.indicator)
        let seenIndicatorStyle = try StyleTransformer.updatedIndicatorStyles(
            indicatorStyle,
            newStyles: progressIndicatorModel.styles?.elements?.seenIndicator
        )
        // active falls back to seen (which then falls back to indicator)
        let activeIndicatorStyle = try StyleTransformer.updatedIndicatorStyles(
            seenIndicatorStyle,
            newStyles: progressIndicatorModel.styles?.elements?.activeIndicator
        )
        let vm = ProgressIndicatorViewModel(
            indicator: progressIndicatorModel.indicator,
            defaultStyle: updateStyles.compactMap {$0.default},
            indicatorStyle: indicatorStyle.compactMap {$0.default},
            activeIndicatorStyle: activeIndicatorStyle.compactMap {$0.default},
            seenIndicatorStyle: seenIndicatorStyle.compactMap {$0.default},
            startPosition: progressIndicatorModel.startPosition,
            accessibilityHidden: progressIndicatorModel.accessibilityHidden,
            layoutState: layoutState,
            eventService: eventService,
            textBudget: textBudget
        )
        if let bnfContext = context.mapToCreativeContext {
            creativeMapper.map(consumer: .progressIndicator(vm), context: bnfContext)
        } else if case let .inner(.addToCart(catalogItem)) = context {
            addToCartMapper.map(consumer: .progressIndicator(vm), context: catalogItem)
        }
        return vm
    }

    func getWhenNode(children: [LayoutSchemaViewModel]?,
                     predicates: [WhenPredicate],
                     transition: WhenTransition?,
                     catalogItemContext: CatalogItemContext? = nil,
                     predicateOfferIndex: Int? = nil) -> WhenViewModel {
        return WhenViewModel(children: children,
                             predicates: predicates,
                             transition: transition,
                             offers: slotOffers,
                             globalBreakPoints: layoutPlugin.breakpoints,
                             layoutState: layoutState,
                             catalogItemContext: catalogItemContext,
                             predicateOfferIndex: predicateOfferIndex)
    }

    func getToggleButton(customStateKey: String,
                         styles: LayoutStyle<ToggleButtonStateTriggerElements,
                                             ConditionalStyleTransition<ToggleButtonStateTriggerTransitions, WhenPredicate>>?,
                         children: [LayoutSchemaViewModel]?,
                         eventService: EventDiagnosticServicing? = nil,
                         accessibilityLabel: ResolvedAccessibilityLabel? = nil) throws -> ToggleButtonViewModel {
        let updateStyles = try StyleTransformer.updatedStyles(styles?.elements?.own)
        return ToggleButtonViewModel(children: children,
                                     customStateKey: customStateKey,
                                     defaultStyle: updateStyles.compactMap {$0.default},
                                     pressedStyle: updateStyles.compactMap {$0.pressed},
                                     hoveredStyle: updateStyles.compactMap {$0.hovered},
                                     disabledStyle: updateStyles.compactMap {$0.disabled},
                                     eventService: eventService ?? self.eventService,
                                     layoutState: layoutState,
                                     accessibilityLabel: accessibilityLabel?.text,
                                     accessibilityLabelExpansion: accessibilityLabel?.expansion)
    }

    func getDataImageCarousel(_ dataImageCarouselModel: DataImageCarouselModel<WhenPredicate>,
                              context: Context) throws -> DataImageCarouselViewModel {
        var carouselImages: [CreativeImage]?
        switch context {
        case .inner(.generic(let offer?, _)),
                .inner(.negative(let offer, _)),
                .inner(.positive(let offer, _)):
            let imageKeys = dataImageCarouselModel.imageKey.split(separator: "|").map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            carouselImages = offer.creative.images?.filter { image in
                imageKeys.contains { key in
                    image.key.contains(key)
                }
            }
            .sorted(by: { $0.key < $1.key })
            .compactMap { $0.value }
        default:
            throw LayoutTransformerError.InvalidMapping()
        }
        guard let carouselImages else { throw LayoutTransformerError.missingData }

        let ownStyle = try StyleTransformer.updatedStyles(dataImageCarouselModel.styles?.elements?.own)

        let indicatorStyle = try StyleTransformer.updatedStyles(dataImageCarouselModel.indicatorStyles)
        let seenIndicatorStyle = try StyleTransformer.updatedIndicatorStyles(
            indicatorStyle,
            newStyles: dataImageCarouselModel.seenIndicatorStyles
        )

        // active falls back to seen (which then falls back to indicator)
        let activeIndicatorStyle = try StyleTransformer.updatedIndicatorStyles(
            seenIndicatorStyle,
            newStyles: dataImageCarouselModel.activeIndicatorStyles
        )

        let indicatorContainerStyle = try StyleTransformer
            .updatedStyles(dataImageCarouselModel.progressIndicatorContainerStyles)

        let transition = dataImageCarouselModel.transition ?? .fadeInOut(CarouselFadeInOutTransitionSettings(speed: .medium))
        let indicators = dataImageCarouselModel.indicators ?? DataImageCarouselIndicators(show: true, activeIndicatorMode: .timer)

        let duration = DataImageCarouselViewModel.normalizedDuration(dataImageCarouselModel.duration)
        let indicatorViewModel: ImageCarouselIndicatorViewModel?
        if indicators.show ?? true {
            indicatorViewModel = ImageCarouselIndicatorViewModel(
                positions: carouselImages.count,
                duration: duration,
                stylingProperties: indicatorContainerStyle,
                indicatorStyle: indicatorStyle,
                seenIndicatorStyle: seenIndicatorStyle,
                activeIndicatorStyle: activeIndicatorStyle,
                layoutState: layoutState,
                shouldDisplayProgress: dataImageCarouselModel.indicators?.shouldShowProgress ?? true
            )
        } else {
            indicatorViewModel = nil
        }

        return DataImageCarouselViewModel(key: dataImageCarouselModel.imageKey,
                                          images: carouselImages,
                                          duration: duration,
                                          ownStyle: ownStyle,
                                          indicatorViewModel: indicatorViewModel,
                                          layoutState: layoutState,
                                          transition: transition.transtion)
    }

    func transformWithFallback(_ transform: () throws -> LayoutSchemaViewModel) throws -> LayoutSchemaViewModel {
        do {
           return try transform()
        } catch LayoutTransformerError.missingData {
            return .empty
        } catch {
            throw error
        }
    }

    private func findImage(for key: String, in images: [String: CreativeImage]?) -> CreativeImage? {
        guard let images, !images.isEmpty else { return nil }
        var start = key.startIndex
        while start < key.endIndex {
            let end = key[start...].firstIndex(of: "|") ?? key.endIndex
            if start < end {
                let imageKey = key[start..<end].trimmingCharacters(in: .whitespacesAndNewlines)
                if let image = images[imageKey] {
                    return image
                }
            }
            guard end < key.endIndex else { break }
            start = key.index(after: end)
        }
        return nil
    }
}

private extension LayoutTransformer.Context {
    var mapToCreativeContext: CreativeContext? {
        switch self {
        case .outer:
                .outer
        case .inner(let inner):
            switch inner {
            case .positive(let offerModel, _):
                    .positiveResponse(offerModel)
            case .negative(let offerModel, _):
                    .negativeResponse(offerModel)
            case .generic(let offerModel, _):
                    .generic(offerModel)
            case .catalogItem(let context):
                    .generic(context.offer)
            case .addToCart:
                nil
            }
        }
    }
}

private extension DataImageCarouselIndicators {
    var shouldShowProgress: Bool {
        guard let activeIndicatorMode else {
            return true
        }

        switch activeIndicatorMode {
        case .normal:
            return false
        case .timer:
            return true
        }
    }
}

private extension CarouselFadeInOutTransitionSettings {
    var doubleValue: Double {
        switch self.speed ?? .medium {
        case .fast:
            return 200
        case .medium:
            return 400
        case .slow:
            return 1000
        }
    }
}

private extension CarouselSlideInOutTransitionSettings {
    var doubleValue: Double {
        switch self.speed ?? .medium {
        case .fast:
            return 200
        case .medium:
            return 1000
        case .slow:
            return 2000
        }
    }
}

private extension CarouselTransition {
    var transtion: DataImageCarouselViewModel.Transition {
        switch self {
        case let .fadeInOut(settings):
            return .fadeInOut(settings.doubleValue)
        case let .slideInOut(settings):
            return .slideInOut(settings.doubleValue)
        }
    }
}

private extension ContainerStylingProperties {
    static func build(
        justifyContent: FlexJustification? = nil,
        alignItems: FlexAlignment? = nil,
        shadow: Shadow? = nil,
        overflow: Overflow? = nil,
        gap: Float? = nil,
        blur: Float? = nil,
        opacity: Float? = nil
    ) -> ContainerStylingProperties {
        ContainerStylingProperties(
            justifyContent: justifyContent,
            alignItems: alignItems,
            shadow: shadow,
            overflow: overflow,
            gap: gap,
            blur: blur,
            opacity: opacity
        )
    }
}

private extension BasicStateStylingBlock<DataImageCarouselIndicatorStyles> {
    static func build(
        default: DataImageCarouselIndicatorStyles,
        pressed: DataImageCarouselIndicatorStyles? = nil,
        hovered: DataImageCarouselIndicatorStyles? = nil,
        focussed: DataImageCarouselIndicatorStyles? = nil,
        disabled: DataImageCarouselIndicatorStyles? = nil
    ) -> BasicStateStylingBlock<DataImageCarouselIndicatorStyles> {
        .init(
            default: `default`,
            pressed: pressed,
            hovered: hovered,
            focussed: focussed,
            disabled: disabled
        )
    }

    static var dafaultIndicatorStyle: Self = .build(
        default: .build(
            container: .build(overflow: .hidden),
            background: .init(backgroundColor: .init(light: "#66FFFFFF", dark: nil), backgroundImage: nil),
            border: .init(BorderStylingProperties(borderRadius: 4, borderColor: nil, borderWidth: nil, borderStyle: nil)),
            dimension: .build(maxWidth: 75, width: .fixed(8), height: .fixed(8))
        )
    )

    static var dafaultActiveIndicatorStyle: Self = .build(
        default: .build(
            background: .init(backgroundColor: .init(light: "#FFFFFF", dark: nil), backgroundImage: nil),
        )
    )

    static var dafaultProgressIndicatorStyle: Self = .build(
        default: .build(
            container: .build(justifyContent: .center, alignItems: .center, gap: 2),
            dimension: .build(width: .percentage(100)),
            spacing: .init(padding: nil, margin: nil, offset: "0 -10")
        )
    )
}

private extension DataImageCarouselIndicatorStyles {
    static func build(
        container: ContainerStylingProperties? = nil,
        background: BackgroundStylingProperties? = nil,
        border: BorderStylingProperties? = nil,
        dimension: DimensionStylingProperties? = nil,
        flexChild: FlexChildStylingProperties? = nil,
        spacing: SpacingStylingProperties? = nil
    ) -> DataImageCarouselIndicatorStyles {
        .init(
            container: container,
            background: background,
            border: border,
            dimension: dimension,
            flexChild: flexChild,
            spacing: spacing
        )
    }
}

private extension DimensionStylingProperties {
    static func build(
        minWidth: Float? = nil,
        maxWidth: Float? = nil,
        width: DimensionWidthValue? = nil,
        minHeight: Float? = nil,
        maxHeight: Float? = nil,
        height: DimensionHeightValue? = nil,
        rotateZ: Float? = nil
    ) -> DimensionStylingProperties {
        .init(
            minWidth: minWidth,
            maxWidth: maxWidth,
            width: width,
            minHeight: minHeight,
            maxHeight: maxHeight,
            height: height,
            rotateZ: rotateZ
        )
    }
}

private extension DataImageCarouselModel<WhenPredicate> {
    var progressIndicatorContainerStyles: [BasicStateStylingBlock<DataImageCarouselIndicatorStyles>] {
        styles?.elements?.progressIndicatorContainer ?? [.dafaultProgressIndicatorStyle]
    }

    var activeIndicatorStyles: [BasicStateStylingBlock<DataImageCarouselIndicatorStyles>] {
        styles?.elements?.activeIndicator ?? [.dafaultActiveIndicatorStyle]
    }

    var indicatorStyles: [BasicStateStylingBlock<DataImageCarouselIndicatorStyles>] {
        styles?.elements?.indicator ?? [.dafaultIndicatorStyle]
    }

    var seenIndicatorStyles: [BasicStateStylingBlock<DataImageCarouselIndicatorStyles>]? {
        styles?.elements?.seenIndicator
    }
}
