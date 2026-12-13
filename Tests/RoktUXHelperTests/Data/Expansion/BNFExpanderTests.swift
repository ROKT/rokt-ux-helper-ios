import XCTest
@testable import RoktUXHelper

final class BNFExpanderTests: XCTestCase {

    private var regex: NSRegularExpression {
        guard let regex = BNFExpander.deferredRegex else {
            preconditionFailure("the placeholder pattern compiles")
        }
        return regex
    }

    private func expand(
        _ text: String,
        maxPlaceholders: Int = BNFExpansionLimits.maxPlaceholderCount,
        maxLength: Int = BNFExpansionLimits.maxExpandedLength,
        _ values: [String: String]
    ) -> BNFExpander.Result {
        BNFExpander.expand(text, matching: regex, maxPlaceholders: maxPlaceholders, maxLength: maxLength) {
            values[$0.chain]
        }
    }

    // MARK: - Substitution

    func test_expand_substitutesEachTokenInPlace() {
        struct Case {
            let name: String
            let text: String
            let values: [String: String]
            let expected: String
        }
        let cases: [Case] = [
            Case(name: "no tokens", text: "plain text", values: ["a": "A"], expected: "plain text"),
            Case(name: "one token", text: "x %^a^% y", values: ["a": "A"], expected: "x A y"),
            Case(name: "repeated token", text: "%^a^%-%^a^%", values: ["a": "A"], expected: "A-A"),
            Case(name: "unowned token stays literal", text: "%^a^% %^b^%", values: ["a": "A"], expected: "A %^b^%"),
            Case(name: "empty value", text: "[%^a^%]", values: ["a": ""], expected: "[]"),
            Case(name: "shared delimiter: second stays literal", text: "%^a^%^b^%",
                 values: ["a": "A", "b": "B"], expected: "A^b^%"),
            Case(name: "multi-scalar neighbours", text: "👩🏽‍🚀%^a^%e\u{301}",
                 values: ["a": "A"], expected: "👩🏽‍🚀Ae\u{301}")
        ]
        for testCase in cases {
            let result = expand(testCase.text, testCase.values)
            XCTAssertEqual(result.text, testCase.expected, testCase.name)
            XCTAssertNil(result.truncation, testCase.name)
        }
    }

    func test_expand_neverRescansAResolvedValue() {
        // A value that carries placeholders must come out literally; rescanning it is how a
        // server-supplied value could expand itself.
        let result = expand("%^a^% %^b^%", ["a": "%^b^%%^b^%", "b": "B"])

        XCTAssertEqual(result.text, "%^b^%%^b^% B")
        XCTAssertNil(result.truncation)
    }

    func test_expand_resolvesNonSpliceableTokensSoTheyCanFailLoud() {
        struct Mandatory: Error {}
        var seen: [String] = []

        XCTAssertThrowsError(try BNFExpander.expand("%^a^%^b^%", matching: regex) { token in
            seen.append(token.chain)
            if token.chain == "b" { throw Mandatory() }
            return "A"
        })
        XCTAssertEqual(seen, ["a", "b"])
    }

    // MARK: - Placeholder-count cap

    func test_expand_pastPlaceholderCap_keepsResolvedPrefixAndDropsTheRest() {
        var resolveCalls = 0
        let result = BNFExpander.expand("1 %^a^% 2 %^a^% 3 %^a^% 4", matching: regex, maxPlaceholders: 2) { _ in
            resolveCalls += 1
            return "A"
        }

        XCTAssertEqual(result.text, "1 A 2 A 3 ")
        XCTAssertEqual(result.truncation, .placeholderCount)
        XCTAssertEqual(resolveCalls, 2)
    }

    func test_expand_placeholderCapKeepsSharedDelimiterForNextPass() {
        let result = expand("Price %^amount^%^suffix^%", maxPlaceholders: 1, ["suffix": " today"])

        XCTAssertEqual(result.text, "Price %^amount^%")
        XCTAssertEqual(result.truncation, .placeholderCount)
        XCTAssertEqual(expand(result.text, ["amount": "10"]).text, "Price 10")
    }

