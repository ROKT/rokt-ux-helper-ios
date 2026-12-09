import XCTest
@testable import RoktUXHelper

@available(iOS 15, *)
final class TextComponentBNFTests: XCTestCase {
    func test_foreignPlaceholdersRemainUntouchedInPlainAndAttributedText() {
        for placeholder in ["DATA.creativeCopy.copy", "DATA.catalogItem.title",
                            "DATA.transactionData.metadata.summary", "DATA.catalogRuntime.total|fallback",
                            "DATA.creativeCopy.copy:sliceText[Chars,2]"] {
            let original = "Before %^\(placeholder)^% / %^STATE.totalOffers^% after"
            let expected = "Before %^\(placeholder)^% / 4 after"
            XCTAssertEqual(TextComponentBNFHelper.replaceStates(original, currentOffer: "2", totalOffers: "4"), expected)
            XCTAssertEqual(TextComponentBNFHelper.replaceStates(NSAttributedString(string: original),
                                                                currentOffer: "2", totalOffers: "4").string, expected)
        }
    }

    func test_plainStatePlaceholderSharingDelimiterWithForeignTokenStillResolves() {
        let original = "Page %^DATA.catalogItem.title^%^STATE.TotalOffers^%"

        XCTAssertEqual(TextComponentBNFHelper.replaceStates(original, currentOffer: "2", totalOffers: "4"),
                       "Page %^DATA.catalogItem.title^4")
        XCTAssertEqual(TextComponentBNFHelper.replaceStates(NSAttributedString(string: original),
                                                            currentOffer: "2", totalOffers: "4").string, original)
    }

    func test_plainAdjacentStatePlaceholdersSharingDelimiterOnlyReplaceFirst() {
        let original = "%^STATE.TotalOffers^%^STATE.IndicatorPosition^%"

        XCTAssertEqual(TextComponentBNFHelper.replaceStates(original, currentOffer: "2", totalOffers: "4"),
                       "4^STATE.IndicatorPosition^%")
    }

    func test_parsesCurrentAndTotalOffers() {
        let originalString = "Offer %^STATE.IndicatorPosition^% of %^STATE.TotalOffers^%"
        let result = TextComponentBNFHelper.replaceStates(originalString, currentOffer: "2", totalOffers: "4")

        XCTAssertEqual(result, "Offer 2 of 4")
    }

    func test_parsesCurrentAndTotalOffersWithNewNames() {
        let originalString = "Offer %^STATE.indicatorPosition^% of %^STATE.totalOffers^%"
        let result = TextComponentBNFHelper.replaceStates(originalString, currentOffer: "2", totalOffers: "4")

        XCTAssertEqual(result, "Offer 2 of 4")
    }

    func test_parsesAndRetainsTags() {
        let originalString = "Offer <b>%^STATE.IndicatorPosition^%</b> of <u>%^STATE.TotalOffers^%</u>"
        let result = TextComponentBNFHelper.replaceStates(originalString, currentOffer: "2", totalOffers: "4")

        XCTAssertEqual(result, "Offer <b>2</b> of <u>4</u>")
    }

    func test_multipleValidStates_returnsFirstMatch() {
        let originalString = "%^STATE.TotalOffers|STATE.IndicatorPosition^%"
        let result = TextComponentBNFHelper.replaceStates(originalString, currentOffer: "2", totalOffers: "4")

        XCTAssertEqual(result, "4")
    }

    func test_invalidStates_returnsEmptyString() {
        let originalString = "%^STATE.InvalidKey|^%"
        let result = TextComponentBNFHelper.replaceStates(originalString, currentOffer: "2", totalOffers: "4")

        XCTAssertEqual(result, "")
    }

    func test_invalidStates_usesDefaultValue() {
        let originalString = "%^STATE.InvalidKey|Default^%"
        let result = TextComponentBNFHelper.replaceStates(originalString, currentOffer: "2", totalOffers: "4")

        XCTAssertEqual(result, "Default")
    }

    func test_invalidStates_withIncompleteDelimiters_usesDefaultValueIncludingDelimiter() {
        let originalString = "%^STATE.SomeInvalidKey|^% %^STATE.SecondInvalidKey|^% SomeDefaultValue^%"
        let result = TextComponentBNFHelper.replaceStates(originalString, currentOffer: "2", totalOffers: "4")

        XCTAssertEqual(result, "  SomeDefaultValue^%")
    }

    func test_parsesSecondMatchTotalOffers() {
        let originalString = "%^STATE.InvalidKey1|STATE.IndicatorPosition^%/%^STATE.InvalidKey2|STATE.TotalOffers^%"
        let result = TextComponentBNFHelper.replaceStates(originalString, currentOffer: "2", totalOffers: "4")

        XCTAssertEqual(result, "2/4")
    }

