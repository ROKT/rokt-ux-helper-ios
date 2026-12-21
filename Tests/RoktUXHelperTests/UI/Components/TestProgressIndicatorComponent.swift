import XCTest
import SwiftUI
import ViewInspector
@testable import RoktUXHelper
import DcuiSchema

@available(iOS 15.0, *)
final class TestProgressIndicatorComponent: XCTestCase {

    func test_progress_indicator() throws {
        let progressIndicatorUIModel = try get_model(model: ModelTestData.ProgressIndicatorData.progressIndicatorUI())
        progressIndicatorUIModel.updateDataBinding(dataBinding: .value(progressIndicatorUIModel.indicator))

        let view = TestPlaceHolder(layout: .progressIndicator(progressIndicatorUIModel))

        let progressIndicator = try view.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(ProgressIndicatorComponent.self)
            .actualView()
            .inspect()
            .hStack()

        // test custom modifier class
        let paddingModifier = try progressIndicator.modifier(PaddingModifier.self)
        XCTAssertEqual(try paddingModifier.actualView().padding, FrameAlignmentProperty(top: 10, right: 10, bottom: 10, left: 10))

        // test the effect of custom modifier
        let padding = try progressIndicator.padding()
        XCTAssertEqual(padding, EdgeInsets(top: 10.0, leading: 10.0, bottom: 10.0, trailing: 10.0))

        XCTAssertEqual(try progressIndicator.accessibilityLabel().string(), "1 of 1")
        XCTAssertEqual(try progressIndicator.accessibilityHidden(), false)
    }

    func test_start_position_progress_indicator() throws {
        let view = TestPlaceHolder(layout: LayoutSchemaViewModel.progressIndicator(try get_model(
            model: ModelTestData.ProgressIndicatorData.startPosition()
        )))

        let progressIndicatorComponent = try view.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(ProgressIndicatorComponent.self)
            .actualView()

        let progressIndicatorView = try progressIndicatorComponent
            .inspect()

        // test page indicator is empty view as startPosition=2
        XCTAssertNotNil(try progressIndicatorView.emptyView())
        XCTAssertEqual(progressIndicatorComponent.startIndex, 1)
    }

    func test_start_position_beyond_total_pages_progress_indicator() throws {
        // 6 offers shown 3 at a time is 2 pages, so a start position of 5 has no indicator to draw
        let layoutState = LayoutState()
        layoutState.items[LayoutState.totalItemsKey] = 6
        layoutState.items[LayoutState.viewableItemsKey] = Binding<Int>.constant(3)
        layoutState.items[LayoutState.currentProgressKey] = Binding<Int>.constant(5)

        let progressIndicatorComponent = try progressIndicatorComponent(startPosition: 5, layoutState: layoutState)

        XCTAssertEqual(progressIndicatorComponent.startIndex, 4)
        XCTAssertEqual(progressIndicatorComponent.totalPages, 2)
        XCTAssertNotNil(try progressIndicatorComponent.inspect().emptyView())
    }

    func test_zero_viewable_items_progress_indicator() throws {
        let layoutState = LayoutState()
        layoutState.items[LayoutState.totalItemsKey] = 6
        layoutState.items[LayoutState.viewableItemsKey] = Binding<Int>.constant(0)
        layoutState.items[LayoutState.currentProgressKey] = Binding<Int>.constant(0)

        let progressIndicatorComponent = try progressIndicatorComponent(startPosition: nil, layoutState: layoutState)

        XCTAssertEqual(progressIndicatorComponent.totalPages, 0)
        XCTAssertNotNil(try progressIndicatorComponent.inspect().emptyView())
    }

    func test_progress_indicator_with_accessibilityhidden() throws {
        let progressIndicatorUIModel = try get_model(model: ModelTestData.ProgressIndicatorData.accessibilityHidden())
        progressIndicatorUIModel.updateDataBinding(dataBinding: .value(progressIndicatorUIModel.indicator))

        let view = TestPlaceHolder(layout: .progressIndicator(progressIndicatorUIModel))

        let progressIndicator = try view.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(ProgressIndicatorComponent.self)
            .actualView()
            .inspect()
            .hStack()

        XCTAssertEqual(try progressIndicator.accessibilityHidden(), true)
    }

