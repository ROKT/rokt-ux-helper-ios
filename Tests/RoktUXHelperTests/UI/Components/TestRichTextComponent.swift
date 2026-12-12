import XCTest
import Combine
import SwiftUI
import ViewInspector
@testable import RoktUXHelper
import DcuiSchema
import SnapshotTesting

@available(iOS 15.0, *)
final class TestRichTextComponent: XCTestCase {

    func test_rich_text() throws {
        let view = TestPlaceHolder(layout: LayoutSchemaViewModel.richText(try get_model()))

        let text = try view.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(RichTextComponent.self)
            .actualView()
            .inspect()
            .find(ViewType.Text.self)

        // test custom modifier class
        let paddingModifier = try text.modifier(PaddingModifier.self)
        XCTAssertEqual(try paddingModifier.actualView().padding, FrameAlignmentProperty(top: 1, right: 0, bottom: 1, left: 8))

        // test the effect of custom modifier
        let padding = try text.padding()
        XCTAssertEqual(padding, EdgeInsets(top: 1.0, leading: 8.0, bottom: 17.0, trailing: 0.0))

        let model = try view.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(RichTextComponent.self)
            .actualView()
            .model
        let nsAttrString = model.attributedString

        XCTAssertEqual(nsAttrString.string, "ORDER Number: Uk171359906")

        // space-agnostic colour comparison
        let foregroundColor = nsAttrString.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor
        XCTAssertEqual(foregroundColor?.isEqualIgnoringSpaceContext(UIColor(hexString: "#AABBCC")), true)

        let font = nsAttrString.attribute(.font, at: 0, effectiveRange: nil) as? UIFont

        XCTAssertEqual(font?.fontDescriptor.symbolicTraits.contains(.traitBold), true)
        XCTAssertEqual(font?.fontDescriptor.symbolicTraits.contains(.traitItalic), true)

        let underlineRange = NSRange(location: 0, length: 5)
        let underlineText = nsAttrString.attributedSubstring(from: underlineRange)

        underlineText.enumerateAttributes(in: underlineRange, options: []) { (dict, _, _) in
            XCTAssertTrue(dict.keys.contains(.underlineStyle))
        }

        let strikeThroughRange = NSRange(location: 6, length: 6)
        let strikeThroughText = nsAttrString.attributedSubstring(from: strikeThroughRange)
        let strikeThroughTextRange = NSRange(location: 0, length: 6)

        strikeThroughText.enumerateAttributes(in: strikeThroughTextRange, options: []) { (dict, _, _) in
            XCTAssertTrue(dict.keys.contains(.strikethroughStyle))
        }

        // raw richtext
        let rawText = try view.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(RichTextComponent.self)
            .actualView()
        XCTAssertNil(rawText.linkStyle)

        XCTAssertEqual(rawText.horizontalAlignment, .start)

        XCTAssertNil(rawText.lineLimit)

        XCTAssertEqual(rawText.lineHeightPadding, 0)
        XCTAssertEqual(rawText.lineHeight, 0)
    }

    func test_rich_text_with_state() throws {
        let view = TestPlaceHolder(layout: LayoutSchemaViewModel.richText(try get_state_model()))

        let text = try view.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(RichTextComponent.self)
            .actualView()
            .inspect()
            .find(ViewType.Text.self)

        // test custom modifier class
        let paddingModifier = try text.modifier(PaddingModifier.self)
        XCTAssertEqual(try paddingModifier.actualView().padding, FrameAlignmentProperty(top: 1, right: 0, bottom: 1, left: 8))

        // test the effect of custom modifier
        let padding = try text.padding()
        XCTAssertEqual(padding, EdgeInsets(top: 1.0, leading: 8.0, bottom: 17.0, trailing: 0.0))

        let model = try view.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(RichTextComponent.self)
            .actualView()
            .model
        let nsAttrString = model.attributedString
        // Before state replacement
        XCTAssertEqual(nsAttrString.string, "%^STATE.IndicatorPosition^% ORDER Number:")

        // space-agnostic colour comparison
        let foregroundColor = nsAttrString.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor
        XCTAssertEqual(foregroundColor?.isEqualIgnoringSpaceContext(UIColor(hexString: "#AABBCC")), true)

        let font = nsAttrString.attribute(.font, at: 0, effectiveRange: nil) as? UIFont

        XCTAssertEqual(font?.fontDescriptor.symbolicTraits.contains(.traitBold), false)
        XCTAssertEqual(font?.fontDescriptor.symbolicTraits.contains(.traitItalic), false)

        // check min/max width/height
        let flexFrame = try text.flexFrame()
        XCTAssertEqual(flexFrame.minWidth, 10)
        XCTAssertEqual(flexFrame.maxWidth, 100)
        XCTAssertEqual(flexFrame.minHeight, 15)
        XCTAssertEqual(flexFrame.maxHeight, 150)

        // raw richtext
        let rawText = try view.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(RichTextComponent.self)
            .actualView()
        XCTAssertNil(rawText.linkStyle)

        XCTAssertEqual(rawText.horizontalAlignment, .start)
        // after state replacement
        XCTAssertEqual(rawText.model.stateReplacedAttributedString.string, "1 ORDER Number:")
        let colors = rawText.model.stateReplacedAttributedString.attribute(
            .foregroundColor,
            at: 0,
            effectiveRange: nil
        ) as? UIColor
        XCTAssertEqual(colors?.isEqualIgnoringSpaceContext(UIColor(hexString: "#AABBCC")), true)
        XCTAssertNil(rawText.lineLimit)

        XCTAssertEqual(rawText.lineHeightPadding, 0)
        XCTAssertEqual(rawText.lineHeight, 0)
    }

    func test_rich_text_with_app_config() throws {
        if let model = try get_dark_config_model() {

            let view = TestPlaceHolder(layout: model)

            let text = try view.inspect()
                .view(TestPlaceHolder.self)
                .view(EmbeddedComponent.self)
                .vStack()[0]
                .view(LayoutSchemaComponent.self)
                .view(RichTextComponent.self)
                .actualView()
                .inspect()
                .find(ViewType.Text.self)

            // test custom modifier class
            let paddingModifier = try text.modifier(PaddingModifier.self)
            XCTAssertEqual(
                try paddingModifier.actualView().padding,
                FrameAlignmentProperty(top: 1, right: 0, bottom: 1, left: 8)
            )

            // test the effect of custom modifier
            let padding = try text.padding()
            XCTAssertEqual(padding, EdgeInsets(top: 1.0, leading: 8.0, bottom: 17.0, trailing: 0.0))

            let model = try view.inspect()
                .view(TestPlaceHolder.self)
                .view(EmbeddedComponent.self)
                .vStack()[0]
                .view(LayoutSchemaComponent.self)
                .view(RichTextComponent.self)
                .actualView()
                .model
            let nsAttrString = model.attributedString

            XCTAssertEqual(nsAttrString.string, "ORDER Number: Uk171359906")

            // Test color mode to be dark
            let foregroundColor = nsAttrString.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor
            XCTAssertEqual(foregroundColor?.isEqualIgnoringSpaceContext(UIColor(hexString: "#000000")), true)
        }
    }

