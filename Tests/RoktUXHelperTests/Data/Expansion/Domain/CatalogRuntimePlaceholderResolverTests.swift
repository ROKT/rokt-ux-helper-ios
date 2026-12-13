import XCTest
@testable import RoktUXHelper

final class CatalogRuntimePlaceholderResolverTests: XCTestCase {

    func test_missingRuntimeAlternativeDoesNotTurnAForeignNamespaceIntoLiteralCopy() {
        for alternative in ["DATA.creativeCopy.copy", "DATA.catalogItem.title", "DATA.transactionData.metadata.summary",
                            "STATE.totalOffers"] {
            let text = "Before %^DATA.catalogRuntime.missing|\(alternative)^% after"
            XCTAssertEqual(CatalogRuntimePlaceholderResolver.resolve(text: text, catalogRuntimeData: [:]), text)
            XCTAssertEqual(CatalogRuntimePlaceholderResolver.resolve(text: text, catalogRuntimeData: ["missing": "found"]),
                           "Before found after")
        }
    }

    func test_missingRuntimeAndForeignAlternativesUseOnlyTheFinalLiteralDefault() {
        for fallback in ["Details...", ""] {
            let text = "Before %^DATA.catalogRuntime.missing|DATA.creativeCopy.copy|\(fallback)^% after"
            XCTAssertEqual(CatalogRuntimePlaceholderResolver.resolve(text: text, catalogRuntimeData: [:]),
                           "Before \(fallback) after")
        }
    }

    func test_invalidRuntimeAlternativeDefersToTheStateResolver() {
        let text = "Before %^DATA.catalogRuntime.title:unknown[]|STATE.TotalOffers^% after"
        for data: [String: String]? in [nil, [:], ["title": "abcdef"]] {
            let runtimeResolved = CatalogRuntimePlaceholderResolver.resolve(text: text, catalogRuntimeData: data)
            XCTAssertEqual(runtimeResolved, text)
            XCTAssertEqual(TextComponentBNFHelper.replaceStates(runtimeResolved, currentOffer: "2", totalOffers: "4"),
                           "Before 4 after")
            XCTAssertEqual(TextComponentBNFHelper.replaceStates(NSAttributedString(string: runtimeResolved),
                                                                currentOffer: "2", totalOffers: "4").string,
                           "Before 4 after")
        }
    }

    func test_invalidMandatoryOperationEmptiesTheLineBeforeAndAfterRuntimeDataArrives() {
        for operation in ["sliceText[Chars,-1]", "sliceText[Chars,NaN]", "sliceText[Chars,2", "unknown[]"] {
            let text = "Before %^DATA.catalogRuntime.title:\(operation)^% after"
            for data: [String: String]? in [nil, [:], ["title": ""], ["title": "abcdef"]] {
                XCTAssertEqual(CatalogRuntimePlaceholderResolver.resolve(text: text, catalogRuntimeData: data), "", operation)
            }
        }
    }

    func test_invalidOperationUsesItsLiteralOrEmptyDefault() {
        for fallback in ["Détails…", ""] {
            let text = "Before %^DATA.catalogRuntime.title:sliceText[Chars,-1]|\(fallback)^% after"
            for data: [String: String]? in [nil, ["title": "abcdef"]] {
                XCTAssertEqual(CatalogRuntimePlaceholderResolver.resolve(text: text, catalogRuntimeData: data),
                               "Before \(fallback) after")
            }
        }
    }

    func test_invalidRuntimeAlternativeCanFallThroughToAValidAlternative() {
        let text = "%^DATA.catalogRuntime.first:sliceText[Chars,-1]|DATA.catalogRuntime.second:sliceText[Chars,2]|fallback^%"
        XCTAssertEqual(CatalogRuntimePlaceholderResolver.resolve(text: text,
                                                                 catalogRuntimeData: ["first": "abc", "second": "👩🏽‍🚀e\u{301}z"]),
                       "👩🏽‍🚀e\u{301}")
        XCTAssertEqual(CatalogRuntimePlaceholderResolver.resolve(text: text, catalogRuntimeData: ["first": "abc"]),
                       "fallback")
    }

    func test_validFirstAlternativeDoesNotEvaluateAnUnusedInvalidOperation() {
        let text = "%^DATA.catalogRuntime.first:sliceText[Chars,2]|DATA.catalogRuntime.second:unknown[]^%"
        XCTAssertEqual(CatalogRuntimePlaceholderResolver.resolve(text: text,
                                                                 catalogRuntimeData: ["first": "abc", "second": "def"]), "ab")
    }

    func test_invalidMandatoryOperationStillEmptiesCopyContainingOtherResolvedTokens() {
        let text = "👩🏽‍🚀 %^DATA.catalogRuntime.first^% / %^DATA.catalogRuntime.second:sliceText[Chars,-1]^% / %^DATA.catalogRuntime.first^%"
        XCTAssertEqual(CatalogRuntimePlaceholderResolver.resolve(text: text,
                                                                 catalogRuntimeData: ["first": "copy", "second": "value"]), "")
    }