    func test_nsattributedstring_parsesCurrentAndTotalOffers() {
        let originalString = NSAttributedString(string: "Offer %^STATE.IndicatorPosition^% of %^STATE.TotalOffers^%")
        let result = TextComponentBNFHelper.replaceStates(originalString, currentOffer: "2", totalOffers: "4")

        XCTAssertEqual(result, NSAttributedString(string: "Offer 2 of 4"))
    }

    func test_invalidStates_nsattributedstring_returnsEmptyString() {
        let originalString = NSAttributedString(string: "%^STATE.InvalidKey|^%")
        let result = TextComponentBNFHelper.replaceStates(originalString, currentOffer: "2", totalOffers: "4")

        XCTAssertEqual(result, NSAttributedString(string: ""))
    }

    func test_invalidStates_nsattributedstring_withIncompleteDelimiters_usesDefaultValueIncludingDelimiter() {
        let originalString =
            NSAttributedString(string: "%^STATE.SomeInvalidKey|^% %^STATE.SecondInvalidKey|^% SomeDefaultValue^%")
        let result = TextComponentBNFHelper.replaceStates(originalString, currentOffer: "2", totalOffers: "4")

        XCTAssertEqual(result, NSAttributedString(string: "  SomeDefaultValue^%"))
    }

    // `^%^` closes one placeholder and opens the next off the same `%`, which the token pattern
    // matches as two tokens whose spans overlap. `replaceStates(NSAttributedString)` used to find
    // the second placeholder's delimiters by searching the text for its literal substring, which
    // failed to find a match once the first placeholder's replacement had already altered the
    // text, returning `{NSNotFound, 0}` and trapping `NSMutableAttributedString.replaceCharacters`
    // with an uncaught range exception. The first placeholder now resolves; the remainder,
    // including the leftover delimiter character, stays literal instead of trapping.
    func test_adjacentStatePlaceholdersSharingADelimiter_nsattributedstring_resolvesTheFirstWithoutTrapping() {
        let originalString = NSAttributedString(string: "%^STATE.TotalOffers^%^STATE.IndicatorPosition^%")
        let result = TextComponentBNFHelper.replaceStates(originalString, currentOffer: "2", totalOffers: "4")

        XCTAssertEqual(result, NSAttributedString(string: "4^STATE.IndicatorPosition^%"))
    }

    func test_adjacentStatePlaceholdersSharingADelimiter_reversedOrder_nsattributedstring_resolvesTheFirstWithoutTrapping() {
        let originalString = NSAttributedString(string: "%^STATE.IndicatorPosition^%^STATE.TotalOffers^%")
        let result = TextComponentBNFHelper.replaceStates(originalString, currentOffer: "2", totalOffers: "4")

        XCTAssertEqual(result, NSAttributedString(string: "2^STATE.TotalOffers^%"))
    }

    func test_replaceStates_singlePassResolution_doesNotReexpandResolvedValue() {
        let original = "%^STATE.IndicatorPosition^% of %^STATE.TotalOffers^%"
        let result = TextComponentBNFHelper.replaceStates(
            original,
            currentOffer: "%^STATE.TotalOffers^%",
            totalOffers: "4"
        )
        XCTAssertEqual(result, "%^STATE.TotalOffers^% of 4")

        let attrResult = TextComponentBNFHelper.replaceStates(
            NSAttributedString(string: original),
            currentOffer: "%^STATE.TotalOffers^%",
            totalOffers: "4"
        )
        XCTAssertEqual(attrResult.string, "%^STATE.TotalOffers^% of 4")
    }

    func test_replaceStates_exceedingPlaceholderCountCap_keepsResolvedPrefix() {
        let original = Array(
            repeating: "%^STATE.IndicatorPosition^%",
            count: BNFExpansionLimits.maxPlaceholderCount + 1
        ).joined(separator: " ")
        let expected = Array(repeating: "1", count: BNFExpansionLimits.maxPlaceholderCount).joined(separator: " ") + " "

        XCTAssertEqual(
            TextComponentBNFHelper.replaceStates(original, currentOffer: "1", totalOffers: "2"),
            expected
        )
        XCTAssertEqual(
            TextComponentBNFHelper.replaceStates(
                NSAttributedString(string: original),
                currentOffer: "1",
                totalOffers: "2"
            ).string,
            expected
        )
    }

    func test_replaceStates_exceedingExpandedLengthCap_truncatesToCap() {
        let original = "%^STATE.IndicatorPosition^%"
        let oversizedOffer = String(repeating: "1", count: BNFExpansionLimits.maxExpandedLength + 1)
        let expected = String(repeating: "1", count: BNFExpansionLimits.maxExpandedLength)

        XCTAssertEqual(
            TextComponentBNFHelper.replaceStates(original, currentOffer: oversizedOffer, totalOffers: "2"),
            expected
        )
        XCTAssertEqual(
            TextComponentBNFHelper.replaceStates(
                NSAttributedString(string: original),
                currentOffer: oversizedOffer,
                totalOffers: "2"
            ).string,
            expected
        )
    }

}