    // MARK: - Snapshots

    func testSnapshot() throws {
        assertRichTextSnapshot(try get_model(), width: 350, height: 350)
    }

    func testSnapshot_nilDefaultStyle() {
        let model = RichTextViewModel(
            value: "<b>Bold</b> and <i>italic</i> with <font color=#0066CC><a href='https://rokt.com'>a link</a></font>",
            defaultStyle: nil,
            openLinks: nil,
            layoutState: LayoutState(),
            eventService: nil
        )
        assertRichTextSnapshot(model)
    }

    func testSnapshot_nilTextStyle() {
        let model = RichTextViewModel(
            value: "<b>Bold</b> and <i>italic</i> text",
            defaultStyle: [RichTextStyle(dimension: nil, flexChild: nil, spacing: nil, background: nil, text: nil)],
            openLinks: nil,
            layoutState: LayoutState(),
            eventService: nil
        )
        assertRichTextSnapshot(model)
    }

    /// Multiple <p> blocks separated by paragraph spacing.
    func testSnapshot_paragraphs() {
        let model = RichTextViewModel(
            value: "<p>First paragraph with some text.</p>" +
                "<p>Second paragraph follows with vertical spacing.</p><p>Third paragraph.</p>",
            defaultStyle: nil,
            openLinks: nil,
            layoutState: LayoutState(),
            eventService: nil
        )
        assertRichTextSnapshot(model, height: 250)
    }

    /// Unordered list — bullet markers with hanging indent on wrapped lines.
    func testSnapshot_unorderedList() {
        let model = RichTextViewModel(
            value: "<ul><li>First item</li>" +
                "<li>Second item that is long enough to wrap onto a second line and verify the hanging indent</li>" +
                "<li>Third</li></ul>",
            defaultStyle: nil,
            openLinks: nil,
            layoutState: LayoutState(),
            eventService: nil
        )
        assertRichTextSnapshot(model, height: 250)
    }

    /// Ordered list — sequential numbering with hanging indent.
    func testSnapshot_orderedList() {
        let model = RichTextViewModel(
            value: "<ol><li>First</li>" +
                "<li>Second item with longer text that should wrap and align with the start of this text not the number</li>" +
                "<li>Third</li></ol>",
            defaultStyle: nil,
            openLinks: nil,
            layoutState: LayoutState(),
            eventService: nil
        )
        assertRichTextSnapshot(model, height: 250)
    }

    /// WYSIWYG pattern <li><p>...</p></li> — marker and text on the same line.
    func testSnapshot_listItemWithParagraph() {
        let model = RichTextViewModel(
            value: "<ul><li><p>WYSIWYG paragraph inside list item</p></li><li><p>Second paragraph item</p></li></ul>",
            defaultStyle: nil,
            openLinks: nil,
            layoutState: LayoutState(),
            eventService: nil
        )
        assertRichTextSnapshot(model)
    }

    /// List marker inherits surrounding font color (<font color>).
    func testSnapshot_listMarkerInheritsColor() {
        let model = RichTextViewModel(
            value: "<font color=#CC0066><ul><li>Marker and text both pink</li><li>Same on this line</li></ul></font>",
            defaultStyle: nil,
            openLinks: nil,
            layoutState: LayoutState(),
            eventService: nil
        )
        assertRichTextSnapshot(model)
    }

    // MARK: - HTML whitespace regression snapshots

    /// Pretty-printed `<li>` content with inline wrappers renders without
    /// extra line breaks or missing spaces at inline tag boundaries.
    func testSnapshot_prettyPrintedListItemsWithInlineSpans() {
        let value = """
        <ul>
        <li>
        <span><em><strong>High-quality, double-layered satin</strong></em> </span><span>cares for your hair while you sleep</span>
        </li>
        <li>
        <span>Helps maintain hair health by </span><span><em><strong>reducing friction and frizz</strong></em></span>
        </li>
        <li>Roomy fit <em><strong>preserves your hairstyle</strong></em> overnight</li>
        </ul>
        """
        let model = RichTextViewModel(
            value: value,
            defaultStyle: nil,
            openLinks: nil,
            layoutState: LayoutState(),
            eventService: nil
        )
        assertRichTextSnapshot(model, height: 300)
    }

    /// A lone space inside a link is underlined. When spaces occur on both
    /// sides of the opening tag, the first (plain) space survives collapse.
    func testSnapshot_linkWhitespaceBoundaries() {
        let model = RichTextViewModel(
            value: "Powered by <a href='https://example.com'>Example</a>"
                + "<br>Read<a href='https://example.com/terms'> terms </a>now"
                + "<br>Read <a href='https://example.com/terms'> terms </a>now",
            defaultStyle: [richTextStyle(fontSize: 20, lineHeight: 26)],
            linkStyle: [linkTextStyle()],
            openLinks: nil,
            layoutState: LayoutState(),
            eventService: nil
        )
        assertRichTextSnapshot(model, height: 180)
    }

    // MARK: - Block spacing regression snapshots

    //
    // These tests pin the inter-block spacing produced when a caller provides
    // a non-trivial `lineHeight` on the RichText style — the codepath fixed
    // by the `blockSpacerLineHeightRatio` scaling in `LightweightHTMLParser`.
    // Without the scaling, the invisible spacer between blocks renders at
    // the full lineHeight font size, producing a near-blank-line gap.

    /// Three `<p>` blocks rendered with a 20pt lineHeight.
    func testSnapshot_paragraphs_withLineHeight() {
        let model = RichTextViewModel(
            value: "<p>Alpha paragraph with text long enough to wrap onto a second line.</p>" +
                "<p>Bravo paragraph.</p><p>Charlie paragraph.</p>",
            defaultStyle: [richTextStyle(lineHeight: 20)],
            openLinks: nil,
            layoutState: LayoutState(),
            eventService: nil
        )
        assertRichTextSnapshot(model, height: 300)
    }

    /// Mixed `<p>` + `<ul>` + `<p>` with a non-trivial lineHeight.
    func testSnapshot_mixedParagraphsAndUnorderedList_withLineHeight() {
        let value = """
        <p>Alpha paragraph.</p>\
        <p>Bravo paragraph introducing a list:</p>\
        <ul>\
        <li>First item</li>\
        <li>Second item</li>\
        <li>Third item</li>\
        </ul>\
        <p>Charlie paragraph.</p>
        """
        let model = RichTextViewModel(
            value: value,
            defaultStyle: [richTextStyle(lineHeight: 20)],
            openLinks: nil,
            layoutState: LayoutState(),
            eventService: nil
        )
        assertRichTextSnapshot(model, height: 400)
    }