    func test_expand_exactlyAtPlaceholderCap_isNotTruncated() {
        let result = expand("%^a^% %^a^%", maxPlaceholders: 2, ["a": "A"])

        XCTAssertEqual(result.text, "A A")
        XCTAssertNil(result.truncation)
    }

    // MARK: - Output-length cap

    func test_expand_readsOnlyThroughTheFirstScalarPastTheBudget() {
        let template = NSAttributedString(string: "ab %^a^%")
        var reads = 0
        let replacement = AnySequence<Unicode.Scalar> {
            var scalars = "abcde🙂fg".unicodeScalars.makeIterator()
            return AnyIterator {
                reads += 1
                return scalars.next()
            }
        }

        let result = BNFExpander.expandWithScalars(template, matching: regex, maxLength: 8) { _ in replacement }

        XCTAssertEqual(result.text.string, "ab abcde")
        XCTAssertEqual(result.truncation, .expandedLength)
        XCTAssertEqual(reads, 6)
    }

    func test_expandPlainString_readsOnlyThroughTheFirstScalarPastTheBudget() {
        var reads = 0
        let replacement = AnySequence<Unicode.Scalar> {
            var scalars = "abcde🙂fg".unicodeScalars.makeIterator()
            return AnyIterator {
                reads += 1
                return scalars.next()
            }
        }

        let result = BNFExpander.expandWithScalars("ab %^a^%", matching: regex, maxLength: 8) { _ in replacement }

        XCTAssertEqual(result.text, "ab abcde")
        XCTAssertEqual(result.truncation, .expandedLength)
        XCTAssertEqual(reads, 6)
    }

    func test_expand_pastLengthCap_truncatesToTheCap() {
        let result = expand("ab %^a^%", maxLength: 10, ["a": String(repeating: "x", count: 50)])

        XCTAssertEqual(result.text, "ab xxxxxxx")
        XCTAssertEqual(result.truncation, .expandedLength)
    }

    func test_expand_lengthCapPreservesAuthoredSuffix() {
        let result = expand("Buy %^a^% today", maxLength: 17, ["a": "carrots and potatoes"])

        XCTAssertEqual(result.text, "Buy carrots today")
        XCTAssertEqual(result.truncation, .expandedLength)
    }

    func test_expand_creditsShorterReplacementsBeforeClipping() {
        let result = expand("%^a^% %^b^%", maxLength: 11, ["a": "pineapple", "b": "x"])

        XCTAssertEqual(result.text, "pineapple x")
        XCTAssertNil(result.truncation)
    }

    func test_expand_spendsSharedHeadroomOnlyOnce() {
        let result = expand("%^a^% %^b^% %^c^%", maxLength: 17, ["a": "pineapple", "b": "blueberry", "c": "x"])

        XCTAssertEqual(result.text, "pineapple blueb x")
        XCTAssertEqual(result.truncation, .expandedLength)
    }

    func test_expand_reusesAllowanceAfterClippingAtACharacterBoundary() {
        let result = expand("%^a^% %^b^%", maxLength: 12, ["a": "first🥇 for delivery", "b": "second"])

        XCTAssertEqual(result.text, "first second")
        XCTAssertEqual(result.truncation, .expandedLength)
    }

    func test_expand_reusesAllowanceWhileKeepingLookaheadForAPartialPrefix() {
        let result = expand("%^a^% %^b^%", maxLength: 12, ["a": "first🥇 for delivery", "b": "second delivery option"])

        XCTAssertEqual(result.text, "first second")
        XCTAssertEqual(result.truncation, .expandedLength)
    }

