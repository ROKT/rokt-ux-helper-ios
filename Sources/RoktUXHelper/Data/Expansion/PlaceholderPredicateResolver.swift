import Foundation

struct PlaceholderResolutionContext {
    let currentOffer: OfferModel?
    let totalOffers: Int
    let currentOfferIndex: Int
    let activeCatalogItem: CatalogItem?

    init(offers: [OfferModel?], currentOfferIndex: Int, activeCatalogItem: CatalogItem?) {
        self.currentOffer = offers[safe: currentOfferIndex] ?? nil
        self.totalOffers = offers.count
        self.currentOfferIndex = currentOfferIndex
        self.activeCatalogItem = activeCatalogItem
    }

    init(catalogItemContext: CatalogItemContext) {
        self.currentOffer = catalogItemContext.offer
        self.totalOffers = catalogItemContext.totalOffers
        self.currentOfferIndex = catalogItemContext.offerIndex
        self.activeCatalogItem = catalogItemContext.catalogItem
    }
}

final class PlaceholderPredicateResolver {

    static let shared = PlaceholderPredicateResolver()

    private let creativeExtractor: CreativeDataExtractor<PlaceholderValidator<DataSanitiser>>
    private let catalogExtractor: CatalogDataExtractor<PlaceholderValidator<DataSanitiser>>
    private let parser: PropertyChainDataParsing

    init(creativeExtractor: CreativeDataExtractor<PlaceholderValidator<DataSanitiser>> = CreativeDataExtractor(),
         catalogExtractor: CatalogDataExtractor<PlaceholderValidator<DataSanitiser>> = CatalogDataExtractor(),
         parser: PropertyChainDataParsing = PropertyChainDataParser()) {
        self.creativeExtractor = creativeExtractor
        self.catalogExtractor = catalogExtractor
        self.parser = parser
    }

    func resolveString(placeholder: String,
                       context: PlaceholderResolutionContext) -> String? {
        do {
            guard let extracted = try extract(placeholder: placeholder, context: context) else { return nil }
            return PlaceholderScalarCoercion.stringValue(from: extracted)
        } catch {
            return nil
        }
    }

    func resolveExists(placeholder: String,
                       context: PlaceholderResolutionContext) -> Bool {
        let parsedPlaceholder = parser.parse(propertyChain: placeholder)
        guard !parsedPlaceholder.exceededAlternativeLimit else {
            return false
        }

        for keyAndNamespace in parsedPlaceholder.parseableChains {
            do {
                switch keyAndNamespace.namespace {
                case .dataCreativeCopy, .dataCreativeLink, .dataImageCarousel:
                    guard let offer = context.currentOffer else { continue }
                    let result = try creativeExtractor.extractDataRepresentedBy(String.self,
                                                                                propertyChain: keyAndNamespace
                                                                                .withNamespaceAndOperations,
                                                                                responseKey: nil,
                                                                                from: offer)
                    return !unwrapBinding(result).isEmpty
                case .dataCatalogItem:
                    if let catalogItem = context.activeCatalogItem {
                        return try catalogExtractor.hasPresentValue(
                            propertyChain: keyAndNamespace.withNamespaceAndOperations,
                            from: catalogItem
                        )
                    }
                case .state:
                    if keyAndNamespace.key == DataBindingStateKeys.indicatorPosition {
                        let value = try keyAndNamespace.applyingTextOperations(to: String(context.currentOfferIndex))
                        return !value.isEmpty
                    }
                    if keyAndNamespace.key == DataBindingStateKeys.totalOffers {
                        let value = try keyAndNamespace.applyingTextOperations(to: String(context.totalOffers))
                        return !value.isEmpty
                    }
                case .dataCreativeResponse:
                    continue
                case .dataTransactionData, .dataCatalogRuntime:
                    continue
                }
            } catch is BNFPlaceholderError {
                continue
            } catch {
                return false
            }
        }

        if let defaultValue = parsedPlaceholder.defaultValue {
            return !defaultValue.isEmpty
        }

        return false
    }

    func resolveDecimal(placeholder: String,
                        context: PlaceholderResolutionContext) -> Decimal? {
        do {
            guard let extracted = try extract(placeholder: placeholder, context: context) else { return nil }

            if let decimalValue = extracted as? Decimal {
                return decimalValue
            }

            if let stringValue = extracted as? String {
                guard stringValue.utf8.count <= SelectDecodeLimits.maxPlaceholderValueLength else { return nil }
                return Decimal(string: stringValue)
            }

            if let intValue = extracted as? Int {
                return Decimal(intValue)
            }

            if let number = extracted as? NSNumber {
                return number.decimalValue
            }

            return nil
        } catch {
            return nil
        }
    }