    /// Same shape as the mixed unordered test but with `<ol>` to lock
    /// numbered-list inter-item spacing at the same lineHeight.
    func testSnapshot_mixedParagraphsAndOrderedList_withLineHeight() {
        let value = """
        <p>Alpha paragraph introducing a numbered list:</p>\
        <ol>\
        <li>First step</li>\
        <li>Second step</li>\
        <li>Third step</li>\
        </ol>\
        <p>Bravo paragraph.</p>
        """
        let model = RichTextViewModel(
            value: value,
            defaultStyle: [richTextStyle(lineHeight: 20)],
            openLinks: nil,
            layoutState: LayoutState(),
            eventService: nil
        )
        assertRichTextSnapshot(model, height: 350)
    }

    /// Larger lineHeight (32pt) — heading-style typography. Confirms the
    /// gap scales with typography without becoming a blank line.
    func testSnapshot_paragraphs_withLargeLineHeight() {
        let model = RichTextViewModel(
            value: "<p>Alpha heading paragraph.</p><p>Bravo heading paragraph.</p>",
            defaultStyle: [richTextStyle(fontSize: 20, lineHeight: 32)],
            openLinks: nil,
            layoutState: LayoutState(),
            eventService: nil
        )
        assertRichTextSnapshot(model, height: 250)
    }

    // MARK: - List item CSS-margin parity snapshots

    //
    // CSS analogue: bare `<li>` has `margin: 0` so adjacent items sit flush.
    // A `<p>` child contributes its own margin, producing a visible gap
    // between adjacent `<li>` items. These snapshots pin both shapes with
    // a non-trivial lineHeight so the difference is visible.

    /// Bare `<li>` siblings — no inter-item gap, even with lineHeight set.
    func testSnapshot_bareListItems_withLineHeight() {
        let model = RichTextViewModel(
            value: "<ul><li>First bare item</li><li>Second bare item</li><li>Third bare item</li></ul>",
            defaultStyle: [richTextStyle(lineHeight: 20)],
            openLinks: nil,
            layoutState: LayoutState(),
            eventService: nil
        )
        assertRichTextSnapshot(model, height: 250)
    }

    /// `<li><p>...</p></li>` siblings — gap from the inherited `<p>` margin.
    func testSnapshot_listItemsWithParagraphs_withLineHeight() {
        let value = """
        <ul>\
        <li><p>First item with paragraph</p></li>\
        <li><p>Second item with paragraph</p></li>\
        <li><p>Third item with paragraph</p></li>\
        </ul>
        """
        let model = RichTextViewModel(
            value: value,
            defaultStyle: [richTextStyle(lineHeight: 20)],
            openLinks: nil,
            layoutState: LayoutState(),
            eventService: nil
        )
        assertRichTextSnapshot(model, height: 250)
    }

    /// Mixed siblings — locks the "previous-sibling carries the margin" rule:
    /// `<li><p>`-then-bare gets a gap (from the prior `<p>`), bare-then-`<li><p>`
    /// does not (the heuristic doesn't look ahead).
    func testSnapshot_mixedBareAndParagraphListItems_withLineHeight() {
        let value = """
        <ul>\
        <li><p>Paragraph item one</p></li>\
        <li>Bare item two</li>\
        <li>Bare item three</li>\
        <li><p>Paragraph item four</p></li>\
        </ul>
        """
        let model = RichTextViewModel(
            value: value,
            defaultStyle: [richTextStyle(lineHeight: 20)],
            openLinks: nil,
            layoutState: LayoutState(),
            eventService: nil
        )
        assertRichTextSnapshot(model, height: 300)
    }

    // MARK: - Helpers

    private func richTextStyle(
        fontSize: Float = 14,
        lineHeight: Float,
        textTransform: TextTransform? = nil,
        textColor: ThemeColor? = nil
    ) -> RichTextStyle {
        RichTextStyle(
            dimension: nil,
            flexChild: nil,
            spacing: nil,
            background: nil,
            text: TextStylingProperties(
                textColor: textColor,
                fontSize: fontSize,
                fontFamily: nil,
                fontWeight: nil,
                lineHeight: lineHeight,
                horizontalTextAlign: nil,
                baselineTextAlign: nil,
                fontStyle: nil,
                textTransform: textTransform,
                letterSpacing: nil,
                textDecoration: nil,
                lineLimit: nil
            )
        )
    }

    private func linkTextStyle(textTransform: TextTransform? = nil) -> InLineTextStyle {
        InLineTextStyle(text: InlineTextStylingProperties(
            textColor: ThemeColor(light: "#0066CC", dark: nil),
            fontSize: nil,
            fontFamily: nil,
            fontWeight: nil,
            baselineTextAlign: nil,
            fontStyle: nil,
            textTransform: textTransform,
            letterSpacing: 1,
            textDecoration: .underline
        ))
    }

    private func assertRichTextSnapshot(
        _ model: RichTextViewModel,
        colorMode: RoktUXConfig.ColorMode? = .light,
        width: CGFloat = 350,
        height: CGFloat = 200,
        file: StaticString = #file,
        testName: String = #function,
        line: UInt = #line
    ) {
        model.transformValueToAttributedString(colorMode)
        waitForAttributedStringConversion(on: model, timeout: 2.0)

        let view = TestPlaceHolder(layout: LayoutSchemaViewModel.richText(model))
            .frame(width: width, height: height)

        let hostingController = UIHostingController(rootView: view)
        assertSnapshot(
            of: hostingController,
            as: .image(on: snapshotDevice, precision: snapshotPrecision, perceptualPrecision: snapshotPerceptualPrecision),
            file: file,
            testName: testName,
            line: line
        )
    }

    // MARK: - Nil / empty defaultStyle tests

    func test_rich_text_nil_default_style_still_parses_html() {
        let html = "<b>Bold</b> and <i>italic</i>"
        let model = RichTextViewModel(
            value: html,
            defaultStyle: nil,
            openLinks: nil,
            layoutState: LayoutState(),
            eventService: nil
        )
        model.transformValueToAttributedString(.light)
        waitForAttributedStringConversion(on: model, timeout: 2.0)

        XCTAssertEqual(model.attributedString.string, "Bold and italic")
        XCTAssertFalse(model.attributedString.string.contains("<b>"))
        XCTAssertFalse(model.attributedString.string.contains("<i>"))
    }

    func test_rich_text_empty_default_style_still_parses_html() {
        let html = "<b>Bold</b> and <i>italic</i>"
        let model = RichTextViewModel(
            value: html,
            defaultStyle: [],
            openLinks: nil,
            layoutState: LayoutState(),
            eventService: nil
        )
        model.transformValueToAttributedString(.light)
        waitForAttributedStringConversion(on: model, timeout: 2.0)

        XCTAssertEqual(model.attributedString.string, "Bold and italic")
        XCTAssertFalse(model.attributedString.string.contains("<b>"))
    }

