import XCTest
@testable import RoktUXHelper

final class BNFTextOperationTests: XCTestCase {
    func testSliceUsesCharacterBoundariesAt77_78_79() throws {
        for length in [77, 78, 79] {
            let value = String(repeating: "a", count: length)
            XCTAssertEqual(try BNFTextOperation("sliceText[Chars,78]").apply(to: value),
                           String(repeating: "a", count: min(length, 78)))
        }
    }

    func testSlicePreservesEmojiFlagsAndCombiningMarks() throws {
        for character in ["👨‍👩‍👧‍👦", "🇺🇸", "e\u{301}", "👍🏽", "क्‍ष"] {
            let prefix = String(repeating: "a", count: 77)
            let value = prefix + character + "z"
            let expected = String(value.prefix(78))
            XCTAssertEqual(try BNFTextOperation("sliceText[Chars,78]").apply(to: value), expected)
            XCTAssertEqual(expected.count, 78)
        }
    }

    func testZeroEmptyAndLengthBeyondContent() throws {
        XCTAssertEqual(try BNFTextOperation("sliceText[Chars,0]").apply(to: "abc"), "")
        XCTAssertEqual(try BNFTextOperation("sliceText[Chars,78]").apply(to: ""), "")
        XCTAssertEqual(try BNFTextOperation("sliceText[Chars,78]").apply(to: "short"), "short")
        XCTAssertEqual(try BNFTextOperation("sliceText[Chars,\(Int.max)]").apply(to: "short"), "short")
    }

    func testParserKeepsOperationsOnEachAlternativeAndPreservesLiteralFallback() throws {
        let parsed = PropertyChainDataParser().parse(propertyChain:
            "%^DATA.creativeCopy.title:sliceText[Chars,4]:sliceText[Chars,2]|DATA.creativeCopy.other:sliceText[Chars,3]|fallback^%")
        XCTAssertEqual(parsed.parseableChains.map(\.key), ["title", "other"])
        XCTAssertEqual(parsed.parseableChains[0].textOperations, [.sliceCharacters(4), .sliceCharacters(2)])
        XCTAssertEqual(parsed.parseableChains[1].textOperations, [.sliceCharacters(3)])
        XCTAssertEqual(parsed.defaultValue, "fallback")
        XCTAssertEqual(try parsed.parseableChains[0].applyingTextOperations(to: "abcdef"), "ab")
    }

    func testMalformedAndUnsupportedOperationsAreRejected() {
        let expressions = [
            "sliceText", "sliceText[]", "sliceText[Chars]", "sliceText[Chars,]", "sliceText[Chars,1,2]",
            "sliceText[Words,2]", "sliceText[chars,2]", "sliceText[ Chars,2]", "sliceText[Chars, 2]",
            "sliceText[Chars,-1]", "sliceText[Chars,+1]", "sliceText[Chars,1.5]", "sliceText[Chars,NaN]",
            "sliceText[Chars,Infinity]", "sliceText[Chars,9999999999999999999999999]",
            "sliceText[Chars,2", "sliceText[Chars,2]]", "sliceText[Chars,٢]", "unknown[Chars,2]"
        ]
        for expression in expressions {
            XCTAssertEqual(BNFTextOperation(expression), .invalid, expression)
            XCTAssertFalse(PlaceholderValidator().isValid(data: "DATA.creativeCopy.copy:" + expression), expression)
            XCTAssertThrowsError(try BNFTextOperation(expression).apply(to: "text"), expression)
        }
    }

    func testRecognizesValidOperatorTokensAndExistingPlainPlaceholders() {
        let validator = PlaceholderValidator()
        for value in ["DATA.creativeCopy.copy", "DATA.creativeCopy.copy:sliceText[Chars,78]",
                      "DATA.creativeCopy.missing:sliceText[Chars,2]|fallback",
                      "DATA.creativeCopy.missing:sliceText[Chars,2]|"] {
            XCTAssertTrue(validator.isValid(data: value), value)
        }
    }

    func testDeferredRuntimeAndStateResolutionApplyOperations() {
        let token = "%^DATA.catalogRuntime.title:sliceText[Chars,2]|fallback^%"
        XCTAssertEqual(CatalogRuntimePlaceholderResolver.resolve(text: token, catalogRuntimeData: ["title": "👩🏽‍🚀abc"]),
                       "👩🏽‍🚀a")
        XCTAssertEqual(CatalogRuntimePlaceholderResolver.resolve(text: token, catalogRuntimeData: [:]), "fallback")
        XCTAssertEqual(CatalogRuntimePlaceholderResolver.resolve(text: token, catalogRuntimeData: ["title": ""]), "fallback")
        XCTAssertEqual(TextComponentBNFHelper.replaceStates("%^STATE.TotalOffers:sliceText[Chars,1]^%",
                                                            currentOffer: "1", totalOffers: "12"), "1")
    }

