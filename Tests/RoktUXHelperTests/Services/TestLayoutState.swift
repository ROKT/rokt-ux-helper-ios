import Foundation
import XCTest
@testable import RoktUXHelper
import DcuiSchema
import Combine

class TestLayoutState: XCTestCase {

    private var layoutState: LayoutState!
    private var cancellables: Set<AnyCancellable> = []

    override func tearDown() {
        cancellables.removeAll()
        layoutState = nil
        super.tearDown()
    }

    func testReceiveUpdateWhenItemsChange() {
        layoutState = LayoutState()
        let expectation = expectation(description: "Test publisher")
        layoutState.itemsPublisher
            .compactMap { $0["test"] as? Int }
            .sink { value in
                XCTAssertEqual(value, 1)
                expectation.fulfill()
            }
            .store(in: &cancellables)
        layoutState.items["test"] = 1
        wait(for: [expectation], timeout: 1)
    }

    func testSubscriberCanReadItemsWhenItemsChange() {
        layoutState = LayoutState()
        let expectation = expectation(description: "Subscriber reads items")
        layoutState.itemsPublisher
            .compactMap { $0["test"] as? Int }
            .sink { [weak self] value in
                XCTAssertEqual(value, 1)
                XCTAssertEqual(self?.layoutState.items["test"] as? Int, 1)
                expectation.fulfill()
            }
            .store(in: &cancellables)

        layoutState.items["test"] = 1

        wait(for: [expectation], timeout: 1)
    }

    func testBatchUpdatesPublishOnceWhenOutermostBatchEnds() {
        layoutState = LayoutState()
        var published: [[String: Any]] = []
        layoutState.itemsPublisher.dropFirst().sink { published.append($0) }.store(in: &cancellables)

        layoutState.performBatchUpdates {
            layoutState.items["first"] = 1
            layoutState.performBatchUpdates {
                layoutState.items["second"] = 2
                layoutState.publishStateChange()
            }
            XCTAssertTrue(published.isEmpty)
            XCTAssertEqual(layoutState.items["second"] as? Int, 2)
        }

        XCTAssertEqual(published.count, 1)
        XCTAssertEqual(published.last?["first"] as? Int, 1)
        XCTAssertEqual(published.last?["second"] as? Int, 2)
    }

    func testBatchUpdatesPublishOnlyWhenWrittenAndResumeAfterError() {
        layoutState = LayoutState()
        var publishCount = 0
        layoutState.itemsPublisher.dropFirst().sink { _ in publishCount += 1 }.store(in: &cancellables)

        layoutState.performBatchUpdates {}
        XCTAssertEqual(publishCount, 0)

        XCTAssertThrowsError(try layoutState.performBatchUpdates {
            layoutState.items["first"] = 1
            throw LayoutTransformerError.missingData
        })
        XCTAssertEqual(publishCount, 1)

        layoutState.items["second"] = 2
        XCTAssertEqual(publishCount, 2)
    }

    func testUpdateLayoutType() {
        layoutState = LayoutState()
        let expectation = expectation(description: "Test layout type")
        var fulfilled = false
        layoutState.itemsPublisher
            .compactMap { $0[LayoutState.layoutType] as? RoktUXPlacementLayoutCode }
            .sink { layoutType in
                if !fulfilled, layoutType == .overlayLayout {
                    fulfilled = true
                    expectation.fulfill()
                }
            }
            .store(in: &cancellables)
        layoutState.items[LayoutState.layoutType] = RoktUXPlacementLayoutCode.overlayLayout
        wait(for: [expectation], timeout: 1)
        XCTAssertEqual(layoutState.layoutType(), .overlayLayout)
    }

    func testCloseOnComplete() {
        layoutState = LayoutState()

        XCTAssertEqual(layoutState.closeOnComplete(), true)

        layoutState.items[LayoutState.layoutSettingsKey] = LayoutSettings(closeOnComplete: nil, bottomSheetPresentation: nil)
        XCTAssertEqual(layoutState.closeOnComplete(), true)

        layoutState.items[LayoutState.layoutSettingsKey] = LayoutSettings(closeOnComplete: false, bottomSheetPresentation: nil)
        XCTAssertEqual(layoutState.closeOnComplete(), false)

        layoutState.items[LayoutState.layoutSettingsKey] = LayoutSettings(closeOnComplete: true, bottomSheetPresentation: nil)
        XCTAssertEqual(layoutState.closeOnComplete(), true)
    }