    func test_progress_indicator_bounds_rendered_models_with_placement_budget() throws {
        let layoutState = LayoutState()
        layoutState.items[LayoutState.totalItemsKey] = 3
        layoutState.items[LayoutState.viewableItemsKey] = Binding<Int>.constant(1)
        layoutState.items[LayoutState.currentProgressKey] = Binding<Int>.constant(0)
        let budget = BNFPlacementTextBudget(limit: 12)
        let indicator = String(repeating: "a", count: 10)
        let viewModel = ProgressIndicatorViewModel(
            indicator: indicator,
            defaultStyle: nil,
            indicatorStyle: nil,
            activeIndicatorStyle: nil,
            seenIndicatorStyle: nil,
            startPosition: nil,
            accessibilityHidden: nil,
            layoutState: layoutState,
            eventService: nil,
            textBudget: budget
        )
        viewModel.updateDataBinding(dataBinding: .value(indicator))

        let view = TestPlaceHolder(layout: .progressIndicator(viewModel))
        let richTexts = try view.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(ProgressIndicatorComponent.self)
            .actualView()
            .inspect()
            .hStack()
            .forEach(0)
            .findAll(RichTextComponent.self)

        XCTAssertEqual(richTexts.count, 3)
        let rendered = try richTexts.map { try $0.actualView().model.stateReplacedText }
        let boundValues = try richTexts.map { try $0.actualView().model.boundValue }
        // First indicator consumes 9 bytes over its 1-char authored index, leaving 3 bytes; the rest do not fit.
        XCTAssertEqual(rendered.filter { !$0.isEmpty }.count, 1)
        // Over-budget page models must clear boundValue instead of retaining unbudgeted text.
        XCTAssertEqual(boundValues.filter { !$0.isEmpty }.count, 1)
    }

    func test_progress_indicator_bounds_resolved_value_binding_to_placement_budget() {
        let layoutState = LayoutState()
        let budget = BNFPlacementTextBudget(limit: 10)
        let indicator = "%^DATA.creative.copy.label^%"
        let viewModel = ProgressIndicatorViewModel(
            indicator: indicator,
            defaultStyle: nil,
            indicatorStyle: nil,
            activeIndicatorStyle: nil,
            seenIndicatorStyle: nil,
            startPosition: nil,
            accessibilityHidden: nil,
            layoutState: layoutState,
            eventService: nil,
            textBudget: budget
        )

        viewModel.updateDataBinding(dataBinding: .value(String(repeating: "x", count: 500)))

        guard case .value(let boundText) = viewModel.dataBinding else {
            return XCTFail("Expected a value binding")
        }
        XCTAssertEqual(boundText.utf16.count, indicator.utf16.count + 10)
        let probe = BNFPlacementTextBudget.Reservation(budget)
        XCTAssertFalse(probe.retainDisplay(length: 1, baseLength: 0))

        viewModel.updateDataBinding(dataBinding: .state("IndicatorPosition"))
        XCTAssertTrue(probe.retainDisplay(length: 1, baseLength: 0))
    }

    func test_progress_indicator_blanks_truncated_markup_value_binding() {
        let layoutState = LayoutState()
        let budget = BNFPlacementTextBudget(limit: 10)
        let indicator = "%^DATA.creative.copy.label^%"
        let viewModel = ProgressIndicatorViewModel(
            indicator: indicator,
            defaultStyle: nil,
            indicatorStyle: nil,
            activeIndicatorStyle: nil,
            seenIndicatorStyle: nil,
            startPosition: nil,
            accessibilityHidden: nil,
            layoutState: layoutState,
            eventService: nil,
            textBudget: budget
        )

        viewModel.updateDataBinding(dataBinding: .value("<b>" + String(repeating: "x", count: 500) + "</b>"))

        guard case .value(let boundText) = viewModel.dataBinding else {
            return XCTFail("Expected a value binding")
        }
        XCTAssertTrue(boundText.isEmpty)
    }

    func test_progress_indicator_credits_parent_reservation_for_expanded_value() throws {
        let layoutState = LayoutState()
        layoutState.items[LayoutState.totalItemsKey] = 1
        layoutState.items[LayoutState.viewableItemsKey] = Binding<Int>.constant(1)
        layoutState.items[LayoutState.currentProgressKey] = Binding<Int>.constant(0)
        let budget = BNFPlacementTextBudget(limit: 40)
        let indicator = "%^DATA.creative.copy.label^%"
        let expanded = String(repeating: "a", count: 40)
        let viewModel = ProgressIndicatorViewModel(
            indicator: indicator,
            defaultStyle: nil,
            indicatorStyle: nil,
            activeIndicatorStyle: nil,
            seenIndicatorStyle: nil,
            startPosition: nil,
            accessibilityHidden: nil,
            layoutState: layoutState,
            eventService: nil,
            textBudget: budget
        )
        viewModel.updateDataBinding(dataBinding: .value(expanded))

        let view = TestPlaceHolder(layout: .progressIndicator(viewModel), layoutState: layoutState)
        let richTexts = try view.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(ProgressIndicatorComponent.self)
            .actualView()
            .inspect()
            .hStack()
            .forEach(0)
            .findAll(RichTextComponent.self)

        XCTAssertEqual(richTexts.count, 1)
        let pageModel = try richTexts[0].actualView().model
        XCTAssertEqual(pageModel.boundValue, expanded)
        XCTAssertEqual(pageModel.stateReplacedText, expanded)

        withExtendedLifetime(pageModel) {
            let probe = BNFPlacementTextBudget.Reservation(budget)
            XCTAssertTrue(probe.retainDisplay(length: 1, baseLength: 0))
            XCTAssertFalse(probe.retainDisplay(length: 2, baseLength: 0))
        }
    }

