import XCTest
import SwiftUI
@testable import RoktUXHelper
import DcuiSchema
import SnapshotTesting

@available(iOS 15, *)
final class TestPercentageDimension: XCTestCase {

    /// Twice the longest side of the largest iPad, in points.
    private let maximumLength: CGFloat = 2752

    // MARK: - Height

    func test_percentageHeight_withinParent_isAShareOfTheParent() {
        XCTAssertEqual(heightModifier(parent: 300, percentage: 50).frameHeight, 150)
    }

    /// A parent that wraps its content measures the child too, so a share above 100% would
    /// grow on every layout pass. It fills the parent instead, as it does on Android.
    func test_percentageHeight_aboveParent_fillsTheParent() {
        XCTAssertEqual(heightModifier(parent: 300, percentage: 200).frameHeight, 300)
    }

    func test_percentageHeight_nonFiniteParent_staysFinite() {
        XCTAssertEqual(heightModifier(parent: .infinity, percentage: 100).frameHeight, maximumLength)
        XCTAssertEqual(heightModifier(parent: .infinity, percentage: 0).frameHeight, 0)
        XCTAssertEqual(heightModifier(parent: .nan, percentage: 50).frameHeight, 0)
    }

    func test_percentageHeight_marginLargerThanShare_isZero() {
        let margin = FrameAlignmentProperty(top: 20, right: 0, bottom: 20, left: 0)
        XCTAssertEqual(heightModifier(parent: 100, percentage: 10, margin: margin).frameHeight, 0)
    }

    // MARK: - Width

    func test_percentageWidth_withinParent_isAShareOfTheParent() {
        XCTAssertEqual(widthModifier(parent: 300, percentage: 50).frameWidth, 150)
    }

    func test_percentageWidth_aboveParent_fillsTheParent() {
        XCTAssertEqual(widthModifier(parent: 300, percentage: 200).frameWidth, 300)
    }

    func test_percentageWidth_nonFiniteParent_staysFinite() {
        XCTAssertEqual(widthModifier(parent: .infinity, percentage: 100).frameWidth, maximumLength)
        XCTAssertEqual(widthModifier(parent: .infinity, percentage: 0).frameWidth, 0)
        XCTAssertEqual(widthModifier(parent: .nan, percentage: 50).frameWidth, 0)
    }

    func test_percentageWidth_marginLargerThanShare_isZero() {
        let margin = FrameAlignmentProperty(top: 0, right: 20, bottom: 0, left: 20)
        XCTAssertEqual(widthModifier(parent: 100, percentage: 10, margin: margin).frameWidth, 0)
    }

    // MARK: - Embedded layout

    func test_embedded_percentageHeightAboveParent_settlesAtAFiniteHeight() throws {
        let column = try transformedColumn(ModelTestData.ColumnData.columnWithPercentageHeightAboveParent())
        try assertEmbeddedHeightSettles(column, in: 20...100)
    }

    /// Percentage children in a wrapping column must keep their content height.
    func test_embedded_percentageSiblingsAboveParent_settleNearContentHeight() throws {
        let column = try transformedColumn(ModelTestData.ColumnData.columnWithPercentageSiblingsAboveParent())
        try assertEmbeddedHeightSettles(column, in: 40...100)
    }