    func test_validMandatoryRuntimeOperationRemainsDeferredUntilDataArrives() {
        let text = "Before %^DATA.catalogRuntime.title:sliceText[Chars,2]^% after"
        for data: [String: String]? in [nil, [:], ["title": ""]] {
            XCTAssertEqual(CatalogRuntimePlaceholderResolver.resolve(text: text, catalogRuntimeData: data), text)
        }
        XCTAssertEqual(CatalogRuntimePlaceholderResolver.resolve(text: text, catalogRuntimeData: ["title": "abcdef"]),
                       "Before ab after")
    }

    // MARK: - Single occurrence (baseline)

    func test_singleOccurrence_resolvesFromRuntimeData() {
        let text = "Subtotal: %^DATA.catalogRuntime.subtotal | --^%"

        let result = CatalogRuntimePlaceholderResolver.resolve(
            text: text,
            catalogRuntimeData: ["subtotal": "$24.00"]
        )

        XCTAssertEqual(result, "Subtotal: $24.00")
    }

    func test_singleOccurrence_fallsBackToDefault_whenDataMissing() {
        let text = "Subtotal: %^DATA.catalogRuntime.subtotal | --^%"

        let result = CatalogRuntimePlaceholderResolver.resolve(
            text: text,
            catalogRuntimeData: nil
        )

        XCTAssertEqual(result, "Subtotal: --")
    }

    // MARK: - Duplicate occurrences (regression: positional vs global-search replace)

    func test_duplicateOccurrences_bothResolve() {
        // Same token used twice in one string. Global `result.range(of:)` replacement
        // would resolve only the first; the second would leak raw `%^…^%` syntax.
        let text = "A %^DATA.catalogRuntime.x^% B %^DATA.catalogRuntime.x^% C"

        let result = CatalogRuntimePlaceholderResolver.resolve(
            text: text,
            catalogRuntimeData: ["x": "foo"]
        )

        XCTAssertEqual(result, "A foo B foo C")
    }

    func test_threeOccurrences_allResolve() {
        let text = "%^DATA.catalogRuntime.x^%/%^DATA.catalogRuntime.x^%/%^DATA.catalogRuntime.x^%"

        let result = CatalogRuntimePlaceholderResolver.resolve(
            text: text,
            catalogRuntimeData: ["x": "1"]
        )

        XCTAssertEqual(result, "1/1/1")
    }

    func test_duplicateOccurrences_bothFallBackIndependently() {
        // Both occurrences miss the runtime map → both resolve to the `--` default,
        // not just the first.
        let text = "Subtotal: %^DATA.catalogRuntime.subtotal | --^% / Total: %^DATA.catalogRuntime.subtotal | --^%"

        let result = CatalogRuntimePlaceholderResolver.resolve(
            text: text,
            catalogRuntimeData: nil
        )

        XCTAssertEqual(result, "Subtotal: -- / Total: --")
    }

    // MARK: - Adjacent occurrences sharing a delimiter (regression: index past endIndex)

    func test_adjacentOccurrencesSharingADelimiter_resolveTheFirst_andKeepTheRestLiteral() {
        // `^%^` closes one token and opens the next off the same `%`, so the pattern matches
        // twice over overlapping spans. Substituting both used to run the second replacement
        // over a range the first had already shortened, trapping on a String index.
        let text = "%^DATA.catalogRuntime.x|^%^DATA.catalogRuntime.y|^%"

        let result = CatalogRuntimePlaceholderResolver.resolve(text: text, catalogRuntimeData: nil)

        XCTAssertEqual(result, "^DATA.catalogRuntime.y|^%")
    }

    func test_oversizedRuntimeValueWithLargeSliceStillReportsTruncation() {
        let oversized = String(repeating: "x", count: BNFExpansionLimits.maxExpandedLength + 128)
        let text = "%^DATA.catalogRuntime.title:sliceText[Chars,\(BNFExpansionLimits.maxExpandedLength + 64)]^%"

        let result = CatalogRuntimePlaceholderResolver.expand(text: text, catalogRuntimeData: ["title": oversized])

        XCTAssertEqual(result.text.utf16.count, BNFExpansionLimits.maxExpandedLength)
        XCTAssertEqual(result.truncation, .expandedLength)
    }

    func test_longTemplateAllowsRuntimeSliceUpToEffectiveExpansionBudget() {
        let requestedLength = 70_000
        let fallback = String(repeating: "f", count: requestedLength + 500)
        let runtimeValue = String(repeating: "a", count: requestedLength + 100)
        let text = "%^DATA.catalogRuntime.title:sliceText[Chars,\(requestedLength)]|\(fallback)^%"

        let result = CatalogRuntimePlaceholderResolver.expand(text: text, catalogRuntimeData: ["title": runtimeValue])

        XCTAssertEqual(result.text.utf16.count, requestedLength)
        XCTAssertNil(result.truncation)
    }