    @MainActor
    func test_progress_indicator_recovers_plain_text_binding_when_budget_returns() throws {
        let layoutState = LayoutState()
        layoutState.items[LayoutState.totalItemsKey] = 1
        layoutState.items[LayoutState.viewableItemsKey] = Binding<Int>.constant(1)
        layoutState.items[LayoutState.currentProgressKey] = Binding<Int>.constant(0)
        let budget = BNFPlacementTextBudget(limit: 40)
        let sibling = BNFPlacementTextBudget.Reservation(budget)
        XCTAssertTrue(sibling.retainDisplay(length: 35, baseLength: 0))

        let indicator = "%^DATA.creative.copy.label^%"
        let expanded = String(repeating: "a", count: 40)
        let viewModel = ProgressIndicatorViewModel(
            indicator: indicator,
            defaultStyle: nil,
            indicatorStyle: nil,
            activeIndicatorStyle: nil,
            seenIndicatorStyle: nil,
            startPosition: nil,
            accessibilityHidden: nil,
            layoutState: layoutState,
            eventService: nil,
            textBudget: budget
        )
        viewModel.updateDataBinding(dataBinding: .value(expanded))

        guard case .value(let clippedText) = viewModel.dataBinding else {
            return XCTFail("Expected a clipped value binding")
        }
        XCTAssertEqual(clippedText, String(repeating: "a", count: 33))

        XCTAssertTrue(sibling.retainDisplay(length: 0, baseLength: 0))
        let drained = expectation(description: "Budget refund applied")
        DispatchQueue.main.async { drained.fulfill() }
        wait(for: [drained], timeout: 2)

        guard case .value(let recoveredText) = viewModel.dataBinding else {
            return XCTFail("Expected a recovered value binding")
        }
        XCTAssertEqual(recoveredText, expanded)

        let view = TestPlaceHolder(layout: .progressIndicator(viewModel), layoutState: layoutState)
        let richTexts = try view.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(ProgressIndicatorComponent.self)
            .actualView()
            .inspect()
            .hStack()
            .forEach(0)
            .findAll(RichTextComponent.self)

        XCTAssertEqual(richTexts.count, 1)
        XCTAssertEqual(try richTexts[0].actualView().model.boundValue, expanded)
        XCTAssertEqual(try richTexts[0].actualView().model.stateReplacedText, expanded)
    }

    @MainActor
    func test_progress_indicator_recovers_markup_binding_when_budget_returns() throws {
        let layoutState = LayoutState()
        layoutState.items[LayoutState.totalItemsKey] = 1
        layoutState.items[LayoutState.viewableItemsKey] = Binding<Int>.constant(1)
        layoutState.items[LayoutState.currentProgressKey] = Binding<Int>.constant(0)
        let budget = BNFPlacementTextBudget(limit: 40)
        let sibling = BNFPlacementTextBudget.Reservation(budget)
        XCTAssertTrue(sibling.retainDisplay(length: 35, baseLength: 0))

        let indicator = "%^DATA.creative.copy.label^%"
        let markup = "<b>" + String(repeating: "a", count: 33) + "</b>"
        let viewModel = ProgressIndicatorViewModel(
            indicator: indicator,
            defaultStyle: nil,
            indicatorStyle: nil,
            activeIndicatorStyle: nil,
            seenIndicatorStyle: nil,
            startPosition: nil,
            accessibilityHidden: nil,
            layoutState: layoutState,
            eventService: nil,
            textBudget: budget
        )
        viewModel.updateDataBinding(dataBinding: .value(markup))

        guard case .value(let blankedText) = viewModel.dataBinding else {
            return XCTFail("Expected a blanked value binding")
        }
        XCTAssertTrue(blankedText.isEmpty)

        let initialView = TestPlaceHolder(layout: .progressIndicator(viewModel), layoutState: layoutState)
        let initialComponent = try initialView.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(ProgressIndicatorComponent.self)
            .actualView()
        XCTAssertNotNil(try initialComponent.inspect().emptyView())

        XCTAssertTrue(sibling.retainDisplay(length: 0, baseLength: 0))
        let drained = expectation(description: "Budget refund applied")
        DispatchQueue.main.async { drained.fulfill() }
        wait(for: [drained], timeout: 2)

        guard case .value(let recoveredText) = viewModel.dataBinding else {
            return XCTFail("Expected a recovered markup binding")
        }
        XCTAssertEqual(recoveredText, markup)

        let recoveredView = TestPlaceHolder(layout: .progressIndicator(viewModel), layoutState: layoutState)
        let richTexts = try recoveredView.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(ProgressIndicatorComponent.self)
            .actualView()
            .inspect()
            .hStack()
            .forEach(0)
            .findAll(RichTextComponent.self)

        XCTAssertEqual(richTexts.count, 1)
        XCTAssertEqual(try richTexts[0].actualView().model.boundValue, markup)
    }

