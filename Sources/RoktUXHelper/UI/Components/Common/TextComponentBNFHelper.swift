import SwiftUI

class TextComponentBNFHelper {
    // shared method for RichText and BasicText components to replace STATE placeholders.
    // Runs at render time on text the earlier passes already capped, so a truncation here is not reported.
    static func replaceStates(
        _ originalString: String,
        currentOffer: String,
        totalOffers: String,
        maxLength: Int = BNFExpansionLimits.maxExpandedLength
    ) -> String {
        guard let regex = BNFExpander.standardRegex else { return originalString }
        let effectiveMaxLength = BNFExpander.effectiveMaxLength(for: originalString.utf16.count, maxLength: maxLength)
        do {
            return try BNFExpander.expand(
                originalString, matching: regex, maxLength: maxLength, replaceAfterUnresolvedOverlap: true
            ) {
                try resolveState($0, currentOffer: currentOffer, totalOffers: totalOffers, maxLength: effectiveMaxLength)
            }.text
        } catch {
            return ""
        }
    }

    // replace STATE placeholders in attributed string
    static func replaceStates(
        _ originalString: NSAttributedString,
        currentOffer: String,
        totalOffers: String
    ) -> NSAttributedString {
        guard let regex = BNFExpander.standardRegex else { return originalString }
        let maxLength = BNFExpander.effectiveMaxLength(for: originalString.length)
        do {
            return try BNFExpander.expand(originalString, matching: regex) {
                try resolveState($0, currentOffer: currentOffer, totalOffers: totalOffers, maxLength: maxLength)
            }.text
        } catch {
            return NSAttributedString()
        }
    }

    private static func resolveState(
        _ token: BNFTokenScanner.Token,
        currentOffer: String,
        totalOffers: String,
        maxLength: Int
    ) throws -> String? {
        let parsedChain = PropertyChainDataParser().parse(propertyChain: token.chain)
        if parsedChain.exceededAlternativeLimit {
            guard token.chain.contains(BNFNamespace.state.withNamespaceSeparator) else { return nil }
            throw BNFPlaceholderError.alternativeLimitExceeded
        }
        guard parsedChain.parseableChains.contains(where: {
            $0.namespace == .state
        }) else { return nil }
        return resolveStateChain(
            propertyChain: token.chain,
            parsedChain: parsedChain,
            currentOfferString: currentOffer,
            totalOffersString: totalOffers,
            maxLength: maxLength
        )
    }

    private static func resolveStateChain(
        propertyChain: String,
        parsedChain: BNFPlaceholder,
        currentOfferString: String,
        totalOffersString: String,
        maxLength: Int
    ) -> String {
        let validator = PlaceholderValidator(validatesTextOperations: false)
        guard validator.isValid(data: propertyChain) else {
            return parsedChain.hasTextOperations
                ? (parsedChain.defaultValue ?? "") : propertyChain
        }

        for keyAndNamespace in parsedChain.parseableChains {
            guard case .state = keyAndNamespace.namespace,
                  DataBindingStateKeys.isValidKey(keyAndNamespace.key),
                  !keyAndNamespace.textOperations.contains(.invalid)
            else {
                continue
            }

            if DataBindingStateKeys.isTotalOffers(keyAndNamespace.key) {
                return (try? keyAndNamespace.applyingTextOperations(to: totalOffersString, maxLength: maxLength)) ?? ""
            } else if DataBindingStateKeys.isIndicatorPosition(keyAndNamespace.key) {
                return (try? keyAndNamespace.applyingTextOperations(to: currentOfferString, maxLength: maxLength)) ?? ""
            }
        }

        // fallback if STATE placeholder unable to be resolved
        return parsedChain.defaultValue ?? ""
    }
}