    func test_rich_text_nil_text_property_still_parses_html() {
        let html = "<b>Bold</b> text"
        let style = RichTextStyle(dimension: nil, flexChild: nil, spacing: nil, background: nil, text: nil)
        let model = RichTextViewModel(
            value: html,
            defaultStyle: [style],
            openLinks: nil,
            layoutState: LayoutState(),
            eventService: nil
        )
        model.transformValueToAttributedString(.light)
        waitForAttributedStringConversion(on: model, timeout: 2.0)

        XCTAssertEqual(model.attributedString.string, "Bold text")
        XCTAssertFalse(model.attributedString.string.contains("<b>"))
    }

    func test_rich_text_nil_default_style_preserves_bold() {
        let html = "<b>Bold</b> normal"
        let model = RichTextViewModel(
            value: html,
            defaultStyle: nil,
            openLinks: nil,
            layoutState: LayoutState(),
            eventService: nil
        )
        model.transformValueToAttributedString(.light)
        waitForAttributedStringConversion(on: model, timeout: 2.0)

        XCTAssertEqual(model.attributedString.string, "Bold normal")

        let boldFont = model.attributedString.attribute(.font, at: 0, effectiveRange: nil) as? UIFont
        XCTAssertNotNil(boldFont)
        XCTAssertEqual(boldFont?.fontDescriptor.symbolicTraits.contains(.traitBold), true)

        let plainFont = model.attributedString.attribute(.font, at: 5, effectiveRange: nil) as? UIFont
        XCTAssertNotNil(plainFont)
        XCTAssertEqual(plainFont?.fontDescriptor.symbolicTraits.contains(.traitBold), false)
    }

    func test_rich_text_nil_default_style_preserves_link() {
        let html = "Click <a href='https://rokt.com'>here</a>"
        let model = RichTextViewModel(
            value: html,
            defaultStyle: nil,
            openLinks: nil,
            layoutState: LayoutState(),
            eventService: nil
        )
        model.transformValueToAttributedString(.light)
        waitForAttributedStringConversion(on: model, timeout: 2.0)

        XCTAssertEqual(model.attributedString.string, "Click here")
        let link = model.attributedString.attribute(.link, at: 6, effectiveRange: nil)
        XCTAssertNotNil(link)
    }

    func test_base_transform_changes_visible_text_without_changing_link_url() {
        let html = "<a href='https://example.com/CaseSensitive'>read terms</a>"
        let model = RichTextViewModel(
            value: html,
            defaultStyle: [richTextStyle(lineHeight: 20, textTransform: .uppercase)],
            openLinks: nil,
            layoutState: LayoutState(),
            eventService: nil
        )

        model.transformValueToAttributedString(.light)
        waitForAttributedStringConversion(on: model, equals: "READ TERMS")
        XCTAssertEqual(model.boundValue, html)
        XCTAssertEqual(
            model.attributedString.attribute(.link, at: 0, effectiveRange: nil) as? URL,
            URL(string: "https://example.com/CaseSensitive")
        )
    }

    func test_capitalize_continues_across_inline_style_boundaries() {
        let model = RichTextViewModel(
            value: "hel<b>lo</b> wORLD iPhone",
            defaultStyle: [richTextStyle(lineHeight: 20, textTransform: .capitalize)],
            openLinks: nil,
            layoutState: LayoutState(),
            eventService: nil
        )

        // Like CSS and Android, only the first letter of each word changes.
        model.transformValueToAttributedString(.light)
        waitForAttributedStringConversion(on: model, equals: "Hello WORLD IPhone")
        let boldFont = model.attributedString.attribute(.font, at: 3, effectiveRange: nil) as? UIFont
        XCTAssertEqual(boldFont?.fontDescriptor.symbolicTraits.contains(.traitBold), true)
    }

    func test_base_transform_keeps_styles_when_length_changes() {
        let model = RichTextViewModel(
            value: "stra<b>ß</b>e",
            defaultStyle: [richTextStyle(lineHeight: 20, textTransform: .uppercase)],
            openLinks: nil,
            layoutState: LayoutState(),
            eventService: nil
        )

        model.transformValueToAttributedString(.light)
        waitForAttributedStringConversion(on: model, equals: "STRASSE")
        let isBold = (0..<7).map { index in
            let font = model.attributedString.attribute(.font, at: index, effectiveRange: nil) as? UIFont
            return font?.fontDescriptor.symbolicTraits.contains(.traitBold) == true
        }
        XCTAssertEqual(isBold, [false, false, false, false, true, true, false])
    }

    func test_base_transform_updates_when_breakpoint_changes() {
        let model = RichTextViewModel(
            value: "Read <b>terms</b>",
            defaultStyle: [
                richTextStyle(lineHeight: 20, textTransform: .uppercase),
                richTextStyle(lineHeight: 20)
            ],
            openLinks: nil,
            layoutState: LayoutState(),
            eventService: nil
        )

        model.transformValueToAttributedString(.light)
        waitForAttributedStringConversion(on: model, equals: "READ TERMS")
        model.breakpointIndex = 1
        model.transformValueToAttributedString(.light)
        waitForAttributedStringConversion(on: model, equals: "Read terms")
    }

    func test_expanding_link_transform_styles_all_characters_and_keeps_later_link() {
        let model = RichTextViewModel(
            value: "<a href='https://example.com/first'>ß</a> then <a href='https://example.com/second'>next</a>",
            defaultStyle: nil,
            linkStyle: [linkTextStyle(textTransform: .uppercase)],
            openLinks: nil,
            layoutState: LayoutState(),
            eventService: nil
        )

        model.transformValueToAttributedString(.light)
        waitForAttributedStringConversion(on: model, equals: "SS then NEXT")
        let text = model.attributedString
        for index in [0, 1] {
            XCTAssertEqual(text.attribute(.link, at: index, effectiveRange: nil) as? URL,
                           URL(string: "https://example.com/first"))
            XCTAssertEqual(text.attribute(.underlineStyle, at: index, effectiveRange: nil) as? Int, 1)
            XCTAssertEqual(text.attribute(.kern, at: index, effectiveRange: nil) as? CGFloat, 1)
        }
        XCTAssertNil(text.attribute(.link, at: 2, effectiveRange: nil))
        XCTAssertEqual(text.attribute(.link, at: 8, effectiveRange: nil) as? URL,
                       URL(string: "https://example.com/second"))
        XCTAssertEqual(text.attribute(.underlineStyle, at: 11, effectiveRange: nil) as? Int, 1)
    }

    func test_link_capitalize_continues_words_around_links() {
        let model = RichTextViewModel(
            value: "under<a href='https://example.com/a'>ground</a>, "
                + "<a href='https://example.com/b'>fir</a><a href='https://example.com/c'>st</a> and "
                + "<a href='https://example.com/d'>terms of use</a>",
            defaultStyle: nil,
            linkStyle: [linkTextStyle(textTransform: .capitalize)],
            openLinks: nil,
            layoutState: LayoutState(),
            eventService: nil
        )

        // Like CSS, a link that starts mid-word does not start a new word.
        model.transformValueToAttributedString(.light)
        waitForAttributedStringConversion(on: model, equals: "underground, First and Terms Of Use")
    }