    @MainActor
    func test_progress_indicator_renders_authored_markup_label_at_exhausted_budget_boundary() throws {
        let layoutState = LayoutState()
        layoutState.items[LayoutState.totalItemsKey] = 2
        layoutState.items[LayoutState.viewableItemsKey] = Binding<Int>.constant(1)
        layoutState.items[LayoutState.currentProgressKey] = Binding<Int>.constant(0)
        let budget = BNFPlacementTextBudget(limit: 0)

        let fittingIndicator = "<b>•</b>"
        let fittingModel = ProgressIndicatorViewModel(
            indicator: fittingIndicator,
            defaultStyle: nil,
            indicatorStyle: nil,
            activeIndicatorStyle: nil,
            seenIndicatorStyle: nil,
            startPosition: nil,
            accessibilityHidden: nil,
            layoutState: layoutState,
            eventService: nil,
            textBudget: budget
        )
        fittingModel.updateDataBinding(dataBinding: .value(fittingIndicator))

        let fittingView = TestPlaceHolder(layout: .progressIndicator(fittingModel), layoutState: layoutState)
        let fittingPages = try fittingView.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(ProgressIndicatorComponent.self)
            .actualView()
            .inspect()
            .hStack()
            .forEach(0)
            .findAll(RichTextComponent.self)
            .map { try $0.actualView().model }

        XCTAssertEqual(fittingPages.count, 2)
        let rendered = expectation(description: "Authored markup rendered")
        DispatchQueue.main.async { rendered.fulfill() }
        wait(for: [rendered], timeout: 2)

        for pageModel in fittingPages {
            XCTAssertEqual(pageModel.boundValue, fittingIndicator)
            XCTAssertEqual(pageModel.attributedString.string, "•")
        }

        let overflowingIndicator = "<b>••</b>"
        let overflowingModel = ProgressIndicatorViewModel(
            indicator: overflowingIndicator,
            defaultStyle: nil,
            indicatorStyle: nil,
            activeIndicatorStyle: nil,
            seenIndicatorStyle: nil,
            startPosition: nil,
            accessibilityHidden: nil,
            layoutState: layoutState,
            eventService: nil,
            textBudget: budget
        )
        overflowingModel.updateDataBinding(dataBinding: .value(overflowingIndicator))

        let overflowingView = TestPlaceHolder(layout: .progressIndicator(overflowingModel), layoutState: layoutState)
        let overflowingPages = try overflowingView.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(ProgressIndicatorComponent.self)
            .actualView()
            .inspect()
            .hStack()
            .forEach(0)
            .findAll(RichTextComponent.self)
            .map { try $0.actualView().model }

        XCTAssertEqual(overflowingPages.count, 2)
        for pageModel in overflowingPages {
            XCTAssertTrue(pageModel.boundValue.isEmpty)
        }
    }