    func testGlobalBreakpointIndex() {
        layoutState = LayoutState()
        layoutState.items[LayoutState.breakPointsSharedKey] = ["0": Float(100.0), "1": Float(200.0), "2": Float(300.0)]
        XCTAssertEqual(layoutState.getGlobalBreakpointIndex(50.0), 0)
        XCTAssertEqual(layoutState.getGlobalBreakpointIndex(150.0), 1)
        XCTAssertEqual(layoutState.getGlobalBreakpointIndex(200.0), 2)
        XCTAssertEqual(layoutState.getGlobalBreakpointIndex(250.0), 2)
        XCTAssertEqual(layoutState.getGlobalBreakpointIndex(350.0), 3)
        XCTAssertEqual(layoutState.getGlobalBreakpointIndex(450.0), 3)

        // Updating breakpoints refreshes the cached thresholds, and removing them resets to 0.
        layoutState.items[LayoutState.breakPointsSharedKey] = ["sm": Float(120.0), "lg": Float(400.0)]
        XCTAssertEqual(layoutState.getGlobalBreakpointIndex(150.0), 1)
        XCTAssertEqual(layoutState.getGlobalBreakpointIndex(450.0), 2)

        layoutState.items.removeValue(forKey: LayoutState.breakPointsSharedKey)
        XCTAssertEqual(layoutState.getGlobalBreakpointIndex(150.0), 0)
    }

    func testGlobalBreakpointIndexUsesAllThresholds() {
        layoutState = LayoutState()
        var breakpoints = BreakPoint(uniqueKeysWithValues: (0..<64).map { ("bp_\($0)", Float(100)) })
        breakpoints["wide"] = 200
        layoutState.items[LayoutState.breakPointsSharedKey] = breakpoints

        XCTAssertEqual(layoutState.getGlobalBreakpointIndex(100), 64)
        XCTAssertEqual(layoutState.getGlobalBreakpointIndex(199), 64)
        XCTAssertEqual(layoutState.getGlobalBreakpointIndex(200), 65)
        XCTAssertEqual(layoutState.getGlobalBreakpointIndex(250), 65)
    }

    func testBottomSheetPresentationIsNilWithoutSettings() {
        layoutState = LayoutState()
        XCTAssertNil(layoutState.bottomSheetPresentation())
    }

    // Every layout published before schema 2.10 decodes with the field absent, and absent has to
    // keep meaning the platform's own sheet.
    func testBottomSheetPresentationIsNilWhenSettingsOmitTheField() {
        layoutState = LayoutState()
        layoutState.items[LayoutState.layoutSettingsKey] = LayoutSettings(closeOnComplete: true,
                                                                          bottomSheetPresentation: nil)
        XCTAssertNil(layoutState.bottomSheetPresentation())
    }

    func testBottomSheetPresentationReadsFullBleed() {
        layoutState = LayoutState()
        layoutState.items[LayoutState.layoutSettingsKey] = LayoutSettings(closeOnComplete: nil,
                                                                          bottomSheetPresentation: .fullBleed)
        XCTAssertEqual(layoutState.bottomSheetPresentation(), .fullBleed)
    }

    func testBottomSheetPresentationReadsPlatformDefault() {
        layoutState = LayoutState()
        layoutState.items[LayoutState.layoutSettingsKey] = LayoutSettings(closeOnComplete: nil,
                                                                          bottomSheetPresentation: .platformDefault)
        XCTAssertEqual(layoutState.bottomSheetPresentation(), .platformDefault)
    }

    func testLayoutSettingsDecodeFullBleedFromWireFormat() throws {
        let json = Data(#"{"closeOnComplete":true,"bottomSheetPresentation":"full-bleed"}"#.utf8)
        let settings = try JSONDecoder().decode(LayoutSettings.self, from: json)
        XCTAssertEqual(settings.bottomSheetPresentation, .fullBleed)
    }

    func testLayoutSettingsDecodeWithoutPresentationField() throws {
        let json = Data(#"{"closeOnComplete":true}"#.utf8)
        let settings = try JSONDecoder().decode(LayoutSettings.self, from: json)
        XCTAssertNil(settings.bottomSheetPresentation)
    }
}