    func resolveInt(placeholder: String,
                    context: PlaceholderResolutionContext) -> Int? {
        if let decimal = resolveDecimal(placeholder: placeholder, context: context) {
            return NSDecimalNumber(decimal: decimal).intValue
        }
        return nil
    }

    func resolveTextLength(placeholder: String,
                           context: PlaceholderResolutionContext) -> Int? {
        guard let rawValue = resolveString(placeholder: placeholder, context: context),
              rawValue.utf8.count <= SelectDecodeLimits.maxImageDataURILength
        else { return nil }
        return rawValue.count
    }

    func compareTextLength(placeholder: String,
                           context: PlaceholderResolutionContext,
                           against expectedLength: Int) -> ComparisonResult? {
        guard let rawValue = resolveString(placeholder: placeholder, context: context) else { return nil }
        let utf8Count = rawValue.utf8.count
        guard utf8Count <= SelectDecodeLimits.maxImageDataURILength else { return nil }
        if expectedLength < 0 {
            return .orderedDescending
        }
        if expectedLength == 0 {
            return rawValue.isEmpty ? .orderedSame : .orderedDescending
        }
        if utf8Count < expectedLength {
            return .orderedAscending
        }
        var count = 0
        var index = rawValue.startIndex
        while index < rawValue.endIndex {
            count += 1
            if count > expectedLength {
                return .orderedDescending
            }
            index = rawValue.index(after: index)
        }
        return count < expectedLength ? .orderedAscending : .orderedSame
    }

    private func extract(placeholder: String,
                         context: PlaceholderResolutionContext) throws -> Any? {
        let parsedPlaceholder = parser.parse(propertyChain: placeholder)
        guard !parsedPlaceholder.exceededAlternativeLimit else {
            throw BNFPlaceholderError.alternativeLimitExceeded
        }

        for keyAndNamespace in parsedPlaceholder.parseableChains {
            do {
                switch keyAndNamespace.namespace {
                case .dataCreativeCopy, .dataCreativeLink, .dataImageCarousel:
                    guard let offer = context.currentOffer else { continue }
                    let result = try creativeExtractor.extractDataRepresentedBy(String.self,
                                                                                propertyChain: keyAndNamespace
                                                                                .withNamespaceAndOperations,
                                                                                responseKey: nil,
                                                                                from: offer)
                    return unwrapBinding(result)
                case .dataCatalogItem:
                    if let catalogItem = context.activeCatalogItem {
                        let result = try catalogExtractor.extractDataRepresentedBy(String.self,
                                                                                   propertyChain: keyAndNamespace
                                                                                   .withNamespaceAndOperations,
                                                                                   responseKey: nil,
                                                                                   from: catalogItem)
                        return unwrapBinding(result)
                    }
                case .state:
                    if keyAndNamespace.key == DataBindingStateKeys.indicatorPosition {
                        return try keyAndNamespace.applyingTextOperations(to: String(context.currentOfferIndex))
                    }
                    if keyAndNamespace.key == DataBindingStateKeys.totalOffers {
                        return try keyAndNamespace.applyingTextOperations(to: String(context.totalOffers))
                    }
                case .dataCreativeResponse:
                    // This context has no response key with which to select a response option.
                    continue
                case .dataTransactionData, .dataCatalogRuntime:
                    // Predicates targeting transactionData / DATA.catalogRuntime.* aren't supported
                    // through this resolver; the When predicate framework would need its own
                    // injection. Skip so other chain alternatives can resolve.
                    continue
                }
            } catch is BNFPlaceholderError {
                continue
            }
        }

        return parsedPlaceholder.defaultValue
    }

    private func unwrapBinding(_ binding: DataBinding<String>) -> String {
        switch binding {
        case .value(let value), .state(let value):
            return value
        }
    }

}

private extension BNFKeyAndNamespace {
    var withNamespaceAndOperations: String {
        // Probe one candidate without a fallback so missing values throw. The caller
        // tries the next outer alternative, while a present value sliced to empty still succeeds.
        let operations = textOperations.map { operation in
            switch operation {
            case .sliceCharacters(let count): ":sliceText[Chars,\(count)]"
            case .invalid: ":invalid"
            }
        }.joined()
        return namespace.rawValue + BNFSeparator.namespace.rawValue + key + operations
    }
}
