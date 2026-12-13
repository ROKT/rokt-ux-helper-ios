import Foundation

enum CreativeContext {
    case outer
    case generic(OfferModel?)
    case positiveResponse(OfferModel)
    case negativeResponse(OfferModel)

    var creativeResponse: BNFNamespace.CreativeResponseKey? {
        switch self {
        case .generic, .outer: nil
        case .positiveResponse: .positive
        case .negativeResponse: .negative
        }
    }

    var offerModel: OfferModel? {
        switch self {
        case .generic(.some(let offerModel)),
                .positiveResponse(let offerModel),
                .negativeResponse(let offerModel):
            offerModel
        case .outer,
                .generic(.none): nil
        }
    }
}

/// Maps properties of `Node`s using values in `context`.
/// The mappable property of each `node` is known here (eg. `TextNode`'s value)
/// Bridge that knows the `LayoutSchemaModel` data type
struct CreativeMapper<Extractor: DataExtracting>: SyntaxMapping where Extractor.MappingSource == OfferModel {
    let extractor: Extractor

    init(extractor: Extractor = CreativeDataExtractor()) {
        self.extractor = extractor
    }

    func map(consumer: LayoutSchemaViewModel, context: CreativeContext) {
        switch consumer {
            // assumption is that the `value` property will be the mappable value
            // this is where we decide that only creative.responseOptions is allowed for buttons
        case .richText(let textModel):
            textModel.applyMappedText { originalText, limit in
                self.resolveDataExpansion(originalText, context: context, maxLength: limit)
            }
        case .basicText(let textModel):
            let originalText = textModel.value ?? ""

            let expansion = textModel.expandMappedText { limit in
                resolveDataExpansion(originalText, context: context, maxLength: limit)
            }
            textModel.updateDataBinding(dataBinding: .value(expansion.text))
            textModel.reportExpansionTruncation(expansion.truncation)
        case .progressIndicator(let indicatorModel):
            guard let updatedText = try? extractor.extractDataRepresentedBy(
                String.self,
                propertyChain: indicatorModel.indicator,
                responseKey: context.creativeResponse?.rawValue,
                from: context.offerModel
            ) else { return }
            indicatorModel.updateDataBinding(dataBinding: updatedText)
        default:
            break
        }
    }

    private func resolveDataExpansion(_ fullText: String, context: CreativeContext, maxLength: Int) -> BNFExpander.Result {
        do {
            guard let offerModel = context.offerModel else { throw LayoutTransformerError.InvalidSyntaxMapping() }
            guard let regex = BNFExpander.standardRegex else { return BNFExpander.Result(text: fullText, truncation: nil) }
            let maxExpandedLength = BNFExpander.effectiveMaxLength(for: fullText.utf16.count, maxLength: maxLength)
            return try BNFExpander.expand(
                fullText, matching: regex, maxLength: maxLength, replaceAfterUnresolvedOverlap: true
            ) { token in
                // Only resolve placeholders this mapper owns; leave others (catalog, transactionData,
                // DATA.catalogRuntime) intact for subsequent mappers / reactive resolution.
                guard chainBelongsToCreativeMapper(token.chain) else { return nil }
                let resolved = try extractor.extractDataRepresentedBy(
                    String.self,
                    propertyChain: token.chain,
                    responseKey: context.creativeResponse?.rawValue,
                    from: offerModel,
                    maxExpandedLength: maxExpandedLength
                )
                guard case .value(let value) = resolved else { return nil }
                return value
            }
        } catch {
            return BNFExpander.Result(text: "", truncation: nil)
        }
    }

    private func chainBelongsToCreativeMapper(_ chain: String) -> Bool {
        let creativeMarkers: [BNFNamespace] = [
            .dataCreativeCopy,
            .dataCreativeResponse,
            .dataCreativeLink,
            .dataImageCarousel
        ]
        if creativeMarkers.contains(where: { chain.contains($0.withNamespaceSeparator) }) {
            return true
        }
        // STATE.* placeholders (e.g. STATE.IndicatorPosition) are owned by this mapper too,
        // but DATA.catalogRuntime.* is reserved for reactive resolution in BasicTextViewModel.
        return chain.contains(BNFNamespace.state.withNamespaceSeparator)
            && !chain.contains(BNFNamespace.dataCatalogRuntime.withNamespaceSeparator)
    }
}