    func testUnclaimedOperatorPlaceholdersKeepExistingFallbackRules() {
        XCTAssertEqual(OrphanedPlaceholderResolver.resolve(text: "%^DATA.creativeCopy.missing:sliceText[Chars,2]|fallback^%"),
                       "fallback")
        XCTAssertEqual(OrphanedPlaceholderResolver.resolve(text: "%^DATA.creativeCopy.missing:sliceText[Chars,2]|^%"), "")
        XCTAssertNil(OrphanedPlaceholderResolver.resolve(text: "%^DATA.creativeCopy.missing:sliceText[Chars,2]^%"))
    }

    func testChainedSliceOperationsCollapseToMinimumCountAndStillRejectInvalid() throws {
        let valid = BNFKeyAndNamespace(
            key: "title",
            namespace: .dataCreativeCopy,
            textOperations: [.sliceCharacters(50), .sliceCharacters(3), .sliceCharacters(20)]
        )
        XCTAssertEqual(try valid.applyingTextOperations(to: "abcdef"), "abc")

        let invalid = BNFKeyAndNamespace(
            key: "title",
            namespace: .dataCreativeCopy,
            textOperations: [.sliceCharacters(2), .invalid]
        )
        XCTAssertThrowsError(try invalid.applyingTextOperations(to: "abcdef"))
    }

    func testSliceOperationStopsJustPastMaxUTF16Length() throws {
        let chain = BNFKeyAndNamespace(
            key: "title",
            namespace: .dataCreativeCopy,
            textOperations: [.sliceCharacters(100)]
        )
        XCTAssertEqual(try chain.applyingTextOperations(to: "abcdefghij", maxLength: 4), "abcde")
    }

    func testSliceOperationBoundsOversizedComposedCharacterBeforeCopying() throws {
        let hugeCluster = "a" + String(repeating: "\u{0301}", count: 100_000)
        let sliced = BNFTextOperation.slicePrefix(of: hugeCluster, count: 1, maxUTF16Length: 4)
        XCTAssertEqual(sliced.utf16.count, 5)
    }

    func testSlicePrefixSplitsMultiScalarClustersSafelyAtUTF16Bound() {
        struct SliceCase {
            let value: String
            let count: Int
            let maxUTF16: Int
            let expected: String
        }
        let cases = [
            SliceCase(value: "abcde\u{0301}", count: 5, maxUTF16: 4, expected: "abcde"),
            SliceCase(value: "abcde\u{0301}", count: 10, maxUTF16: 4, expected: "abcde"),
            SliceCase(value: "abcde\u{0301}", count: 3, maxUTF16: 4, expected: "abc"),
            SliceCase(value: "aaaa\r\n", count: 5, maxUTF16: 4, expected: "aaaa\r"),
            SliceCase(value: "aaaa\r\n", count: 10, maxUTF16: 4, expected: "aaaa\r"),
            SliceCase(value: "aaaa🇺🇸", count: 5, maxUTF16: 4, expected: "aaaa\u{1F1FA}"),
            SliceCase(value: "aaaa🇺🇸", count: 10, maxUTF16: 4, expected: "aaaa\u{1F1FA}"),
            SliceCase(value: "aaaa👨‍👩‍👧‍👦", count: 5, maxUTF16: 4, expected: "aaaa\u{1F468}"),
            SliceCase(value: "aaaa👨‍👩‍👧‍👦", count: 10, maxUTF16: 4, expected: "aaaa\u{1F468}"),
            SliceCase(value: "e\u{0301}", count: 2, maxUTF16: 0, expected: "e")
        ]
        for testCase in cases {
            let sliced = BNFTextOperation.slicePrefix(
                of: testCase.value,
                count: testCase.count,
                maxUTF16Length: testCase.maxUTF16
            )
            XCTAssertEqual(sliced, testCase.expected)
        }
    }

    func testPerTokenAlternativeAndOperationLimitsAreEnforced() {
        let tooManyAlternatives = Array(repeating: "DATA.creativeCopy.title",
                                        count: BNFExpansionLimits.maxAlternativesPerToken + 1).joined(separator: "|")
        let parsedAlternatives = PropertyChainDataParser().parse(propertyChain: "%^\(tooManyAlternatives)^%")
        XCTAssertTrue(parsedAlternatives.parseableChains.isEmpty)
        XCTAssertNil(parsedAlternatives.defaultValue)
        XCTAssertTrue(parsedAlternatives.exceededAlternativeLimit)
        XCTAssertFalse(PlaceholderValidator().isValid(data: tooManyAlternatives))

        let tooManyRuntimeAlternatives = Array(repeating: "DATA.catalogRuntime.title",
                                               count: BNFExpansionLimits.maxAlternativesPerToken + 1).joined(separator: "|")
        XCTAssertEqual(CatalogRuntimePlaceholderResolver.resolve(text: "%^\(tooManyRuntimeAlternatives)^%",
                                                                 catalogRuntimeData: ["title": "ok"]), "")

        let tooManyOperations = "DATA.creativeCopy.title" +
            String(repeating: ":sliceText[Chars,2]", count: BNFExpansionLimits.maxTextOperationsPerAlternative + 1)
        let parsedOperations = PropertyChainDataParser().parse(propertyChain: "%^\(tooManyOperations)^%")
        XCTAssertEqual(parsedOperations.parseableChains.first?.textOperations, [.invalid])
        XCTAssertFalse(parsedOperations.exceededAlternativeLimit)
        XCTAssertFalse(PlaceholderValidator().isValid(data: tooManyOperations))
    }