    func test_link_transform_replaces_base_transform() {
        // As in CSS, a link's own transform replaces the inherited one.
        let cases: [(TextTransform, String)] = [
            (.capitalize, "READ Terms Of Use"),
            (TextTransform.none, "READ terms of use")
        ]
        for (linkTransform, expected) in cases {
            let model = RichTextViewModel(
                value: "read <a href='https://example.com/terms'>terms of use</a>",
                defaultStyle: [richTextStyle(lineHeight: 20, textTransform: .uppercase)],
                linkStyle: [linkTextStyle(textTransform: linkTransform)],
                openLinks: nil,
                layoutState: LayoutState(),
                eventService: nil
            )

            model.transformValueToAttributedString(.light)
            waitForAttributedStringConversion(on: model, equals: expected)
        }
    }

    func test_link_survives_when_casing_does_not_fit() throws {
        let target = try XCTUnwrap(URL(string: "https://example.com/terms"))
        let result = "<a href='https://example.com/terms'>ß</a>".htmlToAttributedString(
            textColorHex: nil,
            uiFont: nil,
            linkStyles: linkTextStyle(textTransform: .uppercase).text,
            colorScheme: .light,
            maximumStyledLength: 1,
            retainDisplay: { $0 <= 1 }
        )

        XCTAssertEqual(result.string, "ß")
        let link = result.length > 0 ? result.attribute(.link, at: 0, effectiveRange: nil) as? URL : nil
        XCTAssertEqual(link, target)
    }

    func test_fallback_text_uses_base_transform() {
        let model = RichTextViewModel(
            value: "read terms",
            defaultStyle: [richTextStyle(lineHeight: 20, textTransform: .uppercase)],
            openLinks: nil,
            layoutState: LayoutState(),
            eventService: nil
        )

        XCTAssertEqual(model.stateReplacedText, "READ TERMS")
        XCTAssertEqual(model.boundValue, "read terms")
    }

    @MainActor
    func test_markup_is_not_used_as_plain_fallback() {
        let model = RichTextViewModel(
            value: "<a href='https://example.com/terms'>Terms</a>",
            defaultStyle: nil,
            openLinks: nil,
            layoutState: nil,
            eventService: nil,
            textBudget: BNFPlacementTextBudget(limit: 0)
        )

        XCTAssertTrue(model.stateReplacedText.isEmpty)
        model.updateAttributedString(.light)
        waitForAttributedStringConversion(on: model, equals: "Terms")
    }

    @MainActor
    func test_literal_ampersands_are_visible_in_the_plain_fallback() {
        let value = "R&D: Shipping & returns"
        let model = RichTextViewModel(value: value, defaultStyle: nil, openLinks: nil, layoutState: nil, eventService: nil)

        XCTAssertEqual(model.stateReplacedText, value)
    }

    @MainActor
    func test_entities_are_not_displayed_as_plain_fallback() {
        let value = "Shipping &amp; returns"
        let model = RichTextViewModel(value: value, defaultStyle: nil, openLinks: nil, layoutState: nil, eventService: nil)

        XCTAssertTrue(model.stateReplacedText.isEmpty)
        model.updateAttributedString(.light)
        waitForAttributedStringConversion(on: model, equals: "Shipping & returns")
    }

    @MainActor
    func test_capped_plain_rich_text_preserves_authored_copy() {
        let state = LayoutState()
        let token = "%^DATA.catalogRuntime.title^%"
        let template = "R&D: Shipping & returns: \(token) today"
        let title = "the standard delivery information for this order"
        state.items[LayoutState.catalogRuntimeDataKey] = ["title": title]
        let model = RichTextViewModel(
            value: template,
            defaultStyle: nil,
            openLinks: nil,
            layoutState: state,
            eventService: nil,
            textBudget: BNFPlacementTextBudget(limit: 0)
        )

        model.updateDataBinding(dataBinding: .value(template))
        let expected = "R&D: Shipping & returns: \(title.prefix(token.utf16.count)) today"
        XCTAssertEqual(model.boundValue, expected)
        XCTAssertEqual(model.stateReplacedText, expected)
        model.updateAttributedString(.light)
        waitForAttributedStringConversion(on: model, equals: expected)
    }

    @MainActor
    func test_capped_rich_text_does_not_display_a_partial_entity() {
        let state = LayoutState()
        let token = "%^DATA.catalogRuntime.title^%"
        let title = String(repeating: "a", count: token.utf16.count - 3) + "&amp; returns"
        state.items[LayoutState.catalogRuntimeDataKey] = ["title": title]
        let model = RichTextViewModel(
            value: token + " today",
            defaultStyle: nil,
            openLinks: nil,
            layoutState: state,
            eventService: nil,
            textBudget: BNFPlacementTextBudget(limit: 0)
        )

        model.updateDataBinding(dataBinding: .value(token + " today"))

        XCTAssertTrue(model.boundValue.isEmpty)
        XCTAssertTrue(model.stateReplacedText.isEmpty)
    }

    @MainActor
    func test_component_hides_an_unavailable_plain_fallback() {
        let model = RichTextViewModel(
            value: "",
            defaultStyle: nil,
            openLinks: nil,
            layoutState: nil,
            eventService: nil,
            textBudget: BNFPlacementTextBudget(limit: 0)
        )
        let component = RichTextComponent(
            config: ComponentConfig(parent: .root, position: 0),
            model: model,
            parentWidth: .constant(nil),
            parentHeight: .constant(nil),
            parentOverride: nil,
            borderStyle: nil
        )

        model.updateDataBinding(dataBinding: .value("Delivery"))

        XCTAssertTrue(model.hasDisplayText)
        XCTAssertNil(component.textView)
    }

    @available(iOS 16.0, *)
    @MainActor
    func test_empty_rich_text_does_not_add_stack_spacing() {
        let model = RichTextViewModel(value: "", defaultStyle: nil, openLinks: nil, layoutState: nil, eventService: nil)
        let component = RichTextComponent(config: ComponentConfig(parent: .column, position: 0),
                                          model: model, parentWidth: .constant(nil), parentHeight: .constant(nil),
                                          parentOverride: nil, borderStyle: nil)
        let screen = GlobalScreenSize()
        screen.width = 200

        func height<Content: View>(@ViewBuilder content: () -> Content) -> CGFloat {
            let view = VStack(spacing: 8) {
                Color.clear.frame(width: 10, height: 10)
                content()
                Color.clear.frame(width: 10, height: 10)
            }
            .fixedSize()
            .environmentObject(screen)
            let host = UIHostingController(rootView: view)
            return host.sizeThatFits(in: CGSize(width: 200, height: 300)).height
        }

        XCTAssertEqual(height { component }, height { EmptyView() }, accuracy: 0.5)
    }

