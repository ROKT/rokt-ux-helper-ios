import Foundation

struct CatalogDataExtractor<Validator: DataValidating>: DataExtracting where Validator.T == String {

    private let dataValidator: Validator
    private let parser: PropertyChainDataParsing
    private let dataReflector: any DataReflecting

    init(
        dataValidator: Validator = PlaceholderValidator(validatesTextOperations: false),
        parser: PropertyChainDataParsing = PropertyChainDataParser(),
        dataReflector: any DataReflecting = DataReflector()
    ) {
        self.dataValidator = dataValidator
        self.parser = parser
        self.dataReflector = dataReflector
    }

    func extractDataRepresentedBy<U>(
        _ type: U.Type,
        propertyChain: String,
        responseKey: String?,
        from data: CatalogItem?
    ) throws -> DataBinding<U> {
        try extractDataRepresentedBy(
            type,
            propertyChain: propertyChain,
            responseKey: responseKey,
            from: data,
            maxExpandedLength: BNFExpansionLimits.maxExpandedLength
        )
    }

    func extractDataRepresentedBy<U>(
        _ type: U.Type,
        propertyChain: String,
        responseKey: String?,
        from data: CatalogItem?,
        maxExpandedLength: Int
    ) throws -> DataBinding<U> {
        let placeholder = parser.parse(propertyChain: propertyChain)
        guard !placeholder.exceededAlternativeLimit else {
            throw BNFPlaceholderError.alternativeLimitExceeded
        }
        guard dataValidator.isValid(data: propertyChain) else {
            if placeholder.hasTextOperations {
                throw BNFPlaceholderError.invalidTextOperation
            }
            return .value(propertyChain as! U)
        }

        let resolution = try resolveValue(
            from: placeholder,
            data: data,
            allowsTextOperations: type == String.self,
            maxExpandedLength: maxExpandedLength
        )
        let mappedData: Any? = resolution.value ?? placeholder.defaultValue

        guard let mappedData,
              let normalizedData = unwrapOptional(mappedData) else {
            return .value("" as! U)
        }

        return makeBinding(from: normalizedData, as: type, isState: resolution.isStateType)
    }

    // Keep catalog extraction schema-agnostic so catalog items and future shoppable-ad fields
    // can be resolved without coupling the extractor to a specific schema version.
    private func resolveValue(
        from placeholder: BNFPlaceholder,
        data: CatalogItem?,
        allowsTextOperations: Bool,
        maxExpandedLength: Int
    ) throws -> (value: Any?, isStateType: Bool) {
        var invalidOperation = false
        for keyAndNamespace in placeholder.parseableChains {
            if keyAndNamespace.textOperations
                .contains(.invalid) || (!keyAndNamespace.textOperations.isEmpty && !allowsTextOperations) {
                invalidOperation = true
                continue
            }
            switch keyAndNamespace.namespace {
            case .dataCatalogItem:
                guard let data else { continue }
                let resolvedValue = resolveCatalogItemValue(for: keyAndNamespace.key, in: data)
                if resolvedValue.isNil == true, keyAndNamespace.isMandatory {
                    throw BNFPlaceholderError.mandatoryKeyEmpty
                }
                if let resolvedValue {
                    if !keyAndNamespace.textOperations.isEmpty {
                        guard let text = stringValue(from: resolvedValue) else {
                            invalidOperation = true
                            continue
                        }
                        return (try keyAndNamespace.applyingTextOperations(to: text, maxLength: maxExpandedLength), false)
                    }
                    return (resolvedValue, false)
                }
            case .state:
                guard DataBindingStateKeys.isValidKey(keyAndNamespace.key) else { continue }
                return (keyAndNamespace.key, true)
            case .dataCreativeCopy,
                    .dataCreativeResponse,
                    .dataCreativeLink,
                    .dataImageCarousel,
                    .dataTransactionData,
                    .dataCatalogRuntime:
                // Foreign namespaces — handled by other mappers / reactive resolution.
                // The mapper-level filter prevents these from reaching here in normal flow;
                // throw defensively if it does.
                throw LayoutTransformerError.InvalidSyntaxMapping()
            }
        }
        if invalidOperation && (placeholder.defaultValue == nil || !allowsTextOperations) {
            throw BNFPlaceholderError.invalidTextOperation
        }
        return (nil, false)
    }