    func testAlternativeLimitRejectionBlanksRenderedCopyConsistentlyAcrossConsumers() {
        let overLimitCount = BNFExpansionLimits.maxAlternativesPerToken + 1

        let creativeChain = Array(repeating: "DATA.creativeCopy.title", count: overLimitCount).joined(separator: "|")
        let creativeOffer = ModelTestData.PageModelData.withBNF().layoutPlugins?.first?.slots[0].offer
        XCTAssertThrowsError(
            try CreativeDataExtractor().extractDataRepresentedBy(
                String.self,
                propertyChain: creativeChain,
                responseKey: nil,
                from: creativeOffer
            )
        ) { error in
            XCTAssertEqual(error as? BNFPlaceholderError, .alternativeLimitExceeded)
        }
        let creativeModel = BasicTextViewModel(
            value: "Prefix %^\(creativeChain)^% suffix",
            defaultStyle: nil,
            pressedStyle: nil,
            hoveredStyle: nil,
            disabledStyle: nil,
            layoutState: nil,
            diagnosticService: nil
        )
        CreativeMapper().map(consumer: .basicText(creativeModel), context: .generic(creativeOffer))
        XCTAssertEqual(creativeModel.currentTemplateText, "")

        let catalogChain = Array(repeating: "DATA.catalogItem.title", count: overLimitCount).joined(separator: "|")
        let catalogItem = ModelTestData.CatalogPageModelData.withBNF()
            .layoutPlugins?.first?.slots[0].offer?.catalogItems?.first
        XCTAssertThrowsError(
            try CatalogDataExtractor().extractDataRepresentedBy(
                String.self,
                propertyChain: catalogChain,
                responseKey: nil,
                from: catalogItem
            )
        ) { error in
            XCTAssertEqual(error as? BNFPlaceholderError, .alternativeLimitExceeded)
        }
        if let catalogItem {
            let catalogModel = BasicTextViewModel(
                value: "Prefix %^\(catalogChain)^% suffix",
                defaultStyle: nil,
                pressedStyle: nil,
                hoveredStyle: nil,
                disabledStyle: nil,
                layoutState: nil,
                diagnosticService: nil
            )
            CatalogMapper().map(consumer: .basicText(catalogModel), context: catalogItem)
            XCTAssertEqual(catalogModel.currentTemplateText, "")
        } else {
            XCTFail("Expected catalog item fixture")
        }

        let txChain = Array(repeating: "DATA.transactionData.metadata.title", count: overLimitCount).joined(separator: "|")
        let txData = TransactionData(
            shippingAddress: nil,
            billingAddress: nil,
            paymentType: nil,
            supportedPaymentMethods: nil,
            isPartnerManagedPurchase: false,
            partnerPaymentReference: nil,
            confirmationRef: nil,
            metadata: ["title": "ok"]
        )
        XCTAssertThrowsError(
            try TransactionDataExtractor().extractDataRepresentedBy(
                String.self,
                propertyChain: txChain,
                responseKey: nil,
                from: txData
            )
        ) { error in
            XCTAssertEqual(error as? BNFPlaceholderError, .alternativeLimitExceeded)
        }
        let txModel = BasicTextViewModel(
            value: "Prefix %^\(txChain)^% suffix",
            defaultStyle: nil,
            pressedStyle: nil,
            hoveredStyle: nil,
            disabledStyle: nil,
            layoutState: nil,
            diagnosticService: nil
        )
        TransactionDataMapper().map(consumer: .basicText(txModel), context: txData)
        XCTAssertEqual(txModel.currentTemplateText, "")

        let stateChain = Array(repeating: "STATE.TotalOffers", count: overLimitCount).joined(separator: "|")
        let stateText = "Prefix %^\(stateChain)^% suffix"
        XCTAssertEqual(TextComponentBNFHelper.replaceStates(stateText, currentOffer: "1", totalOffers: "4"), "")
        XCTAssertEqual(
            TextComponentBNFHelper.replaceStates(
                NSAttributedString(string: stateText),
                currentOffer: "1",
                totalOffers: "4"
            ).string,
            ""
        )
        XCTAssertNil(OrphanedPlaceholderResolver.resolve(text: stateText))
    }
}
