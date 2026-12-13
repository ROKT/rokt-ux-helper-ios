import Foundation

struct CatalogMapper<Extractor: DataExtracting>: SyntaxMapping where Extractor.MappingSource == CatalogItem {

    private let extractor: Extractor

    init(extractor: Extractor = CatalogDataExtractor()) {
        self.extractor = extractor
    }

    func map(consumer: LayoutSchemaViewModel, context: CatalogItem) {
        switch consumer {
        case .richText(let textModel):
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
        case .progressIndicator(let indicatorModel):
            guard let updatedText = try? extractor.extractDataRepresentedBy(
                String.self,
                propertyChain: indicatorModel.indicator,
                responseKey: nil,
                from: nil
            ) else { return }
            indicatorModel.updateDataBinding(dataBinding: updatedText)
        default:
            break
        }
    }

    private func resolveDataExpansion(_ fullText: String, context: CatalogItem, maxLength: Int) -> BNFExpander.Result {
        do {
            guard let regex = BNFExpander.standardRegex else { return BNFExpander.Result(text: fullText, truncation: nil) }
            let maxExpandedLength = BNFExpander.effectiveMaxLength(for: fullText.utf16.count, maxLength: maxLength)
            return try BNFExpander.expand(
                fullText, matching: regex, maxLength: maxLength, replaceAfterUnresolvedOverlap: true
            ) { token in
                // Only resolve placeholders that belong to this mapper's namespace; leave others
                // intact so subsequent mappers (or reactive resolution) can handle them.
                guard token.chain.contains(BNFNamespace.dataCatalogItem.withNamespaceSeparator) else { return nil }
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
        } catch {
            return BNFExpander.Result(text: "", truncation: nil)
        }
    }
}