    // Nested lookups support dictionary-backed fields such as copy.someKey while preserving
    // the existing scalar access path for current catalog item placeholders.
    private func resolveCatalogItemValue(for keyPath: String, in data: CatalogItem) -> Any? {
        let keys = keyPath.split(separator: ".").map(String.init)
        guard let firstKey = keys.first else { return nil }

        if keys.count > 1 {
            let reflectedValue = dataReflector.getReflectedValue(
                data: Mirror(reflecting: data),
                keys: keys
            )
            guard let reflectedValue else { return nil }
            return unwrapOptional(reflectedValue)
        }

        return Mirror(reflecting: data)
            .children
            .first { $0.label == firstKey }
            .flatMap { unwrapOptional($0.value) }
    }

    private func makeBinding<U>(from value: Any, as type: U.Type, isState: Bool) -> DataBinding<U> {
        let coercedValue = coerce(value, to: type)
        return isState ? .state(coercedValue) : .value(coercedValue)
    }

    // Coercion stays generic on purpose: these non-schema helpers let the same extractor
    // power text, numeric, and state bindings for catalog and shoppable-ad surfaces.
    private func coerce<U>(_ value: Any, to type: U.Type) -> U {
        if let typed = value as? U {
            return typed
        }

        if type == String.self, let stringValue = stringValue(from: value) {
            return stringValue as! U
        }

        if type == Int.self, let intValue = intValue(from: value) {
            return intValue as! U
        }

        if type == Double.self, let doubleValue = doubleValue(from: value) {
            return doubleValue as! U
        }

        if type == Decimal.self, let decimalValue = decimalValue(from: value) {
            return decimalValue as! U
        }

        // Last resort: if the caller wants a String but the value is something
        // we can't stringify (e.g. a struct like CreativeImage reached when a
        // placeholder path stops short of a leaf field), surface as empty so
        // downstream placeholder logic treats it as "not present" rather than
        // crashing on the trailing as! cast.
        if type == String.self {
            return "" as! U
        }

        return value as! U
    }

    private func stringValue(from value: Any) -> String? {
        switch value {
        case let stringValue as String:
            stringValue
        case let decimalValue as Decimal:
            NSDecimalNumber(decimal: decimalValue).stringValue
        case let boolValue as Bool:
            String(boolValue)
        case let convertible as CustomStringConvertible:
            convertible.description
        default:
            nil
        }
    }

    private func intValue(from value: Any) -> Int? {
        switch value {
        case let intValue as Int:
            intValue
        case let stringValue as String:
            Int(stringValue)
        case let decimalValue as Decimal:
            NSDecimalNumber(decimal: decimalValue).intValue
        default:
            nil
        }
    }

    private func doubleValue(from value: Any) -> Double? {
        switch value {
        case let doubleValue as Double:
            doubleValue
        case let stringValue as String:
            Double(stringValue)
        case let decimalValue as Decimal:
            NSDecimalNumber(decimal: decimalValue).doubleValue
        default:
            nil
        }
    }

    private func decimalValue(from value: Any) -> Decimal? {
        switch value {
        case let decimalValue as Decimal:
            decimalValue
        case let stringValue as String:
            Decimal(string: stringValue)
        case let intValue as Int:
            Decimal(intValue)
        case let doubleValue as Double:
            Decimal(doubleValue)
        default:
            nil
        }
    }

    private func unwrapOptional(_ value: Any) -> Any? {
        var currentValue = value
        var mirror = Mirror(reflecting: currentValue)

        while mirror.displayStyle == .optional {
            guard let child = mirror.children.first else {
                return nil
            }
            currentValue = child.value
            mirror = Mirror(reflecting: currentValue)
        }

        return currentValue
    }
}
