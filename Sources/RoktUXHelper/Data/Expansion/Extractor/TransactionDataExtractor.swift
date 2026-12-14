import Foundation

struct TransactionDataExtractor<Validator: DataValidating>: DataExtracting where Validator.T == String {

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
        from data: TransactionData?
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
        from data: TransactionData?,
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

        let resolved = try resolveValue(
            from: placeholder,
            data: data,
            allowsTextOperations: type == String.self,
            maxExpandedLength: maxExpandedLength
        )
        if let resolved,
           let normalized = unwrapOptional(resolved),
           let coerced = coerceIfPossible(normalized, to: type) {
            return .value(coerced)
        }

        guard let defaultValue = placeholder.defaultValue,
              let normalizedDefault = unwrapOptional(defaultValue) else {
            return .value("" as! U)
        }

        return .value(coerce(normalizedDefault, to: type))
    }

    private func resolveValue(
        from placeholder: BNFPlaceholder,
        data: TransactionData?,
        allowsTextOperations: Bool,
        maxExpandedLength: Int
    ) throws -> Any? {
        var invalidOperation = false
        for keyAndNamespace in placeholder.parseableChains {
            if keyAndNamespace.textOperations
                .contains(.invalid) || (!keyAndNamespace.textOperations.isEmpty && !allowsTextOperations) {
                invalidOperation = true
                continue
            }
            switch keyAndNamespace.namespace {
            case .dataTransactionData:
                guard let data else { continue }
                let resolved = resolveTransactionDataValue(for: keyAndNamespace.key, in: data)
                if resolved.isNil == true, keyAndNamespace.isMandatory {
                    throw BNFPlaceholderError.mandatoryKeyEmpty
                }
                if let resolved {
                    if !keyAndNamespace.textOperations.isEmpty {
                        if let text = PlaceholderScalarCoercion.stringValue(from: resolved) {
                            return try keyAndNamespace.applyingTextOperations(to: text, maxLength: maxExpandedLength)
                        }
                        if PlaceholderScalarCoercion.isCollection(resolved) {
                            return nil
                        }
                        invalidOperation = true
                        continue
                    }
                    return resolved
                }
            case .dataCatalogItem,
                    .state,
                    .dataCatalogRuntime,
                    .dataCreativeCopy,
                    .dataCreativeResponse,
                    .dataCreativeLink,
                    .dataImageCarousel:
                // Foreign namespaces — handled by other mappers / reactive resolution.
                throw LayoutTransformerError.InvalidSyntaxMapping()
            }
        }
        if invalidOperation && (placeholder.defaultValue == nil || !allowsTextOperations) {
            throw BNFPlaceholderError.invalidTextOperation
        }
        return nil
    }

    private func resolveTransactionDataValue(for keyPath: String, in data: TransactionData) -> Any? {
        let keys = keyPath.split(separator: ".").map(String.init)
        guard !keys.isEmpty else { return nil }
        // Custom walker because `TransactionData` exposes Optional struct members
        // (e.g. `shippingAddress: Address?`) which `DataReflector` treats as opaque
        // Optional mirrors and refuses to recurse into.
        return walk(value: data, remainingKeys: keys)
    }

    private func walk(value: Any, remainingKeys: [String]) -> Any? {
        guard let firstKey = remainingKeys.first else { return unwrapOptional(value) }
        guard let unwrapped = unwrapOptional(value) else { return nil }
        let mirror = Mirror(reflecting: unwrapped)
        // Top-level lookup by label, then recurse into the matched child's value.
        for child in mirror.children {
            guard child.label == firstKey else { continue }
            let next = Array(remainingKeys.dropFirst())
            if next.isEmpty {
                return unwrapOptional(child.value)
            }
            // Special-case dictionary fields like `metadata: [String: String]`.
            if let dict = child.value as? [String: String] {
                let dictKey = next.joined(separator: BNFSeparator.namespace.rawValue)
                return dict[dictKey]
            }
            if let dict = child.value as? [String: Any] {
                let dictKey = next.joined(separator: BNFSeparator.namespace.rawValue)
                return dict[dictKey].flatMap(unwrapOptional)
            }
            return walk(value: child.value, remainingKeys: next)
        }
        return nil
    }

    private func coerceIfPossible<U>(_ value: Any, to type: U.Type) -> U? {
        if let typed = value as? U { return typed }
        if type == String.self, let stringValue = PlaceholderScalarCoercion.stringValue(from: value) {
            return stringValue as? U
        }
        return nil
    }

    private func coerce<U>(_ value: Any, to type: U.Type) -> U {
        if let coerced = coerceIfPossible(value, to: type) {
            return coerced
        }

        if type == String.self {
            return "" as! U
        }

        return value as! U
    }

    private func unwrapOptional(_ value: Any) -> Any? {
        var currentValue = value
        var mirror = Mirror(reflecting: currentValue)

        while mirror.displayStyle == .optional {
            guard let child = mirror.children.first else { return nil }
            currentValue = child.value
            mirror = Mirror(reflecting: currentValue)
        }

        return currentValue
    }
}
