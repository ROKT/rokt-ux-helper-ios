import Foundation

/// Final-pass guard that runs after every mapper has had a chance to resolve placeholders
/// in a text node. Two responsibilities:
///
/// 1. **Optional orphans** (`%^X | fallback^%` that no mapper resolved) are substituted with
///    their `|` default literal — matching the original BNF semantic that "if a `|` is
///    present, the layout never fails; we render the fallback instead".
///
/// 2. **Mandatory orphans** (`%^X^%` with no `|` that no mapper resolved) cause the entire
///    line to be zeroed — restoring the original "fail-loud when a critical copy is missing"
///    contract that existed before mappers became chainable.
///
/// **Deferred namespaces** (`DATA.catalogRuntime.*` and any `STATE.*`) are intentionally
/// skipped: they have separate runtime / render-time resolution paths and may be unresolved
/// at finalize time without indicating a defect.
enum OrphanedPlaceholderResolver {

    private struct MandatoryOrphan: Error {}

    /// - Returns: the validated text with optional orphans replaced by their `|` defaults,
    ///   or `nil` if a mandatory orphan was found (caller should render an empty string).
    static func resolve(text: String) -> String? {
        expand(text: text)?.text
    }

    /// `resolve(text:)` plus why the text was truncated, if it hit an expansion cap (see `BNFExpander`).
    static func expand(text: String, maxLength: Int = BNFExpansionLimits.maxExpandedLength) -> BNFExpander.Result? {
        guard let regex = BNFExpander.deferredRegex else { return BNFExpander.Result(text: text, truncation: nil) }

        let parser = PropertyChainDataParser()
        let deferredPrefixes = [
            BNFNamespace.dataCatalogRuntime.withNamespaceSeparator,
            BNFNamespace.state.withNamespaceSeparator
        ]

        do {
            return try BNFExpander.expand(text, matching: regex, maxLength: maxLength) { token in
                let parsed = parser.parse(propertyChain: token.chain)
                if parsed.exceededAlternativeLimit {
                    throw MandatoryOrphan()
                }
                if deferredPrefixes.contains(where: { token.chain.contains($0) }) { return nil }
                // Mandatory and unresolved → fail-loud, even for a token that overlaps its
                // neighbor's delimiter and so cannot itself be spliced (see BNFTokenScanner).
                guard let fallback = parsed.defaultValue else {
                    throw MandatoryOrphan()
                }
                return fallback
            }
        } catch {
            return nil
        }
    }
}