    @MainActor
    func test_hidden_text_observes_the_breakpoint_before_reappearing() {
        let state = LayoutState()
        state.items[LayoutState.breakPointsSharedKey] = ["wide": Float(400)]
        let model = RichTextViewModel(
            value: nil,
            defaultStyle: [richTextStyle(lineHeight: 20), richTextStyle(lineHeight: 20, textTransform: .uppercase)],
            openLinks: nil,
            layoutState: state,
            eventService: nil
        )
        let component = RichTextComponent(
            config: ComponentConfig(parent: .root, position: 0),
            model: model,
            parentWidth: .constant(nil),
            parentHeight: .constant(nil),
            parentOverride: nil,
            borderStyle: nil
        )
        XCTAssertNil(component.textView)
        let screen = GlobalScreenSize()
        screen.width = 320
        ViewHosting.host(view: component.environmentObject(screen))
        defer { ViewHosting.expel() }

        screen.width = 500
        let wide = expectation(for: NSPredicate { _, _ in model.breakpointIndex == 1 }, evaluatedWith: nil)
        wait(for: [wide], timeout: 2)

        model.updateDataBinding(dataBinding: .value("Delivery"))
        waitForAttributedStringConversion(on: model, equals: "DELIVERY")
    }

    func test_display_growth_can_move_from_plain_to_attributed_text_and_back_to_the_placement() {
        let budget = BNFPlacementTextBudget(limit: 1)
        let styles = [richTextStyle(lineHeight: 20, textTransform: .uppercase), richTextStyle(lineHeight: 20)]
        func makeModel() -> RichTextViewModel {
            RichTextViewModel(
                value: "ß",
                defaultStyle: styles,
                openLinks: nil,
                layoutState: nil,
                eventService: nil,
                textBudget: budget
            )
        }
        let first = makeModel()
        let second = makeModel()

        XCTAssertTrue(second.hasDisplayText)
        XCTAssertEqual(first.stateReplacedText, "SS")
        XCTAssertEqual(second.stateReplacedText, "ß")

        first.transformValueToAttributedString(.light)
        waitForAttributedStringConversion(on: first, equals: "SS")
        XCTAssertEqual(second.stateReplacedText, "ß")

        first.breakpointIndex = 1
        first.transformValueToAttributedString(.light)
        waitForAttributedStringConversion(on: first, equals: "ß")
        let deadline = Date().addingTimeInterval(2.0)
        while second.stateReplacedText != "SS" && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertEqual(second.stateReplacedText, "SS")
    }

    func test_state_replaced_text_is_cached_and_refreshes_on_breakpoint_and_page_change() {
        let state = LayoutState()
        state.items[LayoutState.totalItemsKey] = 3
        state.items[LayoutState.viewableItemsKey] = Binding.constant(1)
        state.items[LayoutState.currentProgressKey] = Binding.constant(0)
        let budget = BNFPlacementTextBudget(limit: 1)
        let styles = [richTextStyle(lineHeight: 20, textTransform: .uppercase), richTextStyle(lineHeight: 20)]
        let model = RichTextViewModel(
            value: "ß %^STATE.IndicatorPosition^%/%^STATE.TotalOffers^%",
            defaultStyle: styles,
            openLinks: nil,
            layoutState: state,
            eventService: nil,
            textBudget: budget
        )

        XCTAssertEqual(model.stateReplacedText, "SS 1/3")
        // Reading stateReplacedText must not re-acquire or refund the reservation.
        XCTAssertEqual(model.stateReplacedText, "SS 1/3")

        model.breakpointIndex = 1
        XCTAssertEqual(model.stateReplacedText, "ß 1/3")

        model.refreshPlainTextIfNeeded(currentIndex: 2)
        XCTAssertEqual(model.stateReplacedText, "ß 3/3")
    }

    @MainActor
    func test_unchanged_rich_text_retries_when_display_space_returns() {
        let state = LayoutState()
        let budget = BNFPlacementTextBudget(limit: 1)
        let otherDisplay = BNFPlacementTextBudget.Reservation(budget)
        XCTAssertTrue(otherDisplay.retainDisplay(length: 1, baseLength: 0))
        let model = RichTextViewModel(
            value: "ß",
            defaultStyle: [richTextStyle(lineHeight: 20, textTransform: .uppercase)],
            openLinks: nil,
            layoutState: state,
            eventService: nil,
            textBudget: budget
        )
        model.updateDataBinding(dataBinding: .value("ß"))
        model.transformValueToAttributedString(.light)
        waitForAttributedStringConversion(on: model, equals: "ß")

        XCTAssertTrue(otherDisplay.retainDisplay(length: 0, baseLength: 0))
        waitForAttributedStringConversion(on: model, equals: "SS")
    }

    @MainActor
    func test_clipped_runtime_rich_text_recovers_without_a_layout_state_change() {
        let state = LayoutState()
        let template = "%^DATA.catalogRuntime.title^%"
        let display = "Standard tracked delivery"
        let markup = "<b>\(display)</b>"
        let growth = markup.utf16.count - template.utf16.count
        let budget = BNFPlacementTextBudget(limit: growth)
        let sibling = BNFPlacementTextBudget.Reservation(budget)
        XCTAssertTrue(sibling.retainDisplay(length: growth, baseLength: 0))
        state.items[LayoutState.catalogRuntimeDataKey] = ["title": markup]
        let model = RichTextViewModel(
            value: template,
            defaultStyle: nil,
            openLinks: nil,
            layoutState: state,
            eventService: nil,
            textBudget: budget
        )
        model.updateDataBinding(dataBinding: .value(template))
        model.updateAttributedString(.light)
        let drained = expectation(description: "Initial render completed")
        DispatchQueue.main.async { drained.fulfill() }
        wait(for: [drained], timeout: 2)
        XCTAssertTrue(model.boundValue.isEmpty)
        XCTAssertTrue(model.attributedString.string.isEmpty)

        XCTAssertTrue(sibling.retainDisplay(length: 0, baseLength: 0))
        waitForAttributedStringConversion(on: model, equals: display)
        XCTAssertEqual(model.boundValue, markup)
    }

    @MainActor
    func test_authored_rich_text_retries_when_a_sibling_display_is_released() {
        let budget = BNFPlacementTextBudget(limit: 1)
        var otherDisplay: BNFPlacementTextBudget.Reservation? = .init(budget)
        XCTAssertEqual(otherDisplay?.retainDisplay(length: 1, baseLength: 0), true)
        let model = RichTextViewModel(
            value: "ß",
            defaultStyle: [richTextStyle(lineHeight: 20, textTransform: .uppercase)],
            openLinks: nil,
            layoutState: nil,
            eventService: nil,
            textBudget: budget
        )
        model.transformValueToAttributedString(.light)
        waitForAttributedStringConversion(on: model, equals: "ß")

        otherDisplay = nil
        waitForAttributedStringConversion(on: model, equals: "SS")
    }