    @MainActor
    func test_progress_indicator_charges_authored_markup_by_visible_length_at_raw_fit_boundary() throws {
        let layoutState = LayoutState()
        layoutState.items[LayoutState.totalItemsKey] = 2
        layoutState.items[LayoutState.viewableItemsKey] = Binding<Int>.constant(1)
        layoutState.items[LayoutState.currentProgressKey] = Binding<Int>.constant(0)
        let indicator = "<b>••</b>"
        let authoredBudget = BNFPlacementTextBudget(limit: 8)

        let authoredModel = ProgressIndicatorViewModel(
            indicator: indicator,
            defaultStyle: nil,
            indicatorStyle: nil,
            activeIndicatorStyle: nil,
            seenIndicatorStyle: nil,
            startPosition: nil,
            accessibilityHidden: nil,
            layoutState: layoutState,
            eventService: nil,
            textBudget: authoredBudget
        )
        authoredModel.updateDataBinding(dataBinding: .value(indicator))

        let authoredView = TestPlaceHolder(layout: .progressIndicator(authoredModel), layoutState: layoutState)
        let authoredPages = try authoredView.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(ProgressIndicatorComponent.self)
            .actualView()
            .inspect()
            .hStack()
            .forEach(0)
            .findAll(RichTextComponent.self)
            .map { try $0.actualView().model }

        XCTAssertEqual(authoredPages.count, 2)
        let rendered = expectation(description: "Authored markup pages rendered")
        DispatchQueue.main.async { rendered.fulfill() }
        wait(for: [rendered], timeout: 2)

        for pageModel in authoredPages {
            XCTAssertEqual(pageModel.boundValue, indicator)
            XCTAssertEqual(pageModel.attributedString.string, "••")
        }

        withExtendedLifetime(authoredPages) {
            let probe = BNFPlacementTextBudget.Reservation(authoredBudget)
            XCTAssertTrue(probe.retainDisplay(length: 6, baseLength: 0))
            XCTAssertFalse(probe.retainDisplay(length: 7, baseLength: 0))
        }

        let resolvedBudget = BNFPlacementTextBudget(limit: 8)
        let resolvedModel = ProgressIndicatorViewModel(
            indicator: "%^DATA.creative.copy.label^%",
            defaultStyle: nil,
            indicatorStyle: nil,
            activeIndicatorStyle: nil,
            seenIndicatorStyle: nil,
            startPosition: nil,
            accessibilityHidden: nil,
            layoutState: layoutState,
            eventService: nil,
            textBudget: resolvedBudget
        )
        resolvedModel.updateDataBinding(dataBinding: .value(indicator))

        let resolvedView = TestPlaceHolder(layout: .progressIndicator(resolvedModel), layoutState: layoutState)
        let resolvedPages = try resolvedView.inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(ProgressIndicatorComponent.self)
            .actualView()
            .inspect()
            .hStack()
            .forEach(0)
            .findAll(RichTextComponent.self)
            .map { try $0.actualView().model }

        XCTAssertEqual(resolvedPages.count, 2)
        XCTAssertEqual(resolvedPages[0].boundValue, indicator)
        XCTAssertTrue(resolvedPages[1].boundValue.isEmpty)
    }

    @MainActor
    func test_progress_indicator_retains_page_text_models_across_rerenders() throws {
        let layoutState = LayoutState()
        layoutState.items[LayoutState.totalItemsKey] = 2
        layoutState.items[LayoutState.viewableItemsKey] = Binding<Int>.constant(1)
        layoutState.items[LayoutState.currentProgressKey] = Binding<Int>.constant(0)
        let indicator = "<b>•</b>"
        let viewModel = ProgressIndicatorViewModel(
            indicator: indicator,
            defaultStyle: nil,
            indicatorStyle: nil,
            activeIndicatorStyle: nil,
            seenIndicatorStyle: nil,
            startPosition: nil,
            accessibilityHidden: nil,
            layoutState: layoutState,
            eventService: nil
        )
        viewModel.updateDataBinding(dataBinding: .value(indicator))

        let firstPages = try TestPlaceHolder(layout: .progressIndicator(viewModel), layoutState: layoutState)
            .inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(ProgressIndicatorComponent.self)
            .actualView()
            .inspect()
            .hStack()
            .forEach(0)
            .findAll(RichTextComponent.self)
            .map { try $0.actualView().model }

        guard firstPages.count == 2 else {
            return XCTFail("Expected 2 initial page models, got \(firstPages.count)")
        }
        let rendered = expectation(description: "Initial HTML rendered")
        DispatchQueue.main.async { rendered.fulfill() }
        wait(for: [rendered], timeout: 2)
        XCTAssertEqual(firstPages.map(\.attributedString.string), ["•", "•"])

        let secondPages = try TestPlaceHolder(layout: .progressIndicator(viewModel), layoutState: layoutState)
            .inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(ProgressIndicatorComponent.self)
            .actualView()
            .inspect()
            .hStack()
            .forEach(0)
            .findAll(RichTextComponent.self)
            .map { try $0.actualView().model }

        guard secondPages.count == 2 else {
            return XCTFail("Expected 2 re-rendered page models, got \(secondPages.count)")
        }
        XCTAssertTrue(firstPages[0] === secondPages[0])
        XCTAssertTrue(firstPages[1] === secondPages[1])
        XCTAssertEqual(secondPages.map(\.attributedString.string), ["•", "•"])
    }

    private final class HostedProgressState: ObservableObject {
        @Published var currentPage: Int
        @Published var viewable: Int
        @Published var isMounted: Bool

        init(currentPage: Int = 0, viewable: Int = 1, isMounted: Bool = true) {
            self.currentPage = currentPage
            self.viewable = viewable
            self.isMounted = isMounted
        }
    }

    private struct HostedProgressIndicator: View {
        @ObservedObject var state: HostedProgressState
        let viewModel: ProgressIndicatorViewModel
        let screenSize: GlobalScreenSize

