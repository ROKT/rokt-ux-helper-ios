import Foundation

struct TransactionDataMapper<Extractor: DataExtracting>: SyntaxMapping where Extractor.MappingSource == TransactionData {

    private let extractor: Extractor

    init(extractor: Extractor = TransactionDataExtractor()) {
        self.extractor = extractor
    }

    func map(consumer: LayoutSchemaViewModel, context: TransactionData) {
        switch consumer {
        case .richText(let textModel):
            // Chain after creative/catalog mappers: prefer the post-mapper template so
            // earlier substitutions are preserved (including legitimate empty resolutions);
            // fall back to the raw template on first run.
            textModel.applyMappedText { originalText, limit in
                self.resolveDataExpansion(originalText, context: context, maxLength: limit)
            }
        case .basicText(let textModel):
            let originalText = textModel.currentTemplateText
            let expansion = textModel.expandMappedText { limit in
                resolveDataExpansion(originalText, context: context, maxLength: limit)
            }
            textModel.updateDataBinding(dataBinding: .value(expansion.text))
            textModel.reportExpansionTruncation(expansion.truncation)
        default:
            break
        }
    }

    private func resolveDataExpansion(_ fullText: String, context: TransactionData, maxLength: Int) -> BNFExpander.Result {
        let unchanged = BNFExpander.Result(text: fullText, truncation: nil)
        guard let regex = BNFExpander.standardRegex else { return unchanged }
        let maxExpandedLength = BNFExpander.effectiveMaxLength(for: fullText.utf16.count, maxLength: maxLength)
        do {
            return try BNFExpander.expand(
                fullText, matching: regex, maxLength: maxLength, replaceAfterUnresolvedOverlap: true
            ) { token in
                // Only resolve placeholders this mapper owns; leave others intact for sibling mappers
                // (catalog, creative) and reactive resolution (DATA.catalogRuntime.*).
                guard token.chain.contains(BNFNamespace.dataTransactionData.withNamespaceSeparator) else { return nil }
                let resolved = try extractor.extractDataRepresentedBy(
                    String.self,
                    propertyChain: token.chain,
                    responseKey: nil,
                    from: context,
                    maxExpandedLength: maxExpandedLength
                )
                guard case .value(let value) = resolved else { return nil }
                return value
            }
        } catch BNFPlaceholderError.alternativeLimitExceeded {
            return BNFExpander.Result(text: "", truncation: nil)
        } catch {
            return unchanged
        }
    }
}
