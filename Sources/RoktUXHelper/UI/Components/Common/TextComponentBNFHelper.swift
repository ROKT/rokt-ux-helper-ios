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
        return BNFExpander.expand(originalString, matching: regex, maxLength: maxLength, replaceAfterUnresolvedOverlap: true) {
            resolveState($0, currentOffer: currentOffer, totalOffers: totalOffers)
        }.text
    }

    // replace STATE placeholders in attributed string
    static func replaceStates(
        _ originalString: NSAttributedString,
        currentOffer: String,
        totalOffers: String
    ) -> NSAttributedString {
        guard let regex = BNFExpander.standardRegex else { return originalString }
        return BNFExpander.expand(originalString, matching: regex) {
            resolveState($0, currentOffer: currentOffer, totalOffers: totalOffers)
        }.text
    }

    private static func resolveState(_ token: BNFTokenScanner.Token, currentOffer: String, totalOffers: String) -> String? {
        guard PropertyChainDataParser().parse(propertyChain: token.chain).parseableChains.contains(where: {
            $0.namespace == .state
        }) else { return nil }
        return resolveStateChain(propertyChain: token.chain, currentOfferString: currentOffer, totalOffersString: totalOffers)
    }

    private static func resolveStateChain(
        propertyChain: String,
        currentOfferString: String,
        totalOffersString: String
    ) -> String {
        let validator = PlaceholderValidator(validatesTextOperations: false)
        let parser = PropertyChainDataParser()
        let parsedChain = parser.parse(propertyChain: propertyChain)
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
                return (try? keyAndNamespace.applyingTextOperations(to: totalOffersString)) ?? ""
            } else if DataBindingStateKeys.isIndicatorPosition(keyAndNamespace.key) {
                return (try? keyAndNamespace.applyingTextOperations(to: currentOfferString)) ?? ""
            }
        }

        // fallback if STATE placeholder unable to be resolved
        return parsedChain.defaultValue ?? ""
    }
}