    @MainActor
    func test_state_binding_returns_the_old_value_binding_allowance() {
        let budget = BNFPlacementTextBudget(limit: 1)
        let model = RichTextViewModel(
            value: "Copy",
            defaultStyle: nil,
            openLinks: nil,
            layoutState: nil,
            eventService: nil,
            textBudget: budget
        )
        let mapped = model.expandMappedText { _ in .init(text: "Copy.", truncation: nil) }
        model.updateDataBinding(dataBinding: .value(mapped.text))
        let otherDisplay = BNFPlacementTextBudget.Reservation(budget)
        XCTAssertFalse(otherDisplay.retainDisplay(length: 1, baseLength: 0))

        model.updateDataBinding(dataBinding: .state("IndicatorPosition"))
        XCTAssertTrue(otherDisplay.retainDisplay(length: 1, baseLength: 0))
    }

    func test_queued_rich_text_render_uses_the_current_binding() {
        let model = RichTextViewModel(
            value: "ß",
            defaultStyle: [richTextStyle(lineHeight: 20, textTransform: .uppercase)],
            openLinks: nil,
            layoutState: nil,
            eventService: nil,
            textBudget: BNFPlacementTextBudget(limit: 1)
        )

        model.transformValueToAttributedString(.light)
        model.updateDataBinding(dataBinding: .value("e"))

        waitForAttributedStringConversion(on: model, equals: "E")
    }

    @MainActor
    func test_pending_rich_text_requests_render_the_latest_binding_and_appearance_once() throws {
        let style = richTextStyle(lineHeight: 20, textColor: ThemeColor(light: "#102030", dark: "#DDEEFF"))
        let model = RichTextViewModel(
            value: "Original",
            defaultStyle: [style],
            openLinks: nil,
            layoutState: nil,
            eventService: nil
        )
        var renderedValues: [NSAttributedString] = []
        let subscription = model.$attributedString.dropFirst().sink { renderedValues.append($0) }
        defer { subscription.cancel() }

        model.updateAttributedString(.light)
        model.updateDataBinding(dataBinding: .value("<b>Updated</b>"))
        model.updateAttributedString(.dark)
        model.refreshAttributedString()

        let drained = expectation(description: "Pending renders completed")
        DispatchQueue.main.async { drained.fulfill() }
        wait(for: [drained], timeout: 2)
        XCTAssertEqual(renderedValues.map(\.string), ["Updated"])
        let rendered = try XCTUnwrap(renderedValues.first)
        guard rendered.length > 0 else {
            XCTFail("Expected styled text")
            return
        }
        let foreground = try XCTUnwrap(rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor)
        XCTAssertTrue(foreground.isEqualIgnoringSpaceContext(UIColor(hexString: "#DDEEFF")))
    }

    func test_runtime_rich_text_distinguishes_canonically_equivalent_sources() {
        let state = LayoutState()
        let template = "%^DATA.catalogRuntime.title^%"
        let composed = "caf\u{00E9}"
        let decomposed = "cafe\u{0301}"
        state.items[LayoutState.catalogRuntimeDataKey] = ["title": composed]
        let model = RichTextViewModel(
            value: template,
            defaultStyle: nil,
            openLinks: nil,
            layoutState: state,
            eventService: nil
        )
        model.updateDataBinding(dataBinding: .value(template))
        XCTAssertEqual(Array(model.boundValue.utf8), Array(composed.utf8))

        state.items[LayoutState.catalogRuntimeDataKey] = ["title": decomposed]

        XCTAssertEqual(Array(model.boundValue.utf8), Array(decomposed.utf8))
    }

    @MainActor
    func test_catalog_copy_can_reuse_the_retired_display_allowance() {
        let state = LayoutState()
        let template = "%^DATA.catalogRuntime.title^%"
        let initial = "ß" + String(repeating: "a", count: template.utf16.count - 1)
        let replacement = initial + "."
        state.items[LayoutState.catalogRuntimeDataKey] = ["title": initial]
        let budget = BNFPlacementTextBudget(limit: 1)
        let model = RichTextViewModel(
            value: template,
            defaultStyle: [richTextStyle(lineHeight: 20, textTransform: .uppercase)],
            openLinks: nil,
            layoutState: state,
            eventService: nil,
            textBudget: budget
        )
        model.updateDataBinding(dataBinding: .value(template))
        model.transformValueToAttributedString(.light)
        waitForAttributedStringConversion(on: model, equals: initial.uppercased())
        let otherDisplay = BNFPlacementTextBudget.Reservation(budget)
        XCTAssertFalse(otherDisplay.retainDisplay(length: 1, baseLength: 0))

        state.items[LayoutState.catalogRuntimeDataKey] = ["title": replacement]

        XCTAssertEqual(model.boundValue, replacement)
        waitForAttributedStringConversion(on: model, equals: replacement)
        XCTAssertFalse(otherDisplay.retainDisplay(length: 1, baseLength: 0))
    }

    func test_rendered_rich_text_follows_runtime_copy() {
        let state = LayoutState()
        let template = "%^DATA.catalogRuntime.title | ^%"
        state.items[LayoutState.catalogRuntimeDataKey] = ["title": "<b>Standard delivery</b>"]
        let model = RichTextViewModel(
            value: template,
            defaultStyle: nil,
            openLinks: nil,
            layoutState: state,
            eventService: nil,
            textBudget: BNFPlacementTextBudget()
        )
        model.updateDataBinding(dataBinding: .value(template))
        model.transformValueToAttributedString(.light)
        waitForAttributedStringConversion(on: model, equals: "Standard delivery")

        state.items[LayoutState.catalogRuntimeDataKey] = ["title": "<b>Express delivery</b>"]
        waitForAttributedStringConversion(on: model, equals: "Express delivery")

        state.items[LayoutState.catalogRuntimeDataKey] = [String: String]()
        waitForAttributedStringConversion(on: model, equals: "")
        XCTAssertFalse(model.hasDisplayText)
    }

    func test_attributed_string_transformer_converts_rich_text_in_static_link_and_close_button() {
        let linkRichText = RichTextViewModel(
            value: "<u>Terms</u>",
            defaultStyle: nil,
            openLinks: nil,
            layoutState: nil,
            eventService: nil
        )
        let closeRichText = RichTextViewModel(
            value: "<b>Dismiss</b>",
            defaultStyle: nil,
            openLinks: nil,
            layoutState: nil,
            eventService: nil
        )
        let staticLink = StaticLinkViewModel(
            children: [.richText(linkRichText)],
            src: "https://example.com/terms",
            open: .externally,
            defaultStyle: nil,
            pressedStyle: nil,
            hoveredStyle: nil,
            disabledStyle: nil,
            layoutState: nil,
            eventService: nil
        )
        let closeButton = CloseButtonViewModel(
            children: [.richText(closeRichText)],
            defaultStyle: nil,
            pressedStyle: nil,
            hoveredStyle: nil,
            disabledStyle: nil,
            dismissalMethod: nil,
            layoutState: nil,
            eventService: nil
        )
        let config = RoktUXConfig.Builder().colorMode(.light).build()

        AttributedStringTransformer.convertRichTextHTMLIfExists(uiModel: .staticLink(staticLink), config: config)
        AttributedStringTransformer.convertRichTextHTMLIfExists(uiModel: .closeButton(closeButton), config: config)

        waitForAttributedStringConversion(on: linkRichText, equals: "Terms")
        waitForAttributedStringConversion(on: closeRichText, equals: "Dismiss")
    }