        var body: some View {
            Group {
                if state.isMounted {
                    ProgressIndicatorComponent(
                        config: ComponentConfig(parent: .root, position: 0),
                        model: viewModel,
                        parentWidth: .constant(nil),
                        parentHeight: .constant(nil),
                        parentOverride: nil
                    )
                } else {
                    EmptyView()
                }
            }
            .environmentObject(screenSize)
        }
    }

    private func makeIndicatorTextStyle(fontSize: Float) -> TextStylingProperties {
        TextStylingProperties(
            textColor: nil,
            fontSize: fontSize,
            fontFamily: nil,
            fontWeight: nil,
            lineHeight: nil,
            horizontalTextAlign: nil,
            baselineTextAlign: nil,
            fontStyle: nil,
            textTransform: nil,
            letterSpacing: nil,
            textDecoration: nil,
            lineLimit: nil
        )
    }

    private func renderedFontPointSize(of model: RichTextViewModel) -> CGFloat? {
        guard model.attributedString.length > 0,
              let font = model.attributedString.attribute(.font, at: 0, effectiveRange: nil) as? UIFont
        else { return nil }
        return font.pointSize
    }

    @MainActor
    func test_progress_indicator_updates_role_style_and_prunes_removed_pages() throws {
        let state = HostedProgressState(currentPage: 0, viewable: 1, isMounted: true)
        let screenSize = GlobalScreenSize()
        screenSize.width = 400

        let layoutState = LayoutState()
        layoutState.items[LayoutState.totalItemsKey] = 3
        layoutState.items[LayoutState.viewableItemsKey] = Binding<Int>.constant(state.viewable)
        layoutState.items[LayoutState.currentProgressKey] = Binding<Int>.constant(state.currentPage)
        layoutState.items[LayoutState.breakPointsSharedKey] = ["wide": Float(320)]

        let inactiveStyle = IndicatorStyles(
            container: nil,
            background: nil,
            border: nil,
            dimension: nil,
            flexChild: nil,
            spacing: SpacingStylingProperties(padding: "2", margin: nil, offset: nil),
            text: makeIndicatorTextStyle(fontSize: 12)
        )
        let activeCompactStyle = IndicatorStyles(
            container: nil,
            background: nil,
            border: nil,
            dimension: nil,
            flexChild: nil,
            spacing: SpacingStylingProperties(padding: "2", margin: nil, offset: nil),
            text: makeIndicatorTextStyle(fontSize: 16)
        )
        let activeWideStyle = IndicatorStyles(
            container: nil,
            background: nil,
            border: nil,
            dimension: nil,
            flexChild: nil,
            spacing: SpacingStylingProperties(padding: "24", margin: nil, offset: nil),
            text: makeIndicatorTextStyle(fontSize: 28)
        )
        let seenStyle = IndicatorStyles(
            container: nil,
            background: nil,
            border: nil,
            dimension: nil,
            flexChild: nil,
            spacing: SpacingStylingProperties(padding: "4", margin: nil, offset: nil),
            text: makeIndicatorTextStyle(fontSize: 14)
        )

        let expectedInactiveSize = try XCTUnwrap(inactiveStyle.text?.styledUIFont?.pointSize)
        let expectedActiveWideFont = try XCTUnwrap(activeWideStyle.text?.styledUIFont)
        let expectedActiveWideSize = expectedActiveWideFont.pointSize
        let expectedSeenSize = try XCTUnwrap(seenStyle.text?.styledUIFont?.pointSize)

        let budget = BNFPlacementTextBudget(limit: 20)
        let indicator = "<b>••</b>"
        let viewModel = ProgressIndicatorViewModel(
            indicator: indicator,
            defaultStyle: nil,
            indicatorStyle: [inactiveStyle],
            activeIndicatorStyle: [activeCompactStyle, activeWideStyle],
            seenIndicatorStyle: [seenStyle],
            startPosition: nil,
            accessibilityHidden: nil,
            layoutState: layoutState,
            eventService: nil,
            textBudget: budget
        )
        viewModel.updateDataBinding(dataBinding: .value(indicator))

        let host = UIHostingController(rootView: HostedProgressIndicator(
            state: state,
            viewModel: viewModel,
            screenSize: screenSize
        ))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 200))
        window.rootViewController = host
        window.isHidden = false
        defer {
            window.rootViewController = nil
            window.isHidden = true
        }
        host.view.layoutIfNeeded()

        func updateProgress(currentPage: Int, viewable: Int? = nil) {
            let nextViewable = viewable ?? state.viewable
            layoutState.items[LayoutState.viewableItemsKey] = Binding<Int>.constant(nextViewable)
            layoutState.items[LayoutState.currentProgressKey] = Binding<Int>.constant(currentPage)
            state.viewable = nextViewable
            state.currentPage = currentPage
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
        }

        let mountedWide = expectation(for: NSPredicate { _, _ in
            host.sizeThatFits(in: CGSize(width: 400, height: 200)).height >= expectedActiveWideFont.lineHeight + 40
        }, evaluatedWith: nil)
        wait(for: [mountedWide], timeout: 3)

        let firstPage: RichTextViewModel
        weak var droppedPage: RichTextViewModel?
        do {
            let initialModels = viewModel.resolvePageTextModels(for: 0..<3, currentIndex: 0)
            guard initialModels.count == 3 else {
                return XCTFail("Expected 3 initial page models, got \(initialModels.count)")
            }
            let initialRendered = expectation(for: NSPredicate { _, _ in
                initialModels[0].breakpointIndex == 1 &&
                    self.renderedFontPointSize(of: initialModels[0]) == expectedActiveWideSize &&
                    self.renderedFontPointSize(of: initialModels[1]) == expectedInactiveSize &&
                    self.renderedFontPointSize(of: initialModels[2]) == expectedInactiveSize
            }, evaluatedWith: nil)
            wait(for: [initialRendered], timeout: 3)

            let initialVersion0 = initialModels[0].styleVersion
            let initialVersion1 = initialModels[1].styleVersion

            updateProgress(currentPage: 1)

            let advancedRendered = expectation(for: NSPredicate { _, _ in
                initialModels[0].styleVersion > initialVersion0 &&
                    initialModels[1].styleVersion > initialVersion1 &&
                    initialModels[0].breakpointIndex == 0 &&
                    initialModels[1].breakpointIndex == 1 &&
                    self.renderedFontPointSize(of: initialModels[0]) == expectedSeenSize &&
                    self.renderedFontPointSize(of: initialModels[1]) == expectedActiveWideSize &&
                    self.renderedFontPointSize(of: initialModels[2]) == expectedInactiveSize
            }, evaluatedWith: nil)
            wait(for: [advancedRendered], timeout: 3)

            let advancedWideSpacing = expectation(for: NSPredicate { _, _ in
                host.view.setNeedsLayout()
                host.view.layoutIfNeeded()
                return host.sizeThatFits(in: CGSize(width: 400, height: 200)).height >= expectedActiveWideFont.lineHeight + 40
            }, evaluatedWith: nil)
            wait(for: [advancedWideSpacing], timeout: 3)

            let advancedModels = viewModel.resolvePageTextModels(for: 0..<3, currentIndex: 1)
            guard advancedModels.count == 3 else {
                return XCTFail("Expected 3 advanced page models, got \(advancedModels.count)")
            }
            XCTAssertTrue(initialModels[0] === advancedModels[0])
            XCTAssertTrue(initialModels[1] === advancedModels[1])
            XCTAssertTrue(initialModels[2] === advancedModels[2])

            firstPage = initialModels[0]
            droppedPage = initialModels[2]
        }

        XCTAssertNotNil(droppedPage)
        updateProgress(currentPage: 0, viewable: 3)

        let pruned = expectation(for: NSPredicate { _, _ in
            droppedPage == nil
        }, evaluatedWith: nil)
        wait(for: [pruned], timeout: 3)
        XCTAssertNil(droppedPage)

        let shrunkPages = viewModel.resolvePageTextModels(for: 0..<1, currentIndex: 0)
        guard shrunkPages.count == 1 else {
            return XCTFail("Expected 1 shrunk page model, got \(shrunkPages.count)")
        }
        XCTAssertTrue(firstPage === shrunkPages[0])

        viewModel.updateDataBinding(dataBinding: .value("<b>•</b>"))
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        let reboundPages = viewModel.resolvePageTextModels(for: 0..<1, currentIndex: 0)
        guard reboundPages.count == 1 else {
            return XCTFail("Expected 1 rebound page model, got \(reboundPages.count)")
        }
        XCTAssertFalse(firstPage === reboundPages[0])
        XCTAssertEqual(reboundPages[0].boundValue, "<b>•</b>")
    }

    @MainActor
    func test_progress_indicator_hosted_removal_clears_cached_pages_and_refunds_budget() throws {
        let state = HostedProgressState(currentPage: 0, viewable: 1, isMounted: true)
        let screenSize = GlobalScreenSize()
        screenSize.width = 320

        let layoutState = LayoutState()
        layoutState.items[LayoutState.totalItemsKey] = 1
        layoutState.items[LayoutState.viewableItemsKey] = Binding(get: { state.viewable }, set: { state.viewable = $0 })
        layoutState.items[LayoutState.currentProgressKey] = Binding(get: { state.currentPage }, set: { state.currentPage = $0 })

        let budget = BNFPlacementTextBudget(limit: 10)
        let indicator = String(repeating: "a", count: 10)
        let viewModel = ProgressIndicatorViewModel(
            indicator: indicator,
            defaultStyle: nil,
            indicatorStyle: nil,
            activeIndicatorStyle: nil,
            seenIndicatorStyle: nil,
            startPosition: nil,
            accessibilityHidden: nil,
            layoutState: layoutState,
            eventService: nil,
            textBudget: budget
        )
        viewModel.updateDataBinding(dataBinding: .value(indicator))

        let host = UIHostingController(rootView: HostedProgressIndicator(
            state: state,
            viewModel: viewModel,
            screenSize: screenSize
        ))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 120))
        window.rootViewController = host
        window.isHidden = false
        defer {
            window.rootViewController = nil
            window.isHidden = true
        }
        host.view.layoutIfNeeded()

        let mounted = expectation(for: NSPredicate { _, _ in
            host.sizeThatFits(in: CGSize(width: 320, height: 120)).height > 0
        }, evaluatedWith: nil)
        wait(for: [mounted], timeout: 3)

        weak var cachedPage: RichTextViewModel?
        do {
            let pages = viewModel.resolvePageTextModels(for: 0..<1, currentIndex: 0)
            guard pages.count == 1 else {
                return XCTFail("Expected 1 cached page model, got \(pages.count)")
            }
            cachedPage = pages[0]
        }
        XCTAssertNotNil(cachedPage)

        let probe = BNFPlacementTextBudget.Reservation(budget)
        XCTAssertFalse(probe.retainDisplay(length: 2, baseLength: 0))

        state.isMounted = false
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()

        let released = expectation(for: NSPredicate { _, _ in
            cachedPage == nil
        }, evaluatedWith: nil)
        wait(for: [released], timeout: 3)

        XCTAssertNil(cachedPage)
        XCTAssertTrue(probe.retainDisplay(length: 10, baseLength: 0))
        XCTAssertEqual(viewModel.indicator, indicator)
    }

    @MainActor
    func test_progress_indicator_unmount_clears_cached_pages_and_refunds_budget() throws {
        let layoutState = LayoutState()
        layoutState.items[LayoutState.totalItemsKey] = 1
        layoutState.items[LayoutState.viewableItemsKey] = Binding<Int>.constant(1)
        layoutState.items[LayoutState.currentProgressKey] = Binding<Int>.constant(0)
        let budget = BNFPlacementTextBudget(limit: 10)
        let indicator = String(repeating: "a", count: 10)
        let viewModel = ProgressIndicatorViewModel(
            indicator: indicator,
            defaultStyle: nil,
            indicatorStyle: nil,
            activeIndicatorStyle: nil,
            seenIndicatorStyle: nil,
            startPosition: nil,
            accessibilityHidden: nil,
            layoutState: layoutState,
            eventService: nil,
            textBudget: budget
        )
        viewModel.updateDataBinding(dataBinding: .value(indicator))

        weak var cachedPage: RichTextViewModel?
        do {
            let pages = viewModel.resolvePageTextModels(for: 0..<1, currentIndex: 0)
            guard pages.count == 1 else {
                return XCTFail("Expected 1 cached page model, got \(pages.count)")
            }
            cachedPage = pages[0]
        }

        let probe = BNFPlacementTextBudget.Reservation(budget)
        XCTAssertFalse(probe.retainDisplay(length: 2, baseLength: 0))

        viewModel.clearPageModels()
        let drained = expectation(description: "Cleared page released")
        DispatchQueue.main.async { drained.fulfill() }
        wait(for: [drained], timeout: 2)

        XCTAssertNil(cachedPage)
        XCTAssertTrue(probe.retainDisplay(length: 10, baseLength: 0))
    }

    func get_model(model: ProgressIndicatorModel<WhenPredicate>) throws -> ProgressIndicatorViewModel {
        let transformer = LayoutTransformer(layoutPlugin: get_mock_layout_plugin())
        return try transformer.getProgressIndicatorUIModel(model, context: .outer([]))
    }

    private func progressIndicatorComponent(
        startPosition: Int32?,
        layoutState: LayoutState
    ) throws -> ProgressIndicatorComponent {
        let model = ProgressIndicatorViewModel(
            indicator: "%^STATE.IndicatorPosition^%",
            defaultStyle: nil,
            indicatorStyle: nil,
            activeIndicatorStyle: nil,
            seenIndicatorStyle: nil,
            startPosition: startPosition,
            accessibilityHidden: nil,
            layoutState: layoutState,
            eventService: nil
        )
        model.updateDataBinding(dataBinding: .value(model.indicator))

        return try TestPlaceHolder(layout: .progressIndicator(model), layoutState: layoutState)
            .inspect().view(TestPlaceHolder.self)
            .view(EmbeddedComponent.self)
            .vStack()[0]
            .view(LayoutSchemaComponent.self)
            .view(ProgressIndicatorComponent.self)
            .actualView()
    }
}