    func test_embedded_paddedPercentageParent_settlesNearContentHeight() throws {
        let child = try transformedColumn(ModelTestData.ColumnData.columnWithPercentageHeightAboveParent())
        let style = try JSONDecoder().decode(ColumnStyle.self, from: Data(#"{"spacing":{"padding":"10"}}"#.utf8))
        let column = ColumnViewModel(children: child.children,
                                     defaultStyle: [style],
                                     pressedStyle: nil,
                                     hoveredStyle: nil,
                                     disabledStyle: nil,
                                     accessibilityGrouped: false,
                                     layoutState: LayoutState())
        try assertEmbeddedHeightSettles(column, in: 40...100)
    }

    func test_embedded_nestedPercentageSiblings_settleNearContentHeight() throws {
        let child = try transformedColumn(ModelTestData.ColumnData.columnWithPercentageSiblingsAboveParent())
        let column = ColumnViewModel(children: [.column(child)],
                                     defaultStyle: nil,
                                     pressedStyle: nil,
                                     hoveredStyle: nil,
                                     disabledStyle: nil,
                                     accessibilityGrouped: false,
                                     layoutState: LayoutState())
        try assertEmbeddedHeightSettles(column, in: 40...100)
    }

    func test_wrappingRow_preservesPercentageHeightsBesideTallerContent() throws {
        for (percentage, expectedHeight) in [(100, CGFloat(120)), (50, CGFloat(60))] {
            let child = try percentageColumn(percentage)
            let sibling = try styledColumn(#"{"dimension":{"height":{"type":"fixed","value":120}}}"#)
            let transformer = LayoutTransformer(layoutPlugin: get_mock_layout_plugin())
            let row = try transformer.getRow(nil, children: [.column(child), .column(sibling)])
            XCTAssertEqual(try renderedRedHeight(.row(row)), expectedHeight, accuracy: 1)
        }
    }

    func test_wrappingZStack_preservesPercentageHeightOfTallerContent() throws {
        let child = try percentageColumn(100)
        let sibling = try styledColumn(#"{"dimension":{"height":{"type":"fixed","value":120}}}"#)
        let transformer = LayoutTransformer(layoutPlugin: get_mock_layout_plugin())
        let stack = try transformer.getZStack(nil, children: [.column(sibling), .column(child)])
        XCTAssertEqual(try renderedRedHeight(.zStack(stack)), 120, accuracy: 1)
    }

    /// A wrapping row is as wide as its children together. A share of its measured width could feed
    /// back into that width, a possible sizing feedback loop. To prevent it, its percentage-width
    /// children keep their content width. The rule does not inspect the fraction or the siblings,
    /// so it intentionally changes rendering even for percentage layouts not shown to diverge.
    func test_wrappingRow_keepsPercentageWidthsAtContentWidth() throws {
        let content =
            try styledColumn(#"{"dimension":{"width":{"type":"fixed","value":30},"height":{"type":"fixed","value":20}}}"#)
        let child = try styledColumn("""
        {"dimension":{"width":{"type":"percentage","value":100}},
         "background":{"backgroundColor":{"light":"#D92D20"}}}
        """, children: [.column(content)])
        let sibling =
            try styledColumn(#"{"dimension":{"width":{"type":"fixed","value":1},"height":{"type":"fixed","value":20}}}"#)
        let row = try styledRow(#"{"dimension":{"width":{"type":"fit","value":"wrap-content"}}}"#,
                                children: [.column(child), .column(sibling)])
        XCTAssertEqual(try renderedRedSize(.row(row)).width, 30, accuracy: 1)
    }

    func test_fixedWidthRow_preservesPercentageWidths() throws {
        let child = try styledColumn("""
        {"dimension":{"width":{"type":"percentage","value":50},"height":{"type":"fixed","value":20}},
         "background":{"backgroundColor":{"light":"#D92D20"}}}
        """)
        let row = try styledRow(#"{"dimension":{"width":{"type":"fixed","value":200}}}"#, children: [.column(child)])
        XCTAssertEqual(try renderedRedSize(.row(row)).width, 100, accuracy: 1)
    }

    /// A wrapping row stretched across a fixed column is as wide as the column, not its content,
    /// so a 50% child takes half the column rather than its 30-point content.
    func test_stretchedWrappingRow_inFixedColumn_preservesPercentageWidths() throws {
        let stretches = [
            ("align-self", #"{"dimension":{"width":{"type":"fit","value":"wrap-content"}},"flexChild":{"alignSelf":"stretch"}}"#,
             #"{"dimension":{"width":{"type":"fixed","value":200}}}"#),
            ("align-items", #"{"dimension":{"width":{"type":"fit","value":"wrap-content"}}}"#,
             #"{"dimension":{"width":{"type":"fixed","value":200}},"container":{"alignItems":"stretch"}}"#)
        ]
        for (name, rowStyle, columnStyle) in stretches {
            let row = try styledRow(rowStyle, children: [.column(percentageWidthColumn(50))])
            let column = try styledColumn(columnStyle, children: [.row(row)])
            XCTAssertEqual(try renderedRedSize(.column(column)).width, 100, accuracy: 1, name)
        }
    }

    func test_weightedWrappingRow_inFixedRow_preservesPercentageWidths() throws {
        let row = try styledRow(#"{"dimension":{"width":{"type":"fit","value":"wrap-content"}},"flexChild":{"weight":1}}"#,
                                children: [.column(percentageWidthColumn(50))])
        let parent = try styledRow(#"{"dimension":{"width":{"type":"fixed","value":200}}}"#, children: [.row(row)])
        XCTAssertEqual(try renderedRedSize(.row(parent)).width, 100, accuracy: 1)
    }

    func test_fillingWrappingRows_withOverflowingPercentageChildren_doNotRegrow() throws {
        let stretched = try styledRow(
            #"{"dimension":{"width":{"type":"fit","value":"wrap-content"}},"flexChild":{"alignSelf":"stretch"}}"#,
            children: [.column(percentageWidthColumn(100)), .column(onePointSibling())]
        )
        let fixedColumn = try styledColumn(#"{"dimension":{"width":{"type":"fixed","value":200}}}"#, children: [.row(stretched)])
        XCTAssertEqual(try renderedRedSize(.column(fixedColumn)).width, 200, accuracy: 1, "stretched")

        let weighted = try styledRow(#"{"dimension":{"width":{"type":"fit","value":"wrap-content"}},"flexChild":{"weight":1}}"#,
                                     children: [.column(percentageWidthColumn(100)), .column(onePointSibling())])
        let fixedRow = try styledRow(#"{"dimension":{"width":{"type":"fixed","value":200}}}"#, children: [.row(weighted)])
        XCTAssertEqual(try renderedRedSize(.row(fixedRow)).width, 200, accuracy: 1, "weighted")

        let fits = #"{"dimension":{"width":{"type":"fit","value":"fit-width"}}}"#
        for (name, wrapper) in try forwardingLayouts(.column(percentageWidthColumn(100)), state: LayoutState(), style: fits) {
            let row = try styledRow(#"{"dimension":{"width":{"type":"fit","value":"wrap-content"}}}"#,
                                    children: [wrapper, .column(onePointSibling())])
            let column = try styledColumn(#"{"dimension":{"width":{"type":"fixed","value":200}}}"#, children: [.row(row)])
            XCTAssertEqual(try renderedRedSize(.column(column)).width, 200, accuracy: 1, "fit-width: \(name)")
        }
    }

    /// Filling frames without percentage children keep base sizing: a weighted frame widens to fit
    /// inflexible content, while fit-width and column-stretched frames stay at the offered width.
    func test_fillingFrames_withoutPercentageChildren_keepBaseWidths() throws {
        let wideContent =
            try styledColumn(#"{"dimension":{"width":{"type":"fixed","value":150},"height":{"type":"fixed","value":20}}}"#)

        let weighted = try styledColumn("""
        {"flexChild":{"weight":1},"background":{"backgroundColor":{"light":"#D92D20"}}}
        """, children: [.column(wideContent)])
        let sibling =
            try styledColumn(#"{"dimension":{"width":{"type":"fixed","value":100},"height":{"type":"fixed","value":20}}}"#)
        let weightedRow = try styledRow(#"{"dimension":{"width":{"type":"fixed","value":200}}}"#,
                                        children: [.column(weighted), .column(sibling)])
        XCTAssertEqual(try renderedRedSize(.row(weightedRow)).width, 150, accuracy: 1, "weighted")

        let fitWidth = try styledColumn("""
        {"dimension":{"width":{"type":"fit","value":"fit-width"}},"background":{"backgroundColor":{"light":"#D92D20"}}}
        """, children: [.column(wideContent)])
        let fitWidthColumn = try styledColumn(#"{"dimension":{"width":{"type":"fixed","value":100}}}"#,
                                              children: [.column(fitWidth)])
        XCTAssertEqual(try renderedRedSize(.column(fitWidthColumn)).width, 100, accuracy: 1, "fit-width")

        let stretched = try styledColumn("""
        {"flexChild":{"alignSelf":"stretch"},"background":{"backgroundColor":{"light":"#D92D20"}}}
        """, children: [.column(wideContent)])
        let stretchedColumn = try styledColumn(#"{"dimension":{"width":{"type":"fixed","value":100}}}"#,
                                               children: [.column(stretched)])
        XCTAssertEqual(try renderedRedSize(.column(stretchedColumn)).width, 100, accuracy: 1, "stretched")
    }

    /// A percentage-width row inside a wrap-content row falls back to content width, so its own
    /// percentage children must also keep their content width instead of regrowing it.
    func test_nestedPercentageRow_inWrappingRow_keepsPercentageWidthsAtContentWidth() throws {
        let nestedRow = try styledRow(#"{"dimension":{"width":{"type":"percentage","value":50}}}"#,
                                      children: [.column(percentageWidthColumn(100)), .column(onePointSibling())])
        let outerRow = try styledRow(#"{"dimension":{"width":{"type":"fit","value":"wrap-content"}}}"#,
                                     children: [.row(nestedRow)])
        XCTAssertEqual(try renderedRedSize(.row(outerRow)).width, 30, accuracy: 1)
    }

    /// A percentage-width row inside a bounded row has a resolved width, so its percentage children
    /// retain their percentage widths.
    func test_nestedPercentageRow_inBoundedRow_retainsPercentageWidths() throws {
        let nestedRow = try styledRow(#"{"dimension":{"width":{"type":"percentage","value":50}}}"#,
                                      children: [.column(percentageWidthColumn(50))])
        let outerRow = try styledRow(#"{"dimension":{"width":{"type":"fixed","value":200}}}"#,
                                     children: [.row(nestedRow)])
        XCTAssertEqual(try renderedRedSize(.row(outerRow)).width, 50, accuracy: 1)
    }

    /// A stretch in a row and a weight in a column size the height, so the row still wraps its content.
    func test_wrappingRow_fillingTheOtherAxis_keepsPercentageWidthsAtContentWidth() throws {
        let fills = [
            (
                "stretch in a row",
                #"{"flexChild":{"alignSelf":"stretch"},"dimension":{"width":{"type":"fit","value":"wrap-content"}}}"#
            ),
            ("weight in a column", #"{"flexChild":{"weight":1},"dimension":{"width":{"type":"fit","value":"wrap-content"}}}"#)
        ]
        for (name, rowStyle) in fills {
            let row = try styledRow(rowStyle, children: [.column(percentageWidthColumn(100)), .column(onePointSibling())])
            let fixed = #"{"dimension":{"width":{"type":"fixed","value":200}}}"#
            let parent: LayoutSchemaViewModel
            if name == "stretch in a row" {
                parent = .row(try styledRow(fixed, children: [.row(row)]))
            } else {
                parent = .column(try styledColumn(fixed, children: [.row(row)]))
            }
            XCTAssertEqual(try renderedRedSize(parent).width, 30, accuracy: 1, name)
        }
    }

    /// A scroll view and a stretching column offer no width of their own, so a filling wrapping row
    /// inside them is as wide as its content and keeps its percentage children at content width.
    func test_fillingWrappingRow_withNoOutsideWidth_keepsPercentageWidthsAtContentWidth() throws {
        let weighted = try styledRow(#"{"dimension":{"width":{"type":"fit","value":"wrap-content"}},"flexChild":{"weight":1}}"#,
                                     children: [.column(percentageWidthColumn(100)), .column(onePointSibling())])
        let scrollable = try styledRow("{}", children: [.row(weighted)])
        XCTAssertEqual(try renderedRedSize(.scrollableRow(scrollable)).width, 30, accuracy: 1, "scroll view")

        let stretched = try styledRow(#"{"dimension":{"width":{"type":"fit","value":"wrap-content"}}}"#,
                                      children: [.column(percentageWidthColumn(100)), .column(onePointSibling())])
        let column = try styledColumn(#"{"container":{"alignItems":"stretch"}}"#, children: [.row(stretched)])
        XCTAssertEqual(try renderedRedSize(.column(column)).width, 30, accuracy: 1, "stretching column")
    }

    /// A wrapper with no width of its own still follows the wrapping row's content, so the row's
    /// content-width sizing passes through it to the percentage child.
    func test_forwardingContainers_keepWrappingRowPercentageWidthsAtContentWidth() throws {
        for (name, wrapper) in try forwardingLayouts(.column(percentageWidthColumn(100)), state: LayoutState()) {
            let row = try styledRow(#"{"dimension":{"width":{"type":"fit","value":"wrap-content"}}}"#,
                                    children: [wrapper, .column(onePointSibling())])
            XCTAssertEqual(try renderedRedSize(.row(row)).width, 30, accuracy: 1, name)
        }
    }

    /// A fixed-width wrapper does not grow with its child, so the sizing stops there and a 50% child
    /// takes half of the 200-point row the wrapper makes.
    func test_fixedWidthForwardingContainers_preservePercentageWidthsInWrappingRow() throws {
        let fixed = #"{"dimension":{"width":{"type":"fixed","value":200}}}"#
        for (name, wrapper) in try forwardingLayouts(.column(percentageWidthColumn(50)), state: LayoutState(), style: fixed) {
            let row = try styledRow(#"{"dimension":{"width":{"type":"fit","value":"wrap-content"}}}"#, children: [wrapper])
            XCTAssertEqual(try renderedRedSize(.row(row)).width, 100, accuracy: 1, name)
        }
    }

    /// An explicit fit-width wrapper fills the 200 points a fixed column offers its wrapping row, as a
    /// weight would, so the sizing stops there and a 50% child takes half of that measured width.
    func test_fitWidthForwardingContainers_preservePercentageWidthsInWrappingRow() throws {
        let fits = #"{"dimension":{"width":{"type":"fit","value":"fit-width"}}}"#
        for (name, wrapper) in try forwardingLayouts(.column(percentageWidthColumn(50)), state: LayoutState(), style: fits) {
            let row = try styledRow(#"{"dimension":{"width":{"type":"fit","value":"wrap-content"}}}"#, children: [wrapper])
            let column = try styledColumn(#"{"dimension":{"width":{"type":"fixed","value":200}}}"#, children: [.row(row)])
            XCTAssertEqual(try renderedRedSize(.column(column)).width, 100, accuracy: 1, name)
        }
    }

    /// A scroll view offers no width, so a fit-width wrapper inside it follows content and the
    /// wrapping row's content-width sizing still passes through it.
    func test_fitWidthForwardingContainers_withNoOutsideWidth_keepPercentageWidthsAtContentWidth() throws {
        let fits = #"{"dimension":{"width":{"type":"fit","value":"fit-width"}}}"#
        for (name, wrapper) in try forwardingLayouts(.column(percentageWidthColumn(100)), state: LayoutState(), style: fits) {
            let row = try styledRow(#"{"dimension":{"width":{"type":"fit","value":"wrap-content"}}}"#,
                                    children: [wrapper, .column(onePointSibling())])
            let scrollable = try styledRow("{}", children: [.row(row)])
            XCTAssertEqual(try renderedRedSize(.scrollableRow(scrollable)).width, 30, accuracy: 1, name)
        }
    }

    func test_nestedForwardingContainers_stopAtTheFirstFixedWidth() throws {
        let fixed = #"{"dimension":{"width":{"type":"fixed","value":200}}}"#
        let wraps = #"{"dimension":{"width":{"type":"fit","value":"wrap-content"}}}"#
        let cases = [
            NestedForwardingCase(name: "transparent around fixed", outerStyle: nil, innerStyle: fixed,
                                 percentage: 50, expectedWidth: 100),
            NestedForwardingCase(name: "fixed around transparent", outerStyle: fixed, innerStyle: nil,
                                 percentage: 50, expectedWidth: 100),
            NestedForwardingCase(name: "transparent around transparent", outerStyle: nil, innerStyle: nil,
                                 percentage: 100, expectedWidth: 30)
        ]
        for testCase in cases {
            for (innerName, inner) in try forwardingLayouts(.column(percentageWidthColumn(testCase.percentage)),
                                                            state: LayoutState(), style: testCase.innerStyle) {
                let outer = try forwardingLayouts(inner, state: LayoutState(), style: testCase.outerStyle)[0].1
                var children = [outer]
                if testCase.percentage == 100 {
                    // A full-width child beside a sibling would widen a row that measured it.
                    children.append(.column(try onePointSibling()))
                }
                let row = try styledRow(wraps, children: children)
                XCTAssertEqual(try renderedRedSize(.row(row)).width, testCase.expectedWidth, accuracy: 1,
                               "\(testCase.name): \(innerName)")
            }
        }
    }

    func test_forwardingContainers_preservePercentageHeightFromFixedParent() throws {
        let state = LayoutState()
        let child = try percentageColumn(100)
        for (name, wrapper) in try forwardingLayouts(.column(child), state: state) {
            let parent = try styledColumn(#"{"dimension":{"height":{"type":"fixed","value":300}}}"#,
                                          children: [wrapper])
            XCTAssertEqual(try renderedRedHeight(.column(parent)), 300, accuracy: 1, name)
        }
    }

    func test_forwardingContainers_keepWrappingColumnsAtContentHeight() throws {
        let state = LayoutState()
        let content = try styledColumn(#"{"dimension":{"height":{"type":"fixed","value":20}}}"#)
        let child = try percentageColumn(100)
        child.children = [.column(content)]
        for (_, wrapper) in try forwardingLayouts(.column(child), state: state) {
            let sibling = try styledColumn(#"{"dimension":{"height":{"type":"fixed","value":40}}}"#)
            let parent = try styledColumn("{}", children: [wrapper, .column(sibling)])
            try assertEmbeddedHeightSettles(parent, in: 59...61)
        }
    }

    /// A column stretched in a wrapping row is as tall as its content, so a 100% child beside a
    /// sibling must not grow it by the sibling's height on every layout pass.
    func test_embedded_stretchedColumnInWrappingRow_settlesNearContentHeight() throws {
        let column = try styledColumn(#"{"flexChild":{"alignSelf":"stretch"}}"#,
                                      children: try percentageChildBesideSibling())
        let transformer = LayoutTransformer(layoutPlugin: get_mock_layout_plugin())
        let row = try transformer.getRow(nil, children: [.column(column)])
        let parent = try styledColumn("{}", children: [.row(row)])
        try assertEmbeddedHeightSettles(parent, in: 29...31)
    }

    /// An authored cap does not bound a column whose container wraps its content.
    func test_embedded_cappedColumn_settlesNearContentHeight() throws {
        let transformer = LayoutTransformer(layoutPlugin: get_mock_layout_plugin())
        for inRow in [false, true] {
            let column = try styledColumn(#"{"dimension":{"maxHeight":100000}}"#,
                                          children: try percentageChildBesideSibling())
            let wrapper: LayoutSchemaViewModel
            if inRow {
                wrapper = .row(try transformer.getRow(nil, children: [.column(column)]))
            } else {
                wrapper = .column(column)
            }
            let parent = try styledColumn("{}", children: [wrapper])
            try assertEmbeddedHeightSettles(parent, in: 29...31)
        }
    }

    /// A percentage-height column pinned by equal bounds inside a wrapping parent still has a
    /// stable height, so its percentage children resolve against that height rather than content.
    func test_percentageHeightColumnWithEqualBounds_inWrappingParent_preservesPercentageChildren() throws {
        let child = try percentageHeightColumn(50, contentHeight: 10)
        let pinned = try styledColumn(
            #"{"dimension":{"height":{"type":"percentage","value":100},"minHeight":100,"maxHeight":100}}"#,
            children: [.column(child)]
        )
        let parent = try styledColumn("{}", children: [.column(pinned)])
        XCTAssertEqual(try renderedRedHeight(.column(parent)), 50, accuracy: 1)
    }

    /// A stretched column with a fixed height and matching cap stays pinned at that height inside
    /// a wrapping row, so its percentage children resolve against the fixed height.
    func test_stretchedFixedHeightColumnWithCap_inWrappingRow_preservesPercentageChildren() throws {
        let child = try percentageHeightColumn(50, contentHeight: 10)
        let stretchedFixed = try styledColumn(
            #"{"dimension":{"height":{"type":"fixed","value":100},"maxHeight":100},"flexChild":{"alignSelf":"stretch"}}"#,
            children: [.column(child)]
        )
        let row = try styledRow("{}", children: [.column(stretchedFixed)])
        let parent = try styledColumn("{}", children: [.row(row)])
        XCTAssertEqual(try renderedRedHeight(.column(parent)), 50, accuracy: 1)
    }

    /// A percentage-height row or stack pinned by equal bounds under a wrapping column bounds its
    /// own height, so a capped child column keeps sizing percentage descendants against its height.
    func test_percentageHeightContainerWithEqualBounds_inWrappingColumn_preservesCappedChildPercentages() throws {
        let pinnedStyle = #"{"dimension":{"height":{"type":"percentage","value":100},"minHeight":100,"maxHeight":100}}"#
        let containers: [(String, LayoutSchemaViewModel)] = [
            ("row", .row(try styledRow(pinnedStyle, children: [.column(try cappedColumnWithPercentageChild())]))),
            ("zStack", .zStack(try styledZStack(pinnedStyle, children: [.column(try cappedColumnWithPercentageChild())])))
        ]
        for (name, container) in containers {
            let parent = try styledColumn("{}", children: [container])
            XCTAssertEqual(try renderedRedHeight(.column(parent)), 40, accuracy: 1, name)
        }
    }

    /// A fixed-height forwarding container inside a wrapping row bounds its own height, so a capped
    /// child column inside it keeps sizing percentage descendants against its height.
    func test_fixedHeightForwardingContainers_inWrappingRow_preserveCappedChildPercentages() throws {
        let fixed = #"{"dimension":{"height":{"type":"fixed","value":100}}}"#
        for (name, wrapper) in try forwardingLayouts(.column(try cappedColumnWithPercentageChild()),
                                                     state: LayoutState(),
                                                     style: fixed) {
            let row = try styledRow("{}", children: [wrapper])
            let parent = try styledColumn("{}", children: [.row(row)])
            XCTAssertEqual(try renderedRedHeight(.column(parent)), 40, accuracy: 1, name)
        }
    }

    /// A fixed-height forwarding container directly inside a wrapping column bounds its own height,
    /// so a capped child column inside it (with or without stretch/weight) keeps sizing percentage
    /// descendants against its height.
    func test_fixedHeightForwardingContainers_inWrappingColumn_preserveCappedChildPercentages() throws {
        let fixed = #"{"dimension":{"height":{"type":"fixed","value":100}}}"#
        let cases: [(String, String?)] = [
            ("capped", nil),
            ("capped+fill", #"{"alignSelf":"stretch","weight":1}"#)
        ]
        for (caseName, flexStyle) in cases {
            let child = try cappedColumnWithPercentageChild(flexStyle: flexStyle)
            for (name, wrapper) in try forwardingLayouts(.column(child), state: LayoutState(), style: fixed) {
                let parent = try styledColumn("{}", children: [wrapper])
                XCTAssertEqual(try renderedRedHeight(.column(parent)), 40, accuracy: 1, "\(name) \(caseName)")
            }
        }
    }

    /// A fixed-height forwarding container under a wrapping column still forwards the outer
    /// column's measured height, so a direct percentage-height child keeps content height instead
    /// of resolving against the outer column's height and overflowing into a sibling.
    func test_fixedHeightForwardingContainers_inWrappingColumn_keepDirectPercentageChildAtContentHeight() throws {
        let fixed = #"{"dimension":{"height":{"type":"fixed","value":100}}}"#
        for (name, wrapper) in try forwardingLayouts(.column(try percentageHeightColumn(100, contentHeight: 20)),
                                                     state: LayoutState(),
                                                     style: fixed) {
            let sibling = try styledColumn(#"{"dimension":{"height":{"type":"fixed","value":200}}}"#)
            let parent = try styledColumn("{}", children: [wrapper, .column(sibling)])
            XCTAssertEqual(try renderedRedHeight(.column(parent)), 20, accuracy: 1, name)
        }
    }

    /// A filling column inside a fixed-height forwarding container under a wrapping column keeps
    /// percentage children at content height so its fill frame cannot overflow and feed back into
    /// its own measured height.
    func test_fixedHeightForwardingContainers_inWrappingColumn_keepFillingColumnAtContentHeight() throws {
        let fixed = #"{"dimension":{"height":{"type":"fixed","value":100}}}"#
        let filling = try styledColumn(#"{"flexChild":{"alignSelf":"stretch","weight":1}}"#,
                                       children: try percentageChildBesideSibling())
        for (name, wrapper) in try forwardingLayouts(.column(filling), state: LayoutState(), style: fixed) {
            let parent = try styledColumn("{}", children: [wrapper])
            XCTAssertEqual(try renderedRedHeight(.column(parent)), 10, accuracy: 1, name)
        }
    }

    /// A plain row or stack inside a fixed-height forwarding container under a wrapping column
    /// receives the wrapper's bounded height proposal, so an uncapped filling child resolves
    /// percentage descendants against that height (matching base and fixed-height columns), while
    /// a stretching row still keeps percentage descendants at content height.
    func test_fixedHeightForwardingContainers_inWrappingColumn_preservePlainContainerPercentages() throws {
        let fixed = #"{"dimension":{"height":{"type":"fixed","value":100}}}"#
        let halves: [LayoutSchemaViewModel] = [
            .column(try percentageHeightColumn(50, contentHeight: 10)),
            .column(try styledColumn(#"{"dimension":{"height":{"type":"percentage","value":50}}}"#))
        ]
        let stretched = try styledColumn(#"{"flexChild":{"alignSelf":"stretch"}}"#, children: halves)
        let weighted = try styledColumn(#"{"flexChild":{"weight":1}}"#, children: halves)
        let transformer = LayoutTransformer(layoutPlugin: get_mock_layout_plugin())
        let containers: [(String, LayoutSchemaViewModel)] = [
            ("row", .row(try transformer.getRow(nil, children: [.column(stretched)]))),
            ("zStack", .zStack(try transformer.getZStack(nil, children: [.column(weighted)])))
        ]
        for (containerName, container) in containers {
            for (wrapperName, wrapper) in try forwardingLayouts(container, state: LayoutState(), style: fixed) {
                let parent = try styledColumn("{}", children: [wrapper])
                XCTAssertEqual(try renderedRedHeight(.column(parent)), 50, accuracy: 1, "\(wrapperName) > \(containerName)")
            }
        }
        let stretchingRowChild = try styledColumn("{}", children: try percentageChildBesideSibling())
        let stretchingRow = try styledRow(#"{"container":{"alignItems":"stretch"}}"#, children: [.column(stretchingRowChild)])
        for (wrapperName, wrapper) in try forwardingLayouts(.row(stretchingRow), state: LayoutState(), style: fixed) {
            let parent = try styledColumn("{}", children: [wrapper])
            XCTAssertEqual(try renderedRedHeight(.column(parent)), 10, accuracy: 1, "\(wrapperName) > stretching row")
        }
    }

    /// A plain or maxHeight-capped row or stack inside a fixed-height column has no vertical
    /// fixedSize, so a filling child column inside it takes the offered or capped height and its
    /// percentage children resolve against that height rather than collapsing to content.
    func test_plainAndCappedRowAndStack_inFixedColumn_preserveFillingChildPercentages() throws {
        let fixed = #"{"dimension":{"height":{"type":"fixed","value":200}}}"#
        func assertHeight(styleName: String, containerStyle: String, expectedHeight: CGFloat) throws {
            let halves: [LayoutSchemaViewModel] = [
                .column(try percentageHeightColumn(50, contentHeight: 10)),
                .column(try styledColumn(#"{"dimension":{"height":{"type":"percentage","value":50}}}"#))
            ]
            let stretched = try styledColumn(#"{"flexChild":{"alignSelf":"stretch"}}"#, children: halves)
            let weighted = try styledColumn(#"{"flexChild":{"weight":1}}"#, children: halves)
            let containers: [(String, LayoutSchemaViewModel)] = [
                ("row", .row(try styledRow(containerStyle, children: [.column(stretched)]))),
                ("zStack", .zStack(try styledZStack(containerStyle, children: [.column(weighted)])))
            ]
            for (containerName, container) in containers {
                let parent = try styledColumn(fixed, children: [container])
                XCTAssertEqual(try renderedRedHeight(.column(parent)), expectedHeight, accuracy: 1,
                               "\(styleName) \(containerName)")
            }
        }
        try assertHeight(styleName: "plain", containerStyle: "{}", expectedHeight: 100)
        try assertHeight(styleName: "capped", containerStyle: #"{"dimension":{"maxHeight":120}}"#, expectedHeight: 60)
    }

    /// A row with `alignItems: stretch` applies vertical fixedSize even inside a fixed-height
    /// column, so its stretched child keeps percentage children at content height instead of looping.
    func test_stretchingRow_inFixedColumn_keepsStretchedColumnAtContentHeight() throws {
        let fixed = #"{"dimension":{"height":{"type":"fixed","value":200}}}"#
        let child = try styledColumn("{}", children: try percentageChildBesideSibling())
        let row = try styledRow(#"{"container":{"alignItems":"stretch"}}"#, children: [.column(child)])
        let parent = try styledColumn(fixed, children: [.row(row)])
        XCTAssertEqual(try renderedRedHeight(.column(parent)), 10, accuracy: 1)
    }

    /// A vertical scroll view offers its content no height bound even when its viewport has a
    /// fixed height, so a stretched column inside a plain row in it keeps percentage children at
    /// content height instead of growing on every pass.
    func test_plainRow_inFixedScrollableColumn_keepsStretchedColumnAtContentHeight() throws {
        let fixed = #"{"dimension":{"height":{"type":"fixed","value":200}}}"#
        let stretched = try styledColumn(#"{"flexChild":{"alignSelf":"stretch"}}"#,
                                         children: try percentageChildBesideSibling())
        let row = try styledRow("{}", children: [.column(stretched)])
        let scrollable = try styledColumn(fixed, children: [.row(row)])
        XCTAssertEqual(try renderedRedHeight(.scrollableColumn(scrollable)), 10, accuracy: 1)
    }

    /// A weighted child directly inside a fixed- or percentage-height scrollable column fills the
    /// remaining viewport pinned by `scrollContentMinHeight`, so its percentage children resolve
    /// against that share rather than collapsing to content height; a wrapping scrollable column
    /// still keeps a weighted child's percentage children at content height.
    func test_weightedChildren_inScrollableColumn_followViewportPinning() throws {
        let header = try styledColumn(#"{"dimension":{"height":{"type":"fixed","value":60}}}"#)
        let halves: [LayoutSchemaViewModel] = [
            .column(try percentageHeightColumn(50, contentHeight: 10)),
            .column(try styledColumn(#"{"dimension":{"height":{"type":"percentage","value":50}}}"#))
        ]
        let weightedColumn = try styledColumn(#"{"flexChild":{"weight":1}}"#, children: halves)
        let stretchedInRow = try styledColumn(#"{"flexChild":{"alignSelf":"stretch"}}"#, children: halves)
        let weightedRow = try styledRow(#"{"flexChild":{"weight":1}}"#, children: [.column(stretchedInRow)])

        let fixedScrollable = try styledColumn(#"{"dimension":{"height":{"type":"fixed","value":300}}}"#,
                                               children: [.column(header), .column(weightedColumn)])
        XCTAssertEqual(try renderedRedHeight(.scrollableColumn(fixedScrollable)), 120, accuracy: 1, "fixed weighted column")

        let percentageScrollable = try styledColumn(#"{"dimension":{"height":{"type":"percentage","value":100}}}"#,
                                                    children: [.column(header), .column(weightedColumn)])
        let fixedParent = try styledColumn(#"{"dimension":{"height":{"type":"fixed","value":300}}}"#,
                                           children: [.scrollableColumn(percentageScrollable)])
        XCTAssertEqual(try renderedRedHeight(.column(fixedParent)), 120, accuracy: 1, "percentage weighted column")

        let fixedScrollableRow = try styledColumn(#"{"dimension":{"height":{"type":"fixed","value":300}}}"#,
                                                  children: [.column(header), .row(weightedRow)])
        XCTAssertEqual(try renderedRedHeight(.scrollableColumn(fixedScrollableRow)), 120, accuracy: 1, "fixed weighted row")

        let wrappingWeighted = try styledColumn(#"{"flexChild":{"weight":1}}"#,
                                                children: try percentageChildBesideSibling())
        let wrappingScrollable = try styledColumn("{}", children: [.column(wrappingWeighted)])
        XCTAssertEqual(try renderedRedHeight(.scrollableColumn(wrappingScrollable)), 10, accuracy: 1, "wrapping weighted column")
    }

    /// Overlay and bottom-sheet roots propose a fixed screen or detent height rather than content
    /// height, so a wrapping column (with or without a plain row or stack inside it) forwards that
    /// bounded proposal and a capped child column keeps sizing percentage descendants against its
    /// capped height.
    func test_cappedColumn_inWrappingColumn_underOverlayAndBottomSheet_preservesPercentageChildren() throws {
        let state = LayoutState()
        let cases: [(String, () throws -> LayoutSchemaViewModel)] = [
            ("direct", { .column(try self.cappedColumnWithPercentageChild()) }),
            ("plain row", {
                let cappedStretched = try self.cappedColumnWithPercentageChild(flexStyle: #"{"alignSelf":"stretch"}"#)
                return .row(try self.styledRow("{}", children: [.column(cappedStretched)]))
            }),
            ("plain zStack", {
                let cappedWeighted = try self.cappedColumnWithPercentageChild(flexStyle: #"{"weight":1}"#)
                return .zStack(try self.styledZStack("{}", children: [.column(cappedWeighted)]))
            })
        ]
        for (name, makeChild) in cases {
            let overlayParent = try styledColumn("{}", children: [try makeChild()])
            let overlay = OverlayComponent(model: OverlayViewModel(
                children: [.column(overlayParent)],
                allowBackdropToClose: false,
                defaultStyle: nil,
                wrapperStyle: nil,
                eventService: nil,
                layoutState: state
            ))
            XCTAssertEqual(try renderedRedSize(of: overlay.frame(width: 350, height: 350)).height, 40,
                           accuracy: 1, "overlay \(name)")

            let sheetParent = try styledColumn("{}", children: [try makeChild()])
            let sheet = BottomSheetComponent(model: BottomSheetViewModel(
                children: [.column(sheetParent)],
                allowBackdropToClose: false,
                defaultStyle: nil,
                eventService: nil,
                layoutState: state
            ))
            XCTAssertEqual(try renderedRedSize(of: sheet.frame(width: 350, height: 350)).height, 40,
                           accuracy: 1, "bottom sheet \(name)")
        }
    }

    /// Unstyled transparent forwarding containers inside a fixed-height column forward the bounded
    /// fill policy, so an uncapped filling child inside them resolves percentage descendants against
    /// the offered height rather than shrinking to intrinsic content height.
    func test_unstyledForwardingContainers_inFixedColumn_preserveFillingChildPercentages() throws {
        let fixed = #"{"dimension":{"height":{"type":"fixed","value":200}}}"#
        let halves: [LayoutSchemaViewModel] = [
            .column(try percentageHeightColumn(50, contentHeight: 10)),
            .column(try styledColumn(#"{"dimension":{"height":{"type":"percentage","value":50}}}"#))
        ]
        let filling = try styledColumn(#"{"flexChild":{"alignSelf":"stretch","weight":1}}"#, children: halves)
        for (name, wrapper) in try forwardingLayouts(.column(filling), state: LayoutState(), style: nil) {
            let parent = try styledColumn(fixed, children: [wrapper])
            XCTAssertEqual(try renderedRedHeight(.column(parent)), 100, accuracy: 1, name)
        }
        let capped = #"{"dimension":{"maxHeight":120}}"#
        for (name, wrapper) in try forwardingLayouts(.column(filling), state: LayoutState(), style: capped) {
            let stack = try styledZStack("{}", children: [wrapper])
            let wrapping = try styledColumn("{}", children: [.zStack(stack)])
            let parent = try styledColumn(fixed, children: [.column(wrapping)])
            XCTAssertEqual(try renderedRedHeight(.column(parent)), 60, accuracy: 1, "capped \(name)")
        }
    }

    /// Overlay, bottom-sheet and fixed-height layouts whose wrapping column holds a plain row or
    /// stack with an uncapped filling child preserve the inherited bounded height proposal, so
    /// percentage children resolve against the filling column rather than content height.
    func test_uncappedFillingColumn_inWrappingColumn_underBoundedParents_preservesPercentageChildren() throws {
        let state = LayoutState()
        let fixed = #"{"dimension":{"height":{"type":"fixed","value":200}}}"#
        let cases: [(String, () throws -> LayoutSchemaViewModel)] = [
            ("plain row", {
                let halves: [LayoutSchemaViewModel] = [
                    .column(try self.percentageHeightColumn(50, contentHeight: 10)),
                    .column(try self.styledColumn(#"{"dimension":{"height":{"type":"percentage","value":50}}}"#))
                ]
                let stretched = try self.styledColumn(#"{"flexChild":{"alignSelf":"stretch"}}"#, children: halves)
                return .row(try self.styledRow("{}", children: [.column(stretched)]))
            }),
            ("plain zStack", {
                let halves: [LayoutSchemaViewModel] = [
                    .column(try self.percentageHeightColumn(50, contentHeight: 10)),
                    .column(try self.styledColumn(#"{"dimension":{"height":{"type":"percentage","value":50}}}"#))
                ]
                let weighted = try self.styledColumn(#"{"flexChild":{"weight":1}}"#, children: halves)
                return .zStack(try self.styledZStack("{}", children: [.column(weighted)]))
            })
        ]
        for (name, makeChild) in cases {
            let fixedWrapping = try styledColumn("{}", children: [try makeChild()])
            let fixedParent = try styledColumn(fixed, children: [.column(fixedWrapping)])
            XCTAssertEqual(try renderedRedHeight(.column(fixedParent)), 100, accuracy: 1, "fixed \(name)")

            let overlayWrapping = try styledColumn("{}", children: [try makeChild()])
            let overlay = OverlayComponent(model: OverlayViewModel(
                children: [.column(overlayWrapping)],
                allowBackdropToClose: false,
                defaultStyle: nil,
                wrapperStyle: nil,
                eventService: nil,
                layoutState: state
            ))
            XCTAssertEqual(try renderedRedSize(of: overlay.frame(width: 350, height: 350)).height, 175,
                           accuracy: 1, "overlay \(name)")

            let sheetWrapping = try styledColumn("{}", children: [try makeChild()])
            let sheet = BottomSheetComponent(model: BottomSheetViewModel(
                children: [.column(sheetWrapping)],
                allowBackdropToClose: false,
                defaultStyle: nil,
                eventService: nil,
                layoutState: state
            ))
            XCTAssertEqual(try renderedRedSize(of: sheet.frame(width: 350, height: 350)).height, 175,
                           accuracy: 1, "bottom sheet \(name)")
        }
    }

    // MARK: - Helpers

    private func percentageHeightColumn(_ percentage: Int, contentHeight: Int) throws -> ColumnViewModel {
        let content = try styledColumn(#"{"dimension":{"height":{"type":"fixed","value":\#(contentHeight)}}}"#)
        let child = try percentageColumn(percentage)
        child.children = [.column(content)]
        return child
    }

    private func cappedColumnWithPercentageChild(flexStyle: String? = nil) throws -> ColumnViewModel {
        let sibling = try styledColumn(#"{"dimension":{"height":{"type":"fixed","value":80}}}"#)
        let style = flexStyle.map { #"{"dimension":{"maxHeight":80},"flexChild":\#($0)}"# } ?? #"{"dimension":{"maxHeight":80}}"#
        return try styledColumn(style,
                                children: [.column(try percentageHeightColumn(50, contentHeight: 10)),
                                           .column(sibling)])
    }

    private func percentageChildBesideSibling() throws -> [LayoutSchemaViewModel] {
        let content = try styledColumn(#"{"dimension":{"height":{"type":"fixed","value":10}}}"#)
        let child = try percentageColumn(100)
        child.children = [.column(content)]
        let sibling = try styledColumn(#"{"dimension":{"height":{"type":"fixed","value":20}}}"#)
        return [.column(child), .column(sibling)]
    }

    private func percentageColumn(_ percentage: Int) throws -> ColumnViewModel {
        try styledColumn("""
        {"dimension":{"width":{"type":"fixed","value":20},"height":{"type":"percentage","value":\(percentage)}},
         "background":{"backgroundColor":{"light":"#D92D20"}}}
        """)
    }

    private func styledColumn(_ json: String, children: [LayoutSchemaViewModel] = []) throws -> ColumnViewModel {
        let style = try JSONDecoder().decode(ColumnStyle.self, from: Data(json.utf8))
        return ColumnViewModel(children: children, defaultStyle: [style], pressedStyle: nil,
                               hoveredStyle: nil, disabledStyle: nil, accessibilityGrouped: false,
                               layoutState: LayoutState())
    }

    /// A red column at a percentage width around 30 points of content.
    private func percentageWidthColumn(_ percentage: Int) throws -> ColumnViewModel {
        let content =
            try styledColumn(#"{"dimension":{"width":{"type":"fixed","value":30},"height":{"type":"fixed","value":20}}}"#)
        return try styledColumn("""
        {"dimension":{"width":{"type":"percentage","value":\(percentage)}},
         "background":{"backgroundColor":{"light":"#D92D20"}}}
        """, children: [.column(content)])
    }

    private func onePointSibling() throws -> ColumnViewModel {
        try styledColumn(#"{"dimension":{"width":{"type":"fixed","value":1},"height":{"type":"fixed","value":20}}}"#)
    }

    private func styles<Style: Decodable>(_ json: String?) throws -> [Style]? {
        try json.map { [try JSONDecoder().decode(Style.self, from: Data($0.utf8))] }
    }

    private func styledRow(_ json: String, children: [LayoutSchemaViewModel]) throws -> RowViewModel {
        let styles = try JSONDecoder().decode(
            LayoutStyle<RowElements, ConditionalStyleTransition<RowTransitions, WhenPredicate>>.self,
            from: Data(#"{"elements":{"own":[{"default":\#(json)}]}}"#.utf8)
        )
        let transformer = LayoutTransformer(layoutPlugin: get_mock_layout_plugin())
        return try transformer.getRow(styles, children: children)
    }

    private func styledZStack(_ json: String, children: [LayoutSchemaViewModel]) throws -> ZStackViewModel {
        let style = try JSONDecoder().decode(ZStackStyle.self, from: Data(json.utf8))
        return ZStackViewModel(children: children, defaultStyle: [style], pressedStyle: nil,
                               hoveredStyle: nil, disabledStyle: nil, accessibilityGrouped: false,
                               layoutState: LayoutState())
    }

    private func forwardingLayouts(_ child: LayoutSchemaViewModel, state: LayoutState,
                                   style: String? = nil) throws -> [(String, LayoutSchemaViewModel)] {
        [
            ("one-by-one", .oneByOne(OneByOneViewModel(children: [child], defaultStyle: try styles(style), transition: nil,
                                                       eventService: nil, slots: [], layoutState: state))),
            ("grouped", .groupDistribution(GroupedDistributionViewModel(children: [child],
                                                                        defaultStyle: try styles(style),
                                                                        viewableItems: [1],
                                                                        transition: .fadeInOut(
                                                                            FadeInOutTransitionSettings(duration: 0)
                                                                        ),
                                                                        eventService: nil, slots: [], layoutState: state))),
            ("progress control", .progressControl(ProgressControlViewModel(children: [child], defaultStyle: try styles(style),
                                                                           pressedStyle: nil, hoveredStyle: nil,
                                                                           disabledStyle: nil, direction: .forward,
                                                                           layoutState: state)))
        ]
    }

    private func renderedRedHeight(_ layout: LayoutSchemaViewModel) throws -> CGFloat {
        try renderedRedSize(layout).height
    }

    private func renderedRedSize(_ layout: LayoutSchemaViewModel) throws -> CGSize {
        try renderedRedSize(of: TestPlaceHolder(layout: layout).frame(width: 350, height: 350))
    }

    private func renderedRedSize<Content: View>(of rootView: Content) throws -> CGSize {
        let host = UIHostingController(rootView: rootView)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        let rendered = expectation(description: "render percentage layout")
        var image: UIImage?
        Snapshotting<UIViewController, UIImage>.wait(for: 1, on: .image(on: snapshotDevice)).snapshot(host).run {
            image = $0
            rendered.fulfill()
        }
        wait(for: [rendered], timeout: 5)
        let screenshot = try XCTUnwrap(image)
        let attachment = XCTAttachment(image: screenshot)
        attachment.lifetime = .keepAlways
        add(attachment)
        let cgImage = try XCTUnwrap(screenshot.cgImage)
        let width = cgImage.width
        let height = cgImage.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let (redRows, redColumns) = try pixels.withUnsafeMutableBytes { buffer -> (Int, Int) in
            let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: width, height: height,
                                                  bitsPerComponent: 8, bytesPerRow: width * 4,
                                                  space: CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            let bytes = buffer.bindMemory(to: UInt8.self)
            func isRed(_ x: Int, _ y: Int) -> Bool {
                let index = (y * width + x) * 4
                return bytes[index] > 180 && bytes[index + 1] < 80 && bytes[index + 2] < 80
            }
            let rows = (0..<height).filter { y in (0..<width).contains { x in isRed(x, y) } }.count
            let columns = (0..<width).filter { x in (0..<height).contains { y in isRed(x, y) } }.count
            return (rows, columns)
        }
        return CGSize(width: CGFloat(redColumns)/screenshot.scale, height: CGFloat(redRows)/screenshot.scale)
    }

    private func heightModifier(
        parent: CGFloat,
        percentage: Float,
        margin: FrameAlignmentProperty? = nil
    ) -> PercentageHeightModifier {
        PercentageHeightModifier(height: parent,
                                 percentage: .percentage(percentage),
                                 verticalAxisAlignment: .top,
                                 margin: margin)
    }

    private func widthModifier(
        parent: CGFloat,
        percentage: Float,
        margin: FrameAlignmentProperty? = nil
    ) -> PercentageWidthModifier {
        PercentageWidthModifier(width: parent,
                                percentage: .percentage(percentage),
                                horizontalAxisAlignment: .leading,
                                margin: margin)
    }

    private func transformedColumn(_ column: ColumnModel<LayoutSchemaModel, WhenPredicate>) throws -> ColumnViewModel {
        let transformer = LayoutTransformer(layoutPlugin: get_mock_layout_plugin())
        return try transformer.getColumn(
            column.styles,
            children: transformer.transformChildren(column.children, context: .outer([]))
        )
    }

    /// Renders `column` as an embedded layout and waits until no new height has been reported for
    /// half a second, then checks that every reported height is finite and that the reports stopped.
    private func assertEmbeddedHeightSettles(
        _ column: ColumnViewModel,
        in range: ClosedRange<CGFloat>,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        var heights: [CGFloat] = []
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        // Propose content height vertically so greedy maxHeight/stretch frames measure
        // their content rather than expanding to the full window safe-area height.
        window.rootViewController = UIHostingController(rootView: EmbeddedComponent(
            layout: .column(column),
            layoutState: LayoutState(),
            eventService: nil,
            onLoad: nil,
            onSizeChange: { heights.append($0) }
        ).fixedSize(horizontal: false, vertical: true))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        let deadline = Date().addingTimeInterval(5)
        var reportCount = -1
        while heights.isEmpty || heights.count != reportCount, Date() < deadline {
            reportCount = heights.count
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        }

        let lastHeight = try XCTUnwrap(heights.last, "no height was reported", file: file, line: line)
        XCTAssertTrue(heights.allSatisfy(\.isFinite), "reported heights: \(heights)", file: file, line: line)
        XCTAssertTrue(range.contains(lastHeight), "reported heights: \(heights)", file: file, line: line)
        XCTAssertTrue(heights.allSatisfy { $0 <= range.upperBound }, "reported heights: \(heights)", file: file, line: line)
        XCTAssertEqual(heights.count, reportCount, "the height was still changing", file: file, line: line)
    }
}

private struct NestedForwardingCase {
    let name: String
    let outerStyle: String?
    let innerStyle: String?
    let percentage: Int
    let expectedWidth: CGFloat
}