    func test_rich_text_renders_markup_without_prior_color_scheme_call() throws {
        let style = richTextStyle(lineHeight: 20, textColor: ThemeColor(light: "#102030", dark: "#DDEEFF"))
        let state = LayoutState(config: RoktUXConfig.Builder().colorMode(.dark).build())
        let model = RichTextViewModel(
            value: "<u>Terms</u>",
            defaultStyle: [style],
            openLinks: nil,
            layoutState: state,
            eventService: nil
        )

        model.updateDataBinding(dataBinding: .value("<u>Terms</u>"))

        waitForAttributedStringConversion(on: model, equals: "Terms")
        let foreground = try XCTUnwrap(
            model.attributedString.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor
        )
        XCTAssertTrue(foreground.isEqualIgnoringSpaceContext(UIColor(hexString: "#DDEEFF")))
    }

    @MainActor
    func test_runtime_rich_text_keeps_previous_display_until_replacement_renders() {
        let state = LayoutState()
        let template = "%^DATA.catalogRuntime.title^%"
        state.items[LayoutState.catalogRuntimeDataKey] = ["title": "<b>Standard delivery</b>"]
        let model = RichTextViewModel(
            value: template,
            defaultStyle: nil,
            openLinks: nil,
            layoutState: state,
            eventService: nil,
            textBudget: BNFPlacementTextBudget()
        )
        model.updateDataBinding(dataBinding: .value(template))
        model.transformValueToAttributedString(.light)
        waitForAttributedStringConversion(on: model, equals: "Standard delivery")

        state.items[LayoutState.catalogRuntimeDataKey] = ["title": "<b>Express delivery</b>"]

        XCTAssertEqual(model.attributedString.string, "Standard delivery")
        waitForAttributedStringConversion(on: model, equals: "Express delivery")
    }

    @MainActor
    func test_mapped_link_reconstructs_when_sibling_reservation_releases_space() {
        let budget = BNFPlacementTextBudget(limit: 80)
        var sibling: BNFPlacementTextBudget.Reservation? = .init(budget)
        XCTAssertEqual(sibling?.retainDisplay(length: 80, baseLength: 0), true)

        let template = "<a href=\"%^DATA.creative.links.terms.url^%\">Terms</a>"
        let resolved = "<a href=\"https://example.com/terms-and-conditions-long-path\">Terms</a>"
        let model = RichTextViewModel(
            value: template,
            defaultStyle: nil,
            openLinks: nil,
            layoutState: nil,
            eventService: nil,
            textBudget: budget
        )
        model.applyMappedText { _, limit in
            if resolved.utf16.count <= limit {
                return BNFExpander.Result(text: resolved, truncation: nil)
            }
            return BNFExpander.Result(text: String(resolved.prefix(limit)), truncation: .expandedLength)
        }
        model.finalizePlaceholders()
        XCTAssertEqual(model.boundValue, "")

        sibling = nil
        let deadline = Date().addingTimeInterval(2.0)
        while model.boundValue != resolved && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertEqual(model.boundValue, resolved)
        waitForAttributedStringConversion(on: model, equals: "Terms")
    }

    func test_capped_rich_text_retains_literal_comparison_without_html_markup() {
        let budget = BNFPlacementTextBudget(limit: 10)
        let template = "Save < (%^DATA.creative.copy.amount^%)"
        let model = RichTextViewModel(
            value: template,
            defaultStyle: nil,
            openLinks: nil,
            layoutState: nil,
            eventService: nil,
            textBudget: budget
        )
        let expansion = model.expandMappedText { limit in
            BNFExpander.Result(text: "Save < (1234567890)", truncation: .expandedLength, clippedUTF16Ends: [limit])
        }
        XCTAssertEqual(expansion.text, "Save < (1234567890)")
        XCTAssertEqual(expansion.truncation, .expandedLength)
    }

    func get_model() throws -> RichTextViewModel {
        let transformer = LayoutTransformer(layoutPlugin: get_mock_layout_plugin())
        let richText = try transformer.getRichText(ModelTestData.TextData.richTextHTML(), context: .outer([]))
        richText.transformValueToAttributedString(.light)
        waitForAttributedStringConversion(on: richText, timeout: 2.0)
        return richText
    }

    func get_state_model() throws -> RichTextViewModel {
        let transformer = LayoutTransformer(layoutPlugin: get_mock_layout_plugin())
        let richText = try transformer.getRichText(ModelTestData.TextData.richTextState(), context: .outer([]))
        richText.transformValueToAttributedString(.light)
        waitForAttributedStringConversion(on: richText, timeout: 2.0)
        return richText
    }

    private func waitForAttributedStringConversion(on model: RichTextViewModel, timeout: TimeInterval) {
        let deadline = Date().addingTimeInterval(timeout)
        while model.attributedString.string.isEmpty && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
    }

    private func waitForAttributedStringConversion(
        on model: RichTextViewModel,
        equals expected: String,
        timeout: TimeInterval = 2.0
    ) {
        let deadline = Date().addingTimeInterval(timeout)
        while model.attributedString.string != expected && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertEqual(model.attributedString.string, expected)
    }

    func get_dark_config_model() throws -> LayoutSchemaViewModel? {
        let transformer = LayoutTransformer(
            layoutPlugin: get_mock_layout_plugin(),
            layoutState: .init(
                config: RoktUXConfig.Builder().colorMode(.dark).build()
            )
        )
        return try transformer.transform()
    }
}

extension UIColor {
    func isEqualIgnoringSpaceContext(_ otherColor: UIColor) -> Bool {
        guard let selfAsCGColor = self.cgColor.converted(to: CGColorSpaceCreateDeviceRGB(), intent: .defaultIntent, options: nil)
            else {
            XCTFail("Could not convert to cgColor \(self)")
            return false
        }

        guard let otherAsCGColor = otherColor.cgColor.converted(
            to: CGColorSpaceCreateDeviceRGB(),
            intent: .defaultIntent,
            options: nil
        ) else {
            XCTFail("Could not convert to cgColor \(otherColor)")
            return false
        }

        return selfAsCGColor == otherAsCGColor
    }
}