    func test_richTextNeverReturnsPartiallyExpandedMarkup() {
        let template = #"<a href="%^a^%">See details</a>"#
        let model = RichTextViewModel(
            value: template,
            defaultStyle: nil,
            openLinks: nil,
            layoutState: nil,
            eventService: nil,
            textBudget: BNFPlacementTextBudget(limit: 3)
        )

        let capped = model.expandMappedText { limit in
            expand(template, maxLength: limit, ["a": "https://example.com/details"])
        }
        XCTAssertEqual(capped.text, "")
        XCTAssertEqual(capped.truncation, .expandedLength)

        let intact = model.expandMappedText { limit in
            expand(template, maxLength: limit, ["a": "/about"])
        }
        XCTAssertEqual(intact.text, #"<a href="/about">See details</a>"#)
        XCTAssertNil(intact.truncation)
    }

    func test_placementBudgetReturnsSpaceWhenAFieldIsReleased() {
        let budget = BNFPlacementTextBudget(limit: 4)
        var first: BNFPlacementTextBudget.Reservation? = .init(budget)
        let second = BNFPlacementTextBudget.Reservation(budget)
        let template = "%^a^%"
        func resolve(_ limit: Int) -> BNFExpander.Result {
            expand(template, maxLength: limit, ["a": "pineapple"])
        }

        XCTAssertEqual(first?.expand(base: template, resolve).text, "pineapple")
        XCTAssertEqual(second.expand(base: template, resolve).text, "pinea")
        first = nil
        XCTAssertEqual(second.expand(base: template, resolve).text, "pineapple")
    }

    func test_replacingCardReusesItsAllowanceWithoutRefundingItTwice() throws {
        let budget = BNFPlacementTextBudget(limit: 10)
        let sibling = BNFPlacementTextBudget.Reservation(budget)
        XCTAssertTrue(sibling.retainDisplay(length: 2, baseLength: 0))
        var outgoing: BNFPlacementTextBudget.Reservation?
        let (_, card) = try budget.buildCard {
            _ = try budget.buildCard {
                let display = BNFPlacementTextBudget.Reservation(budget)
                XCTAssertTrue(display.retainDisplay(length: 8, baseLength: 0))
                outgoing = display
            }
        }

        let (replacement, _) = try budget.buildCard(replacing: card) {
            let display = BNFPlacementTextBudget.Reservation(budget)
            XCTAssertEqual(display.displayLimit(baseLength: 0), 8)
            XCTAssertTrue(display.retainDisplay(length: 6, baseLength: 0))
            return display
        }

        withExtendedLifetime(replacement) {
            XCTAssertEqual(outgoing?.displayLimit(baseLength: 0), 0)
            XCTAssertEqual(outgoing?.retainDisplay(length: 1, baseLength: 0), false)
            outgoing = nil
            XCTAssertEqual(sibling.displayLimit(baseLength: 0), 4)
        }
    }

    func test_failedCardBuildRestoresTheOutgoingAllowance() throws {
        enum BuildError: Error { case invalidLayout }
        let budget = BNFPlacementTextBudget(limit: 8)
        let (outgoing, card) = try budget.buildCard {
            let display = BNFPlacementTextBudget.Reservation(budget)
            XCTAssertTrue(display.retainDisplay(length: 6, baseLength: 0))
            return display
        }
        var discarded: BNFPlacementTextBudget.Reservation?
        let sibling = BNFPlacementTextBudget.Reservation(budget)

        func buildReplacement() throws -> BNFPlacementTextBudget.Reservation {
            let display = BNFPlacementTextBudget.Reservation(budget)
            XCTAssertTrue(display.retainDisplay(length: 8, baseLength: 0))
            discarded = display
            throw BuildError.invalidLayout
        }
        XCTAssertThrowsError(try budget.buildCard(replacing: card, buildReplacement))

        XCTAssertEqual(outgoing.displayLimit(baseLength: 0), 8)
        XCTAssertEqual(discarded?.displayLimit(baseLength: 0), 0)
        discarded = nil
        XCTAssertEqual(sibling.displayLimit(baseLength: 0), 2)
    }

    func test_cardCannotBeReplacedByAnotherPlacement() throws {
        let owner = BNFPlacementTextBudget(limit: 8)
        let other = BNFPlacementTextBudget(limit: 0)
        let (display, card) = try owner.buildCard {
            let display = BNFPlacementTextBudget.Reservation(owner)
            XCTAssertTrue(display.retainDisplay(length: 6, baseLength: 0))
            return display
        }

        XCTAssertThrowsError(try other.buildCard(replacing: card) { XCTFail("foreign card must not build") })
        XCTAssertEqual(display.displayLimit(baseLength: 0), 8)
        XCTAssertEqual(BNFPlacementTextBudget.Reservation(other).displayLimit(baseLength: 0), 0)
    }

    func test_placementBudgetReturnsOnlyTheDiscardedGrowthForAFinalLabel() {
        let budget = BNFPlacementTextBudget(limit: 8)
        let label = BNFPlacementTextBudget.Field(budget)
        let sibling = BNFPlacementTextBudget.Reservation(budget)
        let base = "Name"
        let mapped = label.template.expand(base: base) { _ in .init(text: "  Name", truncation: nil) }
        let output = label.runtime.expand(base: mapped.text) { _ in .init(text: "  Name + ", truncation: nil) }
        let trimmed = output.text.trimmingCharacters(in: .whitespacesAndNewlines)
        label.retainFinalOutput(trimmed, base: base)

        _ = sibling.expand(base: base) { length in
            XCTAssertEqual(length, base.utf16.count + 6)
            return .init(text: base, truncation: nil)
        }
    }

    func test_placementBudgetReturnsSpaceWhenFinalLabelResolutionShortensTheTemplate() {
        let budget = BNFPlacementTextBudget(limit: 8)
        let label = BNFPlacementTextBudget.Field(budget)
        let sibling = BNFPlacementTextBudget.Reservation(budget)
        let base = "Name"
        let mapped = label.template.expand(base: base) { _ in .init(text: "Given name", truncation: nil) }
        let resolved = label.runtime.expand(base: mapped.text) { _ in .init(text: "Name", truncation: nil) }
        label.retainFinalOutput(resolved.text, base: base)

        _ = sibling.expand(base: base) { length in
            XCTAssertEqual(length, base.utf16.count + 8)
            return .init(text: base, truncation: nil)
        }
    }

    func test_placementBudgetKeepsOnlyNetFinalLabelGrowthAfterMapperShortening() {
        let budget = BNFPlacementTextBudget(limit: 8)
        let label = BNFPlacementTextBudget.Field(budget)
        let sibling = BNFPlacementTextBudget.Reservation(budget)
        let base = "Name"
        let mapped = label.template.expand(base: base) { _ in .init(text: "Hi", truncation: nil) }
        let output = label.runtime.expand(base: mapped.text) { _ in .init(text: "Hi 🌱", truncation: nil) }
        label.retainFinalOutput(output.text, base: base)

        _ = sibling.expand(base: base) { length in
            // The final string is one UTF-16 unit longer than the authored text.
            XCTAssertEqual(length, base.utf16.count + 7)
            return .init(text: base, truncation: nil)
        }
    }

    func test_expand_lengthCapNeverSplitsACharacter() {
        // Each flag is four UTF-16 units; a cut at 6 would land inside the second one.
        let result = expand("%^a^%", maxLength: 6, ["a": "🇦🇺🇦🇺"])

        XCTAssertEqual(result.text, "🇦🇺")
        XCTAssertEqual(result.truncation, .expandedLength)
    }

    func test_expand_lengthCapUsesTheGraphemeBoundaryAcrossTheSplice() {
        let result = expand("🇦%^a^%", maxLength: 7, ["a": "🇺🇳🇿"])

        XCTAssertEqual(result.text, "🇦🇺")
        XCTAssertEqual(result.truncation, .expandedLength)
    }

    func test_expand_lengthCapDoesNotSplitAJoinedEmoji() {
        let result = expand("%^a^%", maxLength: 7, ["a": "a👩🏽‍🚀b"])

        XCTAssertEqual(result.text, "a")
        XCTAssertEqual(result.truncation, .expandedLength)
    }

    func test_expand_lengthCapDoesNotSplitACRLF() {
        let result = expand("%^a^%", maxLength: 6, ["a": "Hello\r\nworld"])

        XCTAssertEqual(result.text, "Hello")
        XCTAssertEqual(result.truncation, .expandedLength)
    }

    func test_expand_replacementEndingAtLengthCap_isNotTruncated() {
        let result = expand("ab %^a^%", maxLength: 10, ["a": "1234567"])

        XCTAssertEqual(result.text, "ab 1234567")
        XCTAssertNil(result.truncation)
    }

    func test_expand_lengthCapChecksCombiningMarkBeyondCutoff() {
        let result = expand("abcdE%^a^%", maxLength: 10, ["a": "fghiX\u{301}jkl"])

        XCTAssertEqual(result.text, "abcdEfghi")
        XCTAssertEqual(result.truncation, .expandedLength)
    }

    func test_expand_templateLongerThanCap_isNotCutWhenItDoesNotGrow() {
        let template = String(repeating: "t", count: 20) + "%^a^%"
        let result = expand(template, maxLength: 10, ["a": "%^a^%"])

        XCTAssertEqual(result.text, template)
        XCTAssertNil(result.truncation)
    }

    func test_expand_maxBudgetPayload_staysWithinTimeAndSize() {
        // Every placeholder resolves to a value as large as the whole cap and itself full of
        // placeholders: the worst a single response can ask of one pass.
        let hostile = String(repeating: "%^a^%", count: BNFExpansionLimits.maxExpandedLength/5)
        let template = String(repeating: "%^a^%", count: BNFExpansionLimits.maxPlaceholderCount * 4)

        let start = Date()
        let result = expand(template, ["a": hostile])
        let elapsed = Date().timeIntervalSince(start)

        XCTAssertLessThanOrEqual((result.text as NSString).length, BNFExpansionLimits.maxExpandedLength)
        XCTAssertEqual(result.truncation, .expandedLength)
        XCTAssertLessThan(elapsed, 2, "one capped pass must not scale with the hostile fan-out")
    }

    // MARK: - Attributed strings

    func test_expand_plainAndAttributedPreserveUnicodeAroundAdjacentReplacements() {
        let template = "👩🏽‍🚀%^a^%%^b^%\u{301} café"
        let values = ["a": "", "b": "e"]
        let plain = expand(template, values)
        let attributed = BNFExpander.expand(NSAttributedString(string: template), matching: regex) {
            values[$0.chain]
        }

        XCTAssertTrue(plain.text.utf8.elementsEqual("👩🏽‍🚀e\u{301} café".utf8))
        XCTAssertTrue(attributed.text.string.utf8.elementsEqual(plain.text.utf8))
        XCTAssertEqual(attributed.truncation, plain.truncation)
    }

    func test_expandAttributed_unownedPlaceholderKeepsOriginalText() {
        let text = NSAttributedString(string: "Price %^amount^%", attributes: [.kern: 2])
        var seen: [String] = []

        let result = BNFExpander.expand(text, matching: regex) { token in
            seen.append(token.chain)
            return nil
        }

        XCTAssertTrue(result.text === text)
        XCTAssertEqual(seen, ["amount"])
        XCTAssertNil(result.truncation)
    }

    func test_expandAttributed_replacementTakesTheTokensAttributes() {
        let text = NSMutableAttributedString(string: "x ")
        text.append(NSAttributedString(string: "%^a^%", attributes: [.kern: 2]))
        text.append(NSAttributedString(string: " y"))

        let result = BNFExpander.expand(text, matching: regex) { _ in "AB" }

        XCTAssertEqual(result.text.string, "x AB y")
        XCTAssertEqual(result.text.attribute(.kern, at: 2, effectiveRange: nil) as? Int, 2)
        XCTAssertNil(result.text.attribute(.kern, at: 0, effectiveRange: nil))
        XCTAssertNil(result.text.attribute(.kern, at: 5, effectiveRange: nil))
        XCTAssertNil(result.truncation)
    }

    func test_expandAttributed_truncatedReplacementKeepsTheTokensAttributes() {
        let text = NSMutableAttributedString(string: "x ")
        text.append(NSAttributedString(string: "%^a^%", attributes: [.kern: 2]))

        let result = BNFExpander.expand(text, matching: regex, maxLength: 7) { _ in "ABCDEFG" }

        XCTAssertEqual(result.text.string, "x ABCDE")
        XCTAssertEqual(result.text.attribute(.kern, at: 2, effectiveRange: nil) as? Int, 2)
        XCTAssertEqual(result.truncation, .expandedLength)
    }

    // MARK: - Diagnostics

    func test_truncatedTextNode_reportsOneDiagnostic() {
        let diagnostics = RecordingDiagnostics()
        let template = Array(
            repeating: "%^DATA.creativeLink.foo | ok^%",
            count: BNFExpansionLimits.maxPlaceholderCount + 1
        ).joined(separator: " ")
        let model = BasicTextViewModel(
            value: template,
            defaultStyle: nil,
            pressedStyle: nil,
            hoveredStyle: nil,
            disabledStyle: nil,
            layoutState: LayoutState(),
            diagnosticService: diagnostics
        )

        model.updateDataBinding(dataBinding: .value(template))
        model.finalizePlaceholders()
        model.finalizePlaceholders()

        XCTAssertFalse(model.boundValue.isEmpty, "a capped line keeps its text")
        XCTAssertEqual(diagnostics.events.count, 1)
        XCTAssertEqual(diagnostics.events.first?[kErrorCode], kValidationErrorCode)
        XCTAssertEqual(diagnostics.events.first?[kErrorSeverity], Severity.warning.rawValue)
    }

    func test_untruncatedTextNode_reportsNothing() {
        let diagnostics = RecordingDiagnostics()
        let model = BasicTextViewModel(
            value: "%^DATA.creativeLink.foo | ok^%",
            defaultStyle: nil,
            pressedStyle: nil,
            hoveredStyle: nil,
            disabledStyle: nil,
            layoutState: LayoutState(),
            diagnosticService: diagnostics
        )

        model.updateDataBinding(dataBinding: .value("%^DATA.creativeLink.foo | ok^%"))
        model.finalizePlaceholders()

        XCTAssertEqual(model.boundValue, "ok")
        guard case .value(let retainedText) = model.dataBinding else {
            return XCTFail("Expected the finalized text binding")
        }
        XCTAssertEqual(retainedText, "ok")
        XCTAssertTrue(diagnostics.events.isEmpty)
    }

    func test_finalizedRichTextReplacesItsRetainedBinding() {
        let template = "<b>%^DATA.creativeLink.foo | ok^%</b>"
        let model = RichTextViewModel(
            value: template,
            defaultStyle: nil,
            openLinks: nil,
            layoutState: nil,
            eventService: nil
        )
        model.updateDataBinding(dataBinding: .value(template))
        model.finalizePlaceholders()

        guard case .value(let retainedText) = model.dataBinding else {
            return XCTFail("Expected the finalized rich text binding")
        }
        XCTAssertEqual(retainedText, "<b>ok</b>")
        XCTAssertEqual(model.boundValue, retainedText)
    }

    func test_fits_checksUTF16LengthAtBoundary() {
        XCTAssertTrue(BNFExpander.fits("abc", maxLength: 3))
        XCTAssertTrue(BNFExpander.fits("abc", maxLength: 4))
        XCTAssertFalse(BNFExpander.fits("abc", maxLength: 2))
        XCTAssertFalse(BNFExpander.fits("", maxLength: -1))
        XCTAssertTrue(BNFExpander.fits("", maxLength: 0))
        // Surrogate pair takes 2 UTF-16 code units.
        XCTAssertFalse(BNFExpander.fits("😀", maxLength: 1))
        XCTAssertTrue(BNFExpander.fits("😀", maxLength: 2))
    }

    func test_clip_boundsValueOnCharacterBoundary() {
        let within = BNFExpander.clip("abc", baseLength: 1, maxLength: 3)
        XCTAssertEqual(within, BNFExpander.Result(text: "abc", truncation: nil))

        let clipped = BNFExpander.clip("a😀b", baseLength: 1, maxLength: 2)
        XCTAssertEqual(clipped, BNFExpander.Result(text: "a", truncation: .expandedLength, clippedUTF16Ends: [1]))

        let authoredBase = BNFExpander.clip("abcdef", baseLength: 6, maxLength: 2)
        XCTAssertEqual(authoredBase, BNFExpander.Result(text: "abcdef", truncation: nil))
    }
}

private final class RecordingDiagnostics: DiagnosticServicing {
    let pluginInstanceGuid = "guid"
    let pluginConfigJWTToken = "jwt"
    let useDiagnosticEvents = true
    private(set) var events: [[String: String]] = []

    func sendEvent(
        _ eventType: RoktUXEventType,
        parentGuid: String,
        extraMetadata: [RoktEventNameValue],
        eventData: [String: String],
        objectData: [String: String]?,
        jwtToken: String
    ) {
        events.append(eventData)
    }
}
