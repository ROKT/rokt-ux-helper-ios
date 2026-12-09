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

    func test_expand_pastLengthCap_truncatesToTheCap() {
        let result = expand("ab %^a^%", maxLength: 10, ["a": String(repeating: "x", count: 50)])

        XCTAssertEqual(result.text, "ab xxxxxxx")
        XCTAssertEqual(result.truncation, .expandedLength)
    }

    func test_expand_lengthCapNeverSplitsACharacter() {
        // Each flag is four UTF-16 units; a cut at 6 would land inside the second one.
        let result = expand("%^a^%", maxLength: 6, ["a": "🇦🇺🇦🇺"])

        XCTAssertEqual(result.text, "🇦🇺")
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
        XCTAssertTrue(diagnostics.events.isEmpty)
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
