import Foundation

/// Resolves `%^DATA.catalogRuntime.<key> | <default>^%` placeholders against the
/// catalog-runtime data dictionary published by the host SDK (e.g. after
/// `/v1/cart/initialize-purchase`).
///
/// Unlike the catalog/creative mappers — which run once at layout-transform time — this
/// resolver is invoked reactively from `BasicTextViewModel` / `RichTextViewModel` whenever
/// `LayoutState.itemsPublisher` emits, so freshly pushed runtime values appear without
/// re-running the transformer.
///
/// The resolver only touches placeholders that contain at least one `DATA.catalogRuntime.*`
/// alternative; everything else passes through untouched so other namespaces (catalog,
/// transactionData, creative) can be handled by their own mappers.
enum CatalogRuntimePlaceholderResolver {

    private struct InvalidRuntimePlaceholder: Error {}

    static func resolve(text: String, catalogRuntimeData: [String: String]?) -> String {
        expand(text: text, catalogRuntimeData: catalogRuntimeData).text
    }

    /// `resolve(text:catalogRuntimeData:)` plus why the text was truncated, if it hit an expansion cap
    /// (see `BNFExpander`).
    static func expand(
        text: String, catalogRuntimeData: [String: String]?, maxLength: Int = BNFExpansionLimits.maxExpandedLength
    ) -> BNFExpander.Result {
        guard let regex = BNFExpander.deferredRegex else { return BNFExpander.Result(text: text, truncation: nil) }
        let prefix = BNFNamespace.dataCatalogRuntime.withNamespaceSeparator
        let effectiveMaxLength = BNFExpander.effectiveMaxLength(for: text.utf16.count, maxLength: maxLength)
        do {
            return try BNFExpander.expand(text, matching: regex, maxLength: maxLength) { token in
                // Skip placeholders that don't reference DATA.catalogRuntime.* in any alternative.
                guard token.chain.contains(prefix) else { return nil }
                guard let resolved = resolveChain(
                    token.chain,
                    prefix: prefix,
                    runtimeData: catalogRuntimeData,
                    maxLength: effectiveMaxLength
                ) else {
                    throw InvalidRuntimePlaceholder()
                }
                return resolved
            }
        } catch {
            return BNFExpander.Result(text: "", truncation: nil)
        }
    }

    /// Walks the `|`-separated alternatives. For each `DATA.catalogRuntime.<key>` alternative,
    /// returns the runtime value if present. If no runtime alternative resolves and there is
    /// a trailing default literal, returns it. Otherwise returns the chain re-wrapped in
    /// delimiters so valid deferred bindings can resolve later. Invalid operations without a
    /// usable alternative or default return nil, preserving mandatory-placeholder empty-line behavior.
    private static func resolveChain(
        _ chain: String,
        prefix: String,
        runtimeData: [String: String]?,
        maxLength: Int
    ) -> String? {
        let normalizedChain = chain.last == BNFSeparator.alternative.rawValue.first
            ? String(chain.dropLast())
            : chain
        let trailingEmptyDefault = normalizedChain.count != chain.count
        let splitParts = normalizedChain.split(
            separator: BNFSeparator.alternative.rawValue.first!,
            maxSplits: BNFExpansionLimits.maxAlternativesPerToken,
            omittingEmptySubsequences: false
        )
        guard splitParts.count <= BNFExpansionLimits.maxAlternativesPerToken else { return nil }
        var parts = splitParts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        if trailingEmptyDefault { parts.append("") }

        var fallback: String?
        var invalidOperation = false
        var hasForeignAlternative = false
        let parser = PropertyChainDataParser()
        for (index, part) in parts.enumerated() {
            if part.hasPrefix(prefix) {
                let parsed = parser.parse(propertyChain: part)
                guard let binding = parsed.parseableChains.first else { continue }
                do {
                    // Validate even before the runtime value arrives; malformed syntax cannot become valid later.
                    let value = runtimeData?[binding.key] ?? ""
                    let transformed = try binding.applyingTextOperations(to: value, maxLength: maxLength)
                    if !value.isEmpty { return transformed }
                } catch {
                    invalidOperation = true
                }
            } else if let namespace = parser.namespaceIn(placeholder: part), namespace != .dataCatalogRuntime {
                hasForeignAlternative = true
            } else if index == parts.count - 1, parser.namespaceIn(placeholder: part) == nil {
                // Only a final literal without a namespace is a default, including an empty literal.
                fallback = part
            }
        }
        if let fallback { return fallback }
        // A foreign candidate may still resolve in its namespace's later pass.
        guard !invalidOperation || hasForeignAlternative else { return nil }
        return BNFSeparator.startDelimiter.rawValue + chain + BNFSeparator.endDelimiter.rawValue
    }
}
