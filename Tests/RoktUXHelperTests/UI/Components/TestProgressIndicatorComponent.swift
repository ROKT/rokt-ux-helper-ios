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
