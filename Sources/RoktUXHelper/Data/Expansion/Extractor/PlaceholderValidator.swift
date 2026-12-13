import Foundation

protocol DataValidating {
    associatedtype T

    func isValid(data: T) -> Bool
}

/// Checks if a BNF-formatted String is correctly formatted
struct PlaceholderValidator<Sanitiser: DataSanitising>: DataValidating where Sanitiser.T == String {
    private let sanitiser: Sanitiser
    private let parser: PropertyChainDataParsing
    private let validatesTextOperations: Bool

    init(
        sanitiser: Sanitiser = DataSanitiser(),
        parser: PropertyChainDataParsing = PropertyChainDataParser(),
        validatesTextOperations: Bool = true
    ) {
        self.sanitiser = sanitiser
        self.parser = parser
        self.validatesTextOperations = validatesTextOperations
    }

    func isValid(data: String) -> Bool {
        // if the last character is '|', we exclude it from format validation
        var dataToCheck = data

        if let lastChar = dataToCheck.last, String(lastChar) == BNFSeparator.alternative.rawValue {
            dataToCheck = String(dataToCheck.dropLast(1))
        }

        return areAllBindingsValid(placeholder: dataToCheck)
    }

    private func areAllBindingsValid(placeholder: String) -> Bool {
        let alternativeSeparator = BNFSeparator.alternative.rawValue.first!
        let splitBindings = placeholder.split(
            separator: alternativeSeparator,
            maxSplits: BNFExpansionLimits.maxAlternativesPerToken,
            omittingEmptySubsequences: false
        )

        guard !splitBindings.isEmpty, splitBindings.count <= BNFExpansionLimits.maxAlternativesPerToken else { return false }
        let bindings = splitBindings.map(String.init)

        var isValid = true
        for (index, binding) in bindings.enumerated() {
            // remove namespace
            // split by .
            if index == 0 {
                isValid = isValid &&
                            parser.namespaceIn(placeholder: binding) != nil &&
                            hasValidCharactersAndNamespace(binding: binding)
            }

            if index == bindings.count - 1, index > 0, parser.namespaceIn(placeholder: binding) == nil {
                // Literal fallbacks are not operator expressions and may contain localized punctuation.
                isValid = isValid && !sanitiser.sanitiseDelimiters(data: binding).isEmpty
            } else {
                isValid = isValid && hasValidCharactersAndNamespace(binding: binding)
            }
        }

        return isValid
    }

    private func hasValidCharactersAndNamespace(binding: String) -> Bool {
        var sanitisedBinding = sanitiser.sanitiseDelimiters(data: binding)
        if let namespace = parser.namespaceIn(placeholder: binding) {
            sanitisedBinding = sanitiser.sanitiseNamespace(data: sanitisedBinding, namespace: namespace)
        }

        let parts = sanitisedBinding.split(
            separator: ":",
            maxSplits: BNFExpansionLimits.maxTextOperationsPerAlternative + 1,
            omittingEmptySubsequences: false
        )
        // Resolvers validate operations when they attempt an alternative, so an unused
        // alternative cannot reject a value that has already resolved successfully.
        guard !validatesTextOperations || (
            parts.count - 1 <= BNFExpansionLimits.maxTextOperationsPerAlternative &&
            parts.dropFirst().allSatisfy { BNFTextOperation(String($0)) != .invalid }
        ) else { return false }
        sanitisedBinding = String(parts[0])
        let wordsInBinding = sanitisedBinding.components(separatedBy: BNFSeparator.namespace.rawValue)

        return wordsInBinding.allSatisfy(hasOnlyAlphaNumericOrSpace(binding:))
    }

    private func hasOnlyAlphaNumericOrSpace(binding: String) -> Bool {
        guard !binding.isEmpty else { return false }

        return binding.range(of: "[^a-zA-Z0-9 ]", options: .regularExpression) == nil
    }
}