    func test_customMaxLengthAllowsRuntimeSliceUpToCallerBudget() {
        let requestedLength = BNFExpansionLimits.maxExpandedLength + 128
        let runtimeValue = String(repeating: "a", count: requestedLength + 32)
        let text = "%^DATA.catalogRuntime.title:sliceText[Chars,\(requestedLength)]^%"

        let result = CatalogRuntimePlaceholderResolver.expand(
            text: text,
            catalogRuntimeData: ["title": runtimeValue],
            maxLength: requestedLength
        )

        XCTAssertEqual(result.text.utf16.count, requestedLength)
        XCTAssertNil(result.truncation)
    }

    func test_adjacentOccurrencesSharingADelimiter_resolveTheFirstFromRuntimeData() {
        let text = "Total %^DATA.catalogRuntime.x^%^DATA.catalogRuntime.y^% now"

        let result = CatalogRuntimePlaceholderResolver.resolve(text: text, catalogRuntimeData: ["x": "$1", "y": "$2"])

        XCTAssertEqual(result, "Total $1^DATA.catalogRuntime.y^% now")
    }

    func test_adjacentOccurrencesWithTheirOwnDelimiters_bothResolve() {
        // One `%` more than the shared-delimiter case: two complete tokens, both resolve.
        let text = "%^DATA.catalogRuntime.x^%%^DATA.catalogRuntime.y^%"

        let result = CatalogRuntimePlaceholderResolver.resolve(text: text, catalogRuntimeData: ["x": "$1", "y": "$2"])

        XCTAssertEqual(result, "$1$2")
    }

    // Regression: "y:badOp" is the *second* of an overlapping pair — the one BNFTokenScanner
    // marks `isSpliceable == false`. Before the fix, that meant its chain was never evaluated,
    // so an invalid, unresolvable catalogRuntime reference silently failed to zero the whole
    // string as long as the placeholder sharing its delimiter happened to resolve.
    func test_invalidOperationAsTheOverlappingSecondToken_zeroesTheWholeString() {
        let text = "%^DATA.catalogRuntime.x|^%^DATA.catalogRuntime.y:badOp^%"

        let result = CatalogRuntimePlaceholderResolver.resolve(text: text, catalogRuntimeData: nil)

        XCTAssertEqual(result, "")
    }

    // Regression (Codex): two complete, non-overlapping tokens where the second's runtime value
    // is a bare Unicode combining mark. Splicing it first (reverse order) attaches the mark to
    // the `%` that closes the first token, merging them into one Swift grapheme cluster, so a
    // subsequent lookup of the first token's still-untouched UTF-16 range would fail through
    // Swift's grapheme-cluster-aware String APIs, silently stranding the first placeholder
    // unresolved. Splicing through NSMutableString instead stays in UTF-16 units throughout, so
    // the first token's range is never invalidated by the second's splice.
    func test_runtimeValueStartingWithACombiningMark_doesNotStrandTheTokenBeforeIt() {
        let text = "%^DATA.catalogRuntime.a^%%^DATA.catalogRuntime.b^%"

        let result = CatalogRuntimePlaceholderResolver.resolve(
            text: text,
            catalogRuntimeData: ["a": "A", "b": "\u{0301}"]
        )

        XCTAssertEqual(result, "A\u{0301}")
    }

    // MARK: - Mixed namespaces — non-runtime tokens pass through

    func test_nonRuntimePlaceholder_passesThroughUntouched() {
        // The resolver only touches placeholders containing DATA.catalogRuntime.*; other
        // namespaces are left for their own mappers / the orphan finalizer.
        let text = "Hi %^DATA.creativeCopy.name | friend^%"

        let result = CatalogRuntimePlaceholderResolver.resolve(
            text: text,
            catalogRuntimeData: ["unrelated": "value"]
        )

        XCTAssertEqual(result, text)
    }

    func test_runtimeAndNonRuntime_inSameString_onlyRuntimeResolves() {
        let text = "%^DATA.creativeCopy.name | friend^% paid %^DATA.catalogRuntime.total | --^%"

        let result = CatalogRuntimePlaceholderResolver.resolve(
            text: text,
            catalogRuntimeData: ["total": "$26.72"]
        )

        XCTAssertEqual(result, "%^DATA.creativeCopy.name | friend^% paid $26.72")
    }

    // MARK: - No placeholders → unchanged

    func test_textWithoutPlaceholders_returnsUnchanged() {
        let text = "Plain marketing copy with no placeholders."

        let result = CatalogRuntimePlaceholderResolver.resolve(
            text: text,
            catalogRuntimeData: ["x": "y"]
        )

        XCTAssertEqual(result, text)
    }
}
