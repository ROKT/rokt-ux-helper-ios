import XCTest
import SwiftUI
@testable import RoktUXHelper
import DcuiSchema

@available(iOS 15, *)
final class TestWhenViewModel: XCTestCase {

    func get_when_view_model(children: [LayoutSchemaViewModel]? = [],
                             predicates: [WhenPredicate]? = [],
                             transition: WhenTransition? = nil,
                             copy: [String: String] = [String: String](),
                             breakPoint: BreakPoint? = nil,
                             layoutState: LayoutState = LayoutState(),
                             catalogItem: CatalogItem? = nil) -> WhenViewModel {
        if let catalogItem = catalogItem {
            layoutState.items[LayoutState.activeCatalogItemKey] = catalogItem
        }
        return WhenViewModel(children: children,
                             predicates: predicates,
                             transition: transition,
                             offers: [get_slot_offer(copy: copy, catalogItems: catalogItem.map { [$0] })],
                             globalBreakPoints: breakPoint,
                             layoutState: layoutState)
    }

    func test_should_apply_progression_is_valid() {
        // Arrange
        let predicate = WhenPredicate.progression(
            ProgressionPredicate(condition: .is, value: "0")
        )
        let whenVM = get_when_view_model(predicates: [predicate])
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        // Assert
        XCTAssertTrue(shouldApply)
    }

    func test_should_apply_progression_is_invalid() {
        // Arrange
        let predicate = WhenPredicate.progression(
            ProgressionPredicate(condition: .is, value: "1")
        )
        let whenVM = get_when_view_model(predicates: [predicate])
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        // Assert
        XCTAssertFalse(shouldApply)
    }

    func test_should_apply_progression_is_not_valid() {
        // Arrange
        let predicate = WhenPredicate.progression(
            ProgressionPredicate(condition: .isNot, value: "1")
        )
        let whenVM = get_when_view_model(predicates: [predicate])
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        // Assert
        XCTAssertTrue(shouldApply)
    }

    func test_should_apply_progression_is_not_invalid() {
        // Arrange
        let predicate = WhenPredicate.progression(
            ProgressionPredicate(condition: .isNot, value: "1")
        )
        let whenVM = get_when_view_model(predicates: [predicate])
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate(currentProgress: 1))

        // Assert
        XCTAssertFalse(shouldApply)
    }

    func test_should_apply_progression_above_valid() {
        // Arrange
        let predicate = WhenPredicate.progression(
            ProgressionPredicate(condition: .isAbove, value: "0")
        )
        let whenVM = get_when_view_model(predicates: [predicate])
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate(currentProgress: 1))

        // Assert
        XCTAssertTrue(shouldApply)
    }

    func test_should_apply_progression_above_invalid() {
        // Arrange
        let predicate = WhenPredicate.progression(
            ProgressionPredicate(condition: .isAbove, value: "1")
        )
        let whenVM = get_when_view_model(predicates: [predicate])
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        // Assert
        XCTAssertFalse(shouldApply)
    }

    func test_should_apply_progression_below_valid() {
        // Arrange
        let predicate = WhenPredicate.progression(
            ProgressionPredicate(condition: .isBelow, value: "1")
        )
        let whenVM = get_when_view_model(predicates: [predicate])
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        // Assert
        XCTAssertTrue(shouldApply)
    }

    func test_should_apply_progression_below_invalid() {
        // Arrange
        let predicate = WhenPredicate.progression(
            ProgressionPredicate(condition: .isBelow, value: "2")
        )
        let whenVM = get_when_view_model(predicates: [predicate])
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate(currentProgress: 3, totalOffers: 3))

        // Assert
        XCTAssertFalse(shouldApply)
    }

    func test_should_apply_progression_negative_is_valid() {
        // Arrange
        let predicate = WhenPredicate.progression(
            ProgressionPredicate(condition: .is, value: "-1")
        )
        let layoutState = LayoutState()
        layoutState.items[LayoutState.totalItemsKey] = 3
        let whenVM = get_when_view_model(predicates: [predicate], layoutState: layoutState)
        // Act - totalOffers: 3, currentProgress: 2, expecting progression "-1" to match position 2 (3 + (-1) = 2)
        let shouldApply = whenVM.shouldApply(get_mock_uistate(currentProgress: 2, totalOffers: 3))

        // Assert
        XCTAssertTrue(shouldApply)
    }

    func test_should_apply_progression_negative_is_invalid() {
        // Arrange
        let predicate = WhenPredicate.progression(
            ProgressionPredicate(condition: .is, value: "-1")
        )
        let layoutState = LayoutState()
        layoutState.items[LayoutState.totalItemsKey] = 3
        let whenVM = get_when_view_model(predicates: [predicate], layoutState: layoutState)
        // Act - totalOffers: 3, currentProgress: 1, expecting progression "-1" to match position 2 (3 + (-1) = 2), but current is 1
        let shouldApply = whenVM.shouldApply(get_mock_uistate(currentProgress: 1, totalOffers: 3))

        // Assert
        XCTAssertFalse(shouldApply)
    }

    func test_should_apply_progression_negative_above_valid() {
        // Arrange
        let predicate = WhenPredicate.progression(
            ProgressionPredicate(condition: .isAbove, value: "-2")
        )
        let layoutState = LayoutState()
        layoutState.items[LayoutState.totalItemsKey] = 4
        let whenVM = get_when_view_model(predicates: [predicate], layoutState: layoutState)
        // Act - totalOffers: 4, progression "-2" equals 2 (4 + (-2) = 2), currentProgress: 3 should be above 2
        let shouldApply = whenVM.shouldApply(get_mock_uistate(currentProgress: 3, totalOffers: 4))

        // Assert
        XCTAssertTrue(shouldApply)
    }

    func test_should_apply_progression_negative_below_valid() {
        // Arrange
        let predicate = WhenPredicate.progression(
            ProgressionPredicate(condition: .isBelow, value: "-1")
        )
        let layoutState = LayoutState()
        layoutState.items[LayoutState.totalItemsKey] = 5
        let whenVM = get_when_view_model(predicates: [predicate], layoutState: layoutState)
        // Act - totalOffers: 5, progression "-1" equals 4 (5 + (-1) = 4), currentProgress: 3 should be below 4
        let shouldApply = whenVM.shouldApply(get_mock_uistate(currentProgress: 3, totalOffers: 5))

        // Assert
        XCTAssertTrue(shouldApply)
    }

    // MARK: position

    func test_should_apply_position_is_valid() {
        // Arrange
        let predicate = WhenPredicate.position(
            PositionPredicate(condition: .is, value: "0")
        )
        let whenVM = get_when_view_model(predicates: [predicate])
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate(position: 0))

        // Assert
        XCTAssertTrue(shouldApply)
    }

    func test_should_apply_position_negative_is_valid() {
        // Arrange
        let predicate = WhenPredicate.position(
            PositionPredicate(condition: .is, value: "-1")
        )
        let whenVM = get_when_view_model(predicates: [predicate])
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate(totalOffers: 2, position: 1))

        // Assert
        XCTAssertTrue(shouldApply)
    }

    func test_should_apply_position_is_invalid() {
        // Arrange
        let predicate = WhenPredicate.position(
            PositionPredicate(condition: .is, value: "1")
        )
        let whenVM = get_when_view_model(predicates: [predicate])
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate(position: 0))

        // Assert
        XCTAssertFalse(shouldApply)
    }

    func test_should_apply_position_negative_is_invalid() {
        // Arrange
        let predicate = WhenPredicate.position(
            PositionPredicate(condition: .is, value: "-1")
        )
        let whenVM = get_when_view_model(predicates: [predicate])
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate(totalOffers: 2, position: 0))

        // Assert
        XCTAssertFalse(shouldApply)
    }

    func test_should_apply_empty_position_false() {
        // Arrange
        let predicate = WhenPredicate.position(
            PositionPredicate(condition: .is, value: "0")
        )
        let whenVM = get_when_view_model(predicates: [predicate])
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate(position: nil))

        // Assert
        XCTAssertFalse(shouldApply)
    }

    func test_should_apply_position_is_not_valid() {
        // Arrange
        let predicate = WhenPredicate.position(
            PositionPredicate(condition: .isNot, value: "1")
        )
        let whenVM = get_when_view_model(predicates: [predicate])
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate(position: 0))

        // Assert
        XCTAssertTrue(shouldApply)
    }

    func test_should_apply_position_is_not_invalid() {
        // Arrange
        let predicate = WhenPredicate.position(
            PositionPredicate(condition: .isNot, value: "1")
        )
        let whenVM = get_when_view_model(predicates: [predicate])
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate(position: 1))
        // Assert
        XCTAssertFalse(shouldApply)
    }

    func test_should_apply_position_above_valid() {
        // Arrange
        let predicate = WhenPredicate.position(
            PositionPredicate(condition: .isAbove, value: "0")
        )
        let whenVM = get_when_view_model(predicates: [predicate])
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate(position: 1))

        // Assert
        XCTAssertTrue(shouldApply)
    }

    func test_should_apply_position_above_invalid() {
        // Arrange
        let predicate = WhenPredicate.position(
            PositionPredicate(condition: .isAbove, value: "1")
        )
        let whenVM = get_when_view_model(predicates: [predicate])
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate(position: 1))

        // Assert
        XCTAssertFalse(shouldApply)
    }

    func test_should_apply_position_below_valid() {
        // Arrange
        let predicate = WhenPredicate.position(
            PositionPredicate(condition: .isBelow, value: "1")
        )
        let whenVM = get_when_view_model(predicates: [predicate])
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate(position: 0))

        // Assert
        XCTAssertTrue(shouldApply)
    }

    func test_should_apply_position_below_invalid() {
        // Arrange
        let predicate = WhenPredicate.position(
            PositionPredicate(condition: .isBelow, value: "2")
        )
        let whenVM = get_when_view_model(predicates: [predicate])
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate(totalOffers: 3, position: 3))

        // Assert
        XCTAssertFalse(shouldApply)
    }

    // MARK: Breakpoint

    func test_should_apply_breakpoint_is_valid() {
        // Arrange
        let predicate = WhenPredicate.breakpoint(
            BreakpointPredicate(condition: .is, value: "mobile")
        )
        let whenVM = get_when_view_model(predicates: [predicate], breakPoint: get_shared_data_with_breakpoints())
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate(width: 1))

        // Assert
        XCTAssertTrue(shouldApply)
    }

    func test_should_apply_breakpoint_is_invalid() {
        // Arrange
        let predicate = WhenPredicate.breakpoint(
            BreakpointPredicate(condition: .is, value: "mobile")
        )
        let whenVM = get_when_view_model(predicates: [predicate], breakPoint: get_shared_data_with_breakpoints())
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate(width: 501))

        // Assert
        XCTAssertFalse(shouldApply)
    }

    func test_should_apply_breakpoint_is_not_valid() {
        // Arrange
        let predicate = WhenPredicate.breakpoint(
            BreakpointPredicate(condition: .isNot, value: "mobile")
        )
        let whenVM = get_when_view_model(predicates: [predicate], breakPoint: get_shared_data_with_breakpoints())
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate(width: 501))

        // Assert
        XCTAssertTrue(shouldApply)
    }

    func test_should_apply_breakpoint_is_not_invalid() {
        // Arrange
        let predicate = WhenPredicate.breakpoint(
            BreakpointPredicate(condition: .isNot, value: "mobile")
        )
        let whenVM = get_when_view_model(predicates: [predicate], breakPoint: get_shared_data_with_breakpoints())
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate(width: 1))

        // Assert
        XCTAssertFalse(shouldApply)
    }

    func test_should_apply_breakpoint_is_below_valid() {
        // Arrange
        let predicate = WhenPredicate.breakpoint(
            BreakpointPredicate(condition: .isBelow, value: "tablet")
        )
        let whenVM = get_when_view_model(predicates: [predicate], breakPoint: get_shared_data_with_breakpoints())
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate(width: 200))

        // Assert
        XCTAssertTrue(shouldApply)
    }

    func test_should_apply_breakpoint_is_below_invalid() {
        // Arrange
        let predicate = WhenPredicate.breakpoint(
            BreakpointPredicate(condition: .isBelow, value: "tablet")
        )
        let whenVM = get_when_view_model(predicates: [predicate], breakPoint: get_shared_data_with_breakpoints())
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate(width: 600))

        // Assert
        XCTAssertFalse(shouldApply)
    }

    func test_should_apply_breakpoint_is_above_valid() {
        // Arrange
        let predicate = WhenPredicate.breakpoint(
            BreakpointPredicate(condition: .isAbove, value: "tablet")
        )
        let whenVM = get_when_view_model(predicates: [predicate], breakPoint: get_shared_data_with_breakpoints())
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate(width: 1000))

        // Assert
        XCTAssertTrue(shouldApply)
    }

    func test_should_apply_breakpoint_is_above_invalid() {
        // Arrange
        let predicate = WhenPredicate.breakpoint(
            BreakpointPredicate(condition: .isAbove, value: "tablet")
        )
        let whenVM = get_when_view_model(predicates: [predicate], breakPoint: get_shared_data_with_breakpoints())
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate(width: 400))

        // Assert
        XCTAssertFalse(shouldApply)
    }

    // MARK: - Dark Mode

    func test_shouldNOTApply_whenConditionEqualsIsAndValueEqualsTrue_andDarkModeIsFalse_shouldNotApply() {
        let predicate = WhenPredicate.darkMode(DarkModePredicate(condition: .is, value: true))
        let whenVM = get_when_view_model(predicates: [predicate])

        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        XCTAssertFalse(shouldApply)
    }

    func test_shouldApply_whenConditionEqualsIsAndValueEqualsFalse_andDarkModeIsFalse_shouldNotApply() {
        let predicate = WhenPredicate.darkMode(DarkModePredicate(condition: .is, value: false))
        let whenVM = get_when_view_model(predicates: [predicate])

        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        XCTAssertTrue(shouldApply)
    }

    func test_shouldApply_whenConditionEqualsIsNotAndValueEqualsTrue_andDarkModeIsFalse_shouldApply() {
        let predicate = WhenPredicate.darkMode(DarkModePredicate(condition: .isNot, value: true))
        let whenVM = get_when_view_model(predicates: [predicate])

        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        XCTAssertTrue(shouldApply)
    }

    func test_shouldNotApply_whenConditionEqualsIsNotAndValueEqualsFalse_andDarkModeIsFalse_shouldNotApply() {
        let predicate = WhenPredicate.darkMode(DarkModePredicate(condition: .isNot, value: false))
        let whenVM = get_when_view_model(predicates: [predicate])

        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        XCTAssertFalse(shouldApply)
    }

    // MARK: - StaticBoolean

    func test_shouldNotApply_whenConditionEqualsIsTrue_valueEqualsFalse() {
        let predicate = WhenPredicate.staticBoolean(StaticBooleanPredicate(condition: .isTrue, value: false))
        let whenVM = get_when_view_model(predicates: [predicate])

        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        XCTAssertFalse(shouldApply)
    }

    func test_shouldApply_whenConditionEqualsIsTrue_valueEqualsTrue() {
        let predicate = WhenPredicate.staticBoolean(StaticBooleanPredicate(condition: .isTrue, value: true))
        let whenVM = get_when_view_model(predicates: [predicate])

        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        XCTAssertTrue(shouldApply)
    }

    func test_shouldNotApply_whenConditionEqualsIsFalse_valueEqualsTrue() {
        let predicate = WhenPredicate.staticBoolean(StaticBooleanPredicate(condition: .isFalse, value: true))
        let whenVM = get_when_view_model(predicates: [predicate])

        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        XCTAssertFalse(shouldApply)
    }

    func test_shouldApply_whenConditionEqualsIsFalse_valueEqualsFalse() {
        let predicate = WhenPredicate.staticBoolean(StaticBooleanPredicate(condition: .isFalse, value: false))
        let whenVM = get_when_view_model(predicates: [predicate])

        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        XCTAssertTrue(shouldApply)
    }

    // MARK: - CreativeCopy

    func test_shouldApply_whenCreativeCopy_exists() {
        let predicate = WhenPredicate.creativeCopy(CreativeCopyPredicate(condition: .exists, value: "creative.title"))
        let whenVM = get_when_view_model(predicates: [predicate],
                                         copy: [ "creative.title": "Awesome offer"])

        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        XCTAssertTrue(shouldApply)
    }

    func test_shouldNotApply_whenCreativeCopy_notExists() {
        let predicate = WhenPredicate.creativeCopy(CreativeCopyPredicate(condition: .exists, value: "creative.title"))
        let whenVM = get_when_view_model(predicates: [predicate])

        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        XCTAssertFalse(shouldApply)
    }

    func test_shouldNotApply_whenCreativeCopy_notExists_differentValue() {
        let predicate = WhenPredicate.creativeCopy(CreativeCopyPredicate(condition: .exists, value: "creative.title"))
        let whenVM = get_when_view_model(predicates: [predicate], copy: ["creative.copy": "Awesome offer"])

        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        XCTAssertFalse(shouldApply)
    }

    func test_shouldNotApply_whenCreativeCopy_notExists_emptyValue() {
        let predicate = WhenPredicate.creativeCopy(CreativeCopyPredicate(condition: .exists, value: "creative.title"))
        let whenVM = get_when_view_model(predicates: [predicate], copy: ["creative.title": ""])

        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        XCTAssertFalse(shouldApply)
    }

    func test_shouldNotApply_whenCreativeCopy_multiple() {
        let predicate1 = WhenPredicate.creativeCopy(CreativeCopyPredicate(condition: .exists, value: "creative.title"))
        let predicate2 = WhenPredicate.creativeCopy(CreativeCopyPredicate(condition: .exists, value: "creative.copy"))
        let whenVM = get_when_view_model(predicates: [predicate1, predicate2], copy: ["creative.title": "Awesome offer"])

        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        XCTAssertFalse(shouldApply)
    }

    func test_shouldApply_whenCreativeCopy_multiple() {
        let predicate1 = WhenPredicate.creativeCopy(CreativeCopyPredicate(condition: .exists, value: "creative.title"))
        let predicate2 = WhenPredicate.creativeCopy(CreativeCopyPredicate(condition: .exists, value: "creative.copy"))
        let whenVM = get_when_view_model(
            predicates: [predicate1, predicate2],
            copy: ["creative.title": "Awesome offer", "creative.copy": "For you"]
        )

        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        XCTAssertTrue(shouldApply)
    }

    // MARK: - CreativeCopy with CatalogCopy Fallback

    func test_shouldApply_whenCatalogCopy_exists_creativeNotExists() {
        // When creative copy doesn't have the key but catalog copy does
        let layoutState = LayoutState()
        let catalogItem = CatalogItem.mock(catalogItemId: "item1", images: nil)
        let predicate = WhenPredicate.creativeCopy(CreativeCopyPredicate(condition: .exists, value: "key1"))
        let whenVM = get_when_view_model(predicates: [predicate], layoutState: layoutState, catalogItem: catalogItem)

        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        XCTAssertTrue(shouldApply, "Should apply when catalog copy contains the key even if creative copy doesn't")
    }

    func test_shouldApply_whenCreativeCopy_exists_catalogNotExists() {
        // When creative copy has the key but catalog copy doesn't
        var catalogItem = CatalogItem.mock(catalogItemId: "item1", images: nil)
        catalogItem = CatalogItem(
            images: catalogItem.images,
            catalogItemId: catalogItem.catalogItemId,
            cartItemId: catalogItem.cartItemId,
            instanceGuid: catalogItem.instanceGuid,
            title: catalogItem.title,
            description: catalogItem.description,
            price: catalogItem.price,
            priceFormatted: catalogItem.priceFormatted,
            originalPrice: catalogItem.originalPrice,
            originalPriceFormatted: catalogItem.originalPriceFormatted,
            currency: catalogItem.currency,
            signalType: catalogItem.signalType,
            url: catalogItem.url,
            minItemCount: catalogItem.minItemCount,
            maxItemCount: catalogItem.maxItemCount,
            preSelectedQuantity: catalogItem.preSelectedQuantity,
            providerData: catalogItem.providerData,
            urlBehavior: catalogItem.urlBehavior,
            positiveResponseText: catalogItem.positiveResponseText,
            negativeResponseText: catalogItem.negativeResponseText,
            addOns: catalogItem.addOns,
            copy: [:], // Empty catalog copy
            inventoryStatus: nil,
            linkedProductId: catalogItem.linkedProductId,
            token: catalogItem.token
        )

        let predicate = WhenPredicate.creativeCopy(CreativeCopyPredicate(condition: .exists, value: "creative.title"))
        let whenVM = get_when_view_model(
            predicates: [predicate],
            copy: ["creative.title": "Awesome offer"],
            catalogItem: catalogItem
        )

        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        XCTAssertTrue(shouldApply, "Should apply when creative copy contains the key even if catalog copy doesn't")
    }

    func test_shouldApply_whenBoth_creativeCopy_and_catalogCopy_exist() {
        // When both creative and catalog copy have the key
        let layoutState = LayoutState()
        let catalogItem = CatalogItem.mock(catalogItemId: "item1", images: nil)
        let predicate = WhenPredicate.creativeCopy(CreativeCopyPredicate(condition: .exists, value: "key1"))
        let whenVM = get_when_view_model(
            predicates: [predicate],
            copy: ["key1": "creative value"],
            layoutState: layoutState,
            catalogItem: catalogItem
        )

        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        XCTAssertTrue(shouldApply, "Should apply when both creative and catalog copy contain the key")
    }

    func test_shouldNotApply_whenNeither_creativeCopy_nor_catalogCopy_exist() {
        // When neither creative nor catalog copy have the key
        var catalogItem = CatalogItem.mock(catalogItemId: "item1", images: nil)
        catalogItem = CatalogItem(
            images: catalogItem.images,
            catalogItemId: catalogItem.catalogItemId,
            cartItemId: catalogItem.cartItemId,
            instanceGuid: catalogItem.instanceGuid,
            title: catalogItem.title,
            description: catalogItem.description,
            price: catalogItem.price,
            priceFormatted: catalogItem.priceFormatted,
            originalPrice: catalogItem.originalPrice,
            originalPriceFormatted: catalogItem.originalPriceFormatted,
            currency: catalogItem.currency,
            signalType: catalogItem.signalType,
            url: catalogItem.url,
            minItemCount: catalogItem.minItemCount,
            maxItemCount: catalogItem.maxItemCount,
            preSelectedQuantity: catalogItem.preSelectedQuantity,
            providerData: catalogItem.providerData,
            urlBehavior: catalogItem.urlBehavior,
            positiveResponseText: catalogItem.positiveResponseText,
            negativeResponseText: catalogItem.negativeResponseText,
            addOns: catalogItem.addOns,
            copy: [:], // Empty catalog copy
            inventoryStatus: nil,
            linkedProductId: catalogItem.linkedProductId,
            token: catalogItem.token
        )

        let predicate = WhenPredicate.creativeCopy(CreativeCopyPredicate(condition: .exists, value: "nonexistent.key"))
        let whenVM = get_when_view_model(
            predicates: [predicate],
            copy: [:], // Empty creative copy
            catalogItem: catalogItem
        )

        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        XCTAssertFalse(shouldApply, "Should not apply when neither creative nor catalog copy contain the key")
    }

    func test_shouldApply_whenCatalogCopy_exists_withEmptyString_shouldNotApply() {
        // When catalog copy has the key but with empty value
        var catalogItem = CatalogItem.mock(catalogItemId: "item1", images: nil)
        catalogItem = CatalogItem(
            images: catalogItem.images,
            catalogItemId: catalogItem.catalogItemId,
            cartItemId: catalogItem.cartItemId,
            instanceGuid: catalogItem.instanceGuid,
            title: catalogItem.title,
            description: catalogItem.description,
            price: catalogItem.price,
            priceFormatted: catalogItem.priceFormatted,
            originalPrice: catalogItem.originalPrice,
            originalPriceFormatted: catalogItem.originalPriceFormatted,
            currency: catalogItem.currency,
            signalType: catalogItem.signalType,
            url: catalogItem.url,
            minItemCount: catalogItem.minItemCount,
            maxItemCount: catalogItem.maxItemCount,
            preSelectedQuantity: catalogItem.preSelectedQuantity,
            providerData: catalogItem.providerData,
            urlBehavior: catalogItem.urlBehavior,
            positiveResponseText: catalogItem.positiveResponseText,
            negativeResponseText: catalogItem.negativeResponseText,
            addOns: catalogItem.addOns,
            copy: ["key1": ""], // Empty string value
            inventoryStatus: nil,
            linkedProductId: catalogItem.linkedProductId,
            token: catalogItem.token
        )

        let predicate = WhenPredicate.creativeCopy(CreativeCopyPredicate(condition: .exists, value: "key1"))
        let whenVM = get_when_view_model(
            predicates: [predicate],
            copy: [:],
            catalogItem: catalogItem
        )

        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        XCTAssertFalse(shouldApply, "Should not apply when catalog copy value is empty string")
    }

    // MARK: - CreativeCopy notExists with CatalogCopy

    func test_shouldApply_whenCreativeCopy_notExists_catalogCopy_notExists() {
        // When neither creative nor catalog copy have the key
        var catalogItem = CatalogItem.mock(catalogItemId: "item1", images: nil)
        catalogItem = CatalogItem(
            images: catalogItem.images,
            catalogItemId: catalogItem.catalogItemId,
            cartItemId: catalogItem.cartItemId,
            instanceGuid: catalogItem.instanceGuid,
            title: catalogItem.title,
            description: catalogItem.description,
            price: catalogItem.price,
            priceFormatted: catalogItem.priceFormatted,
            originalPrice: catalogItem.originalPrice,
            originalPriceFormatted: catalogItem.originalPriceFormatted,
            currency: catalogItem.currency,
            signalType: catalogItem.signalType,
            url: catalogItem.url,
            minItemCount: catalogItem.minItemCount,
            maxItemCount: catalogItem.maxItemCount,
            preSelectedQuantity: catalogItem.preSelectedQuantity,
            providerData: catalogItem.providerData,
            urlBehavior: catalogItem.urlBehavior,
            positiveResponseText: catalogItem.positiveResponseText,
            negativeResponseText: catalogItem.negativeResponseText,
            addOns: catalogItem.addOns,
            copy: [:], // Empty catalog copy
            inventoryStatus: nil,
            linkedProductId: catalogItem.linkedProductId,
            token: catalogItem.token
        )

        let predicate = WhenPredicate.creativeCopy(CreativeCopyPredicate(condition: .notExists, value: "nonexistent.key"))
        let whenVM = get_when_view_model(
            predicates: [predicate],
            copy: [:],
            catalogItem: catalogItem
        )

        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        XCTAssertTrue(shouldApply, "Should apply when key doesn't exist in both creative and catalog copy")
    }

    func test_shouldNotApply_whenCreativeCopy_exists_notExists_condition() {
        // When creative copy has the key but condition is notExists
        var catalogItem = CatalogItem.mock(catalogItemId: "item1", images: nil)
        catalogItem = CatalogItem(
            images: catalogItem.images,
            catalogItemId: catalogItem.catalogItemId,
            cartItemId: catalogItem.cartItemId,
            instanceGuid: catalogItem.instanceGuid,
            title: catalogItem.title,
            description: catalogItem.description,
            price: catalogItem.price,
            priceFormatted: catalogItem.priceFormatted,
            originalPrice: catalogItem.originalPrice,
            originalPriceFormatted: catalogItem.originalPriceFormatted,
            currency: catalogItem.currency,
            signalType: catalogItem.signalType,
            url: catalogItem.url,
            minItemCount: catalogItem.minItemCount,
            maxItemCount: catalogItem.maxItemCount,
            preSelectedQuantity: catalogItem.preSelectedQuantity,
            providerData: catalogItem.providerData,
            urlBehavior: catalogItem.urlBehavior,
            positiveResponseText: catalogItem.positiveResponseText,
            negativeResponseText: catalogItem.negativeResponseText,
            addOns: catalogItem.addOns,
            copy: [:], // Empty catalog copy
            inventoryStatus: nil,
            linkedProductId: catalogItem.linkedProductId,
            token: catalogItem.token
        )

        let predicate = WhenPredicate.creativeCopy(CreativeCopyPredicate(condition: .notExists, value: "creative.title"))
        let whenVM = get_when_view_model(
            predicates: [predicate],
            copy: ["creative.title": "Awesome offer"],
            catalogItem: catalogItem
        )

        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        XCTAssertFalse(shouldApply, "Should not apply when creative copy contains the key with notExists condition")
    }

    func test_shouldNotApply_whenCatalogCopy_exists_notExists_condition() {
        // When catalog copy has the key but condition is notExists
        let layoutState = LayoutState()
        let catalogItem = CatalogItem.mock(catalogItemId: "item1", images: nil)
        let predicate = WhenPredicate.creativeCopy(CreativeCopyPredicate(condition: .notExists, value: "key1"))
        let whenVM = get_when_view_model(
            predicates: [predicate],
            copy: [:],
            layoutState: layoutState,
            catalogItem: catalogItem
        )

        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        XCTAssertFalse(shouldApply, "Should not apply when catalog copy contains the key with notExists condition")
    }

    func test_shouldNotApply_whenBoth_exist_notExists_condition() {
        // When both creative and catalog copy have the key but condition is notExists
        let layoutState = LayoutState()
        let catalogItem = CatalogItem.mock(catalogItemId: "item1", images: nil)
        let predicate = WhenPredicate.creativeCopy(CreativeCopyPredicate(condition: .notExists, value: "key1"))
        let whenVM = get_when_view_model(
            predicates: [predicate],
            copy: ["key1": "creative value"],
            layoutState: layoutState,
            catalogItem: catalogItem
        )

        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        XCTAssertFalse(
            shouldApply,
            "Should not apply when both creative and catalog copy contain the key with notExists condition"
        )
    }

    // MARK: - StaticString

    func test_shouldApply_whenConditionEqualsIs_inputEqualsTest_valueEqualsTest() {
        let predicate = WhenPredicate.staticString(StaticStringPredicate(input: "test", condition: .is, value: "test"))
        let whenVM = get_when_view_model(predicates: [predicate])

        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        XCTAssertTrue(shouldApply)
    }

    func test_shouldNotApply_whenConditionEqualsIs_inputEqualsTest_valueEqualsNotTest() {
        let predicate = WhenPredicate.staticString(StaticStringPredicate(input: "test", condition: .is, value: "nottest"))
        let whenVM = get_when_view_model(predicates: [predicate])

        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        XCTAssertFalse(shouldApply)
    }

    func test_shouldApply_whenConditionEqualsIsNot_inputEqualsTest_valueEqualsNotTest() {
        let predicate = WhenPredicate.staticString(StaticStringPredicate(input: "test", condition: .isNot, value: "nottest"))
        let whenVM = get_when_view_model(predicates: [predicate])

        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        XCTAssertTrue(shouldApply)
    }

    func test_shouldNotApply_whenConditionEqualsIsNot_inputEqualsTest_valueEqualsTest() {
        let predicate = WhenPredicate.staticString(StaticStringPredicate(input: "test", condition: .isNot, value: "test"))
        let whenVM = get_when_view_model(predicates: [predicate])

        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        XCTAssertFalse(shouldApply)
    }

    // MARK: - CustomState

    func test_shouldNotApply_customStateMapNil() {
        let predicate = WhenPredicate.customState(CustomStatePredicate(
            key: "state", condition: .is, value: 1
        ))
        let whenVM = get_when_view_model(predicates: [predicate])

        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        XCTAssertFalse(shouldApply)
    }

    func test_shouldNotApply_whenConditionEqualsIsNot_customStateMapNil() {
        let predicate = WhenPredicate.customState(CustomStatePredicate(
            key: "state", condition: .isNot, value: 1
        ))
        let whenVM = get_when_view_model(predicates: [predicate])

        let shouldApply = whenVM.shouldApply(get_mock_uistate())

        XCTAssertTrue(shouldApply)
    }

    func test_shouldNotApply_customStateMapInvalidKey() {
        let predicate = WhenPredicate.customState(CustomStatePredicate(
            key: "state", condition: .is, value: 1
        ))
        let whenVM = get_when_view_model(predicates: [predicate])

        let customStateId = CustomStateIdentifiable(position: nil, key: "otherState")
        let customStateMap = RoktUXCustomStateMap(uniqueKeysWithValues: [(key: customStateId,
                                                                          value: 1)])
        let shouldApply = whenVM.shouldApply(get_mock_uistate(globalCustomStateMap: customStateMap))

        XCTAssertFalse(shouldApply)
    }

    func test_shouldApply_whenConditionEqualsIs_valueEqualsCustomState() {
        let predicate = WhenPredicate.customState(CustomStatePredicate(
            key: "state", condition: .is, value: 1
        ))
        let whenVM = get_when_view_model(predicates: [predicate])
        let customStateId = CustomStateIdentifiable(position: nil, key: "state")
        let customStateMap = RoktUXCustomStateMap(uniqueKeysWithValues: [(key: customStateId,
                                                                          value: 1)])
        let shouldApply = whenVM.shouldApply(get_mock_uistate(globalCustomStateMap: customStateMap))

        XCTAssertTrue(shouldApply)
    }

    func test_shouldNotApply_whenConditionEqualsIs_valueNotEqualsCustomState() {
        let predicate = WhenPredicate.customState(CustomStatePredicate(
            key: "state", condition: .is, value: 1
        ))
        let whenVM = get_when_view_model(predicates: [predicate])

        let customStateId = CustomStateIdentifiable(position: nil, key: "state")
        let customStateMap = RoktUXCustomStateMap(uniqueKeysWithValues: [(key: customStateId,
                                                                          value: 0)])
        let shouldApply = whenVM.shouldApply(get_mock_uistate(globalCustomStateMap: customStateMap))

        XCTAssertFalse(shouldApply)
    }

    func test_shouldApply_whenConditionEqualsIsNot_valueNotEqualsCustomState() {
        let predicate = WhenPredicate.customState(CustomStatePredicate(
            key: "state", condition: .isNot, value: 1
        ))
        let whenVM = get_when_view_model(predicates: [predicate])

        let customStateId = CustomStateIdentifiable(position: nil, key: "state")
        let customStateMap = RoktUXCustomStateMap(uniqueKeysWithValues: [(key: customStateId,
                                                                          value: 11)])
        let shouldApply = whenVM.shouldApply(get_mock_uistate(globalCustomStateMap: customStateMap))

        XCTAssertTrue(shouldApply)
    }

    func test_shouldNotApply_whenConditionEqualsIsNot_valueEqualsCustomState() {
        let predicate = WhenPredicate.customState(CustomStatePredicate(
            key: "state", condition: .isNot, value: 1
        ))
        let whenVM = get_when_view_model(predicates: [predicate])

        let customStateId = CustomStateIdentifiable(position: nil, key: "state")
        let customStateMap = RoktUXCustomStateMap(uniqueKeysWithValues: [(key: customStateId,
                                                                          value: 1)])
        let shouldApply = whenVM.shouldApply(get_mock_uistate(globalCustomStateMap: customStateMap))

        XCTAssertFalse(shouldApply)
    }

    func test_shouldApply_whenConditionEqualsIsAbove_customStateAboveValue() {
        let predicate = WhenPredicate.customState(CustomStatePredicate(
            key: "state", condition: .isAbove, value: 1
        ))
        let whenVM = get_when_view_model(predicates: [predicate])

        let customStateId = CustomStateIdentifiable(position: nil, key: "state")
        let customStateMap = RoktUXCustomStateMap(uniqueKeysWithValues: [(key: customStateId,
                                                                          value: 21)])
        let shouldApply = whenVM.shouldApply(get_mock_uistate(globalCustomStateMap: customStateMap))

        XCTAssertTrue(shouldApply)
    }

    func test_shouldNotApply_whenConditionEqualsIsAbove_customStateNotAboveValue() {
        let predicate = WhenPredicate.customState(CustomStatePredicate(
            key: "state", condition: .isAbove, value: 1
        ))
        let whenVM = get_when_view_model(predicates: [predicate])

        let customStateId = CustomStateIdentifiable(position: nil, key: "state")
        let customStateMap = RoktUXCustomStateMap(uniqueKeysWithValues: [(key: customStateId,
                                                                          value: 1)])
        let shouldApply = whenVM.shouldApply(get_mock_uistate(globalCustomStateMap: customStateMap))

        XCTAssertFalse(shouldApply)
    }

    func test_shouldApply_whenConditionEqualsIsBelow_customStateBelowValue() {
        let predicate = WhenPredicate.customState(CustomStatePredicate(
            key: "state", condition: .isBelow, value: 1
        ))
        let whenVM = get_when_view_model(predicates: [predicate])

        let customStateId = CustomStateIdentifiable(position: nil, key: "state")
        let customStateMap = RoktUXCustomStateMap(uniqueKeysWithValues: [(key: customStateId,
                                                                          value: 0)])
        let shouldApply = whenVM.shouldApply(get_mock_uistate(globalCustomStateMap: customStateMap))

        XCTAssertTrue(shouldApply)
    }

    func test_shouldNotApply_whenConditionEqualsIsBelow_customStateNotBelowValue() {
        let predicate = WhenPredicate.customState(CustomStatePredicate(
            key: "state", condition: .isAbove, value: 11
        ))
        let whenVM = get_when_view_model(predicates: [predicate])

        let customStateId = CustomStateIdentifiable(position: nil, key: "state")
        let customStateMap = RoktUXCustomStateMap(uniqueKeysWithValues: [(key: customStateId,
                                                                          value: 11)])
        let shouldApply = whenVM.shouldApply(get_mock_uistate(globalCustomStateMap: customStateMap))

        XCTAssertFalse(shouldApply)
    }

    func test_shouldNotApply_whenConditionEqualsIs_valueEqualsCustomState_positionNotEquals() {
        let predicate = WhenPredicate.customState(CustomStatePredicate(
            key: "state", condition: .is, value: 1
        ))
        let whenVM = get_when_view_model(predicates: [predicate])

        // Setup customStateMap with ["state": 1] on position 0
        let customStateId = CustomStateIdentifiable(position: 0, key: "state")
        let customStateMap = RoktUXCustomStateMap(uniqueKeysWithValues: [(key: customStateId,
                                                                          value: 1)])
        // Should not apply as uiState on position 1
        let shouldApply = whenVM.shouldApply(get_mock_uistate(position: 1,
                                                              customStateMap: customStateMap))

        XCTAssertFalse(shouldApply)
    }

    // MARK: Combination

    // Test multiple predicates together
    func test_should_apply_breakpoint_position_progression_is_valid() {
        // Arrange
        let predicate1 = WhenPredicate.breakpoint(
            BreakpointPredicate(condition: .is, value: "mobile")
        )
        let predicate2 = WhenPredicate.position(
            PositionPredicate(condition: .is, value: "-1")
        )
        let predicate3 = WhenPredicate.progression(
            ProgressionPredicate(condition: .is, value: "0")
        )
        let predicate4 = WhenPredicate.darkMode(
            DarkModePredicate(condition: .is, value: true)
        )

        let whenVM = get_when_view_model(
            predicates: [predicate1, predicate2, predicate3, predicate4],
            breakPoint: get_shared_data_with_breakpoints()
        )
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate(position: 0, width: 1, isDarkMode: true))

        // Assert
        XCTAssertTrue(shouldApply)
    }

    // Test multiple predicates together
    func test_should_apply_breakpoint_position_progression_is_invalid() {
        // Arrange
        let predicate1 = WhenPredicate.breakpoint(
            BreakpointPredicate(condition: .is, value: "mobile")
        )
        // This one should fail
        let predicate2 = WhenPredicate.position(
            PositionPredicate(condition: .is, value: "-2")
        )
        let predicate3 = WhenPredicate.progression(
            ProgressionPredicate(condition: .is, value: "0")
        )
        let predicate4 = WhenPredicate.darkMode(
            DarkModePredicate(condition: .isNot, value: true)
        )

        let whenVM = get_when_view_model(
            predicates: [predicate1, predicate2, predicate3, predicate4],
            breakPoint: get_shared_data_with_breakpoints()
        )
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate(position: 0, width: 1))

        // Assert
        XCTAssertFalse(shouldApply)
    }

    // Test breakpoint, position, progression, darkMode and customState together
    func test_shouldApply_breakpoint_position_progression_darkMode_customState() {
        // Arrange
        let predicate1 = WhenPredicate.breakpoint(
            BreakpointPredicate(condition: .is, value: "mobile")
        )
        let predicate2 = WhenPredicate.position(
            PositionPredicate(condition: .is, value: "-1")
        )
        let predicate3 = WhenPredicate.progression(
            ProgressionPredicate(condition: .is, value: "0")
        )
        let predicate4 = WhenPredicate.darkMode(
            DarkModePredicate(condition: .is, value: true)
        )
        let predicate5 = WhenPredicate.customState(
            CustomStatePredicate(key: "state", condition: .is, value: 21)
        )

        let whenVM = get_when_view_model(predicates: [predicate1, predicate2, predicate3, predicate4, predicate5],
                                         breakPoint: get_shared_data_with_breakpoints())
        // Act
        let customStateId = CustomStateIdentifiable(position: 0, key: "state")
        let customStateMap = RoktUXCustomStateMap(uniqueKeysWithValues: [(key: customStateId,
                                                                          value: 21)])
        let shouldApply = whenVM.shouldApply(get_mock_uistate(position: 0,
                                                              width: 1,
                                                              isDarkMode: true,
                                                              customStateMap: customStateMap))

        XCTAssertTrue(shouldApply)
    }

    func test_shouldNotApply_breakpoint_position_progression_darkMode_customStateNotEqual() {
        let predicate1 = WhenPredicate.breakpoint(
            BreakpointPredicate(condition: .is, value: "mobile")
        )
        let predicate2 = WhenPredicate.position(
            PositionPredicate(condition: .is, value: "-1")
        )
        let predicate3 = WhenPredicate.progression(
            ProgressionPredicate(condition: .is, value: "0")
        )
        let predicate4 = WhenPredicate.darkMode(
            DarkModePredicate(condition: .is, value: true)
        )
        let predicate5 = WhenPredicate.customState(
            CustomStatePredicate(key: "state", condition: .is, value: 21)
        )

        let whenVM = get_when_view_model(predicates: [predicate1, predicate2, predicate3, predicate4, predicate5],
                                         breakPoint: get_shared_data_with_breakpoints())
        // Act
        let customStateId = CustomStateIdentifiable(position: 0, key: "state")
        let customStateMap = RoktUXCustomStateMap(uniqueKeysWithValues: [(key: customStateId,
                                                                          value: 2)])
        let shouldApply = whenVM.shouldApply(get_mock_uistate(position: 0,
                                                              width: 1,
                                                              isDarkMode: true,
                                                              customStateMap: customStateMap))

        XCTAssertFalse(shouldApply)
    }

    func test_shouldApply_textLengthPredicates_withAcceptedInlineImageOverPlaceholderLimit() {
        let inlineImageURI = "data:image/png;base64," + String(
            repeating: "A",
            count: SelectDecodeLimits.maxPlaceholderValueLength + 1_024
        )
        let multibyteSVGURI = "data:image/svg+xml," + String(
            repeating: "é",
            count: 40_000
        )
        let aboveZeroPredicate = WhenPredicate.placeholder(
            .textLength(.init(condition: .isAbove, input: "%^DATA.catalogItem.images.hero.light^%", value: "0"))
        )
        let belowCutoffPredicate = WhenPredicate.placeholder(
            .textLength(.init(condition: .isBelow, input: "%^DATA.catalogItem.images.hero.dark^%", value: "50000"))
        )
        let presentState = LayoutState()
        let presentItem = CatalogItem.mock(
            catalogItemId: "item1",
            images: ["hero": CreativeImage(light: inlineImageURI, dark: multibyteSVGURI, alt: nil, title: nil)]
        )
        let absentState = LayoutState()
        let absentItem = CatalogItem.mock(
            catalogItemId: "item1",
            images: ["hero": CreativeImage(light: nil, dark: nil, alt: nil, title: nil)]
        )
        let presentVM = get_when_view_model(
            predicates: [aboveZeroPredicate, belowCutoffPredicate],
            layoutState: presentState,
            catalogItem: presentItem
        )
        let absentVM = get_when_view_model(
            predicates: [aboveZeroPredicate],
            layoutState: absentState,
            catalogItem: absentItem
        )

        XCTAssertTrue(presentVM.shouldApply(get_mock_uistate()))
        XCTAssertFalse(absentVM.shouldApply(get_mock_uistate()))
    }

    // MARK: Empty

    // Test empty
    func test_shouldApply_whenPredicatesEmpty() {
        // Arrange
        let whenVM = get_when_view_model(breakPoint: get_shared_data_with_breakpoints())
        // Act
        let shouldApply = whenVM.shouldApply(get_mock_uistate(width: 1, isDarkMode: true))

        // Assert
        XCTAssertTrue(shouldApply)
    }

    // MARK: - Transitions

    func test_shouldExtractDuration_whenTransition_fadeInOut() {
        // Arrange
        let whenTransition = WhenTransition(inTransition: [.fadeIn(FadeInTransitionSettings(duration: 200))],
                                            outTransition: [.fadeOut(FadeOutTransitionSettings(duration: 300))])
        let whenVM = get_when_view_model(transition: whenTransition)
        // Act
        let fadeInDuration = whenVM.fadeInDuration
        let fadeOutDuration = whenVM.fadeOutDuration

        // Assert
        XCTAssertEqual(fadeInDuration, 0.2)
        XCTAssertEqual(fadeOutDuration, 0.3)
    }

    // MARK: - Early Exit & Placeholder Caching

    private final class CountingPropertyChainDataParser: PropertyChainDataParsing {
        private let wrapped = PropertyChainDataParser()
        private(set) var parseCount = 0

        func parse(propertyChain: String) -> BNFPlaceholder {
            parseCount += 1
            return wrapped.parse(propertyChain: propertyChain)
        }

        func namespaceIn(placeholder: String) -> BNFNamespace? {
            wrapped.namespaceIn(placeholder: placeholder)
        }
    }

    private final class CountingWhenViewModel: WhenViewModel {
        private let injectedResolver: PlaceholderPredicateResolver

        init(
            predicates: [WhenPredicate],
            offers: [OfferModel?],
            layoutState: LayoutState,
            resolver: PlaceholderPredicateResolver
        ) {
            self.injectedResolver = resolver
            super.init(
                children: [],
                predicates: predicates,
                transition: nil,
                offers: offers,
                globalBreakPoints: nil,
                layoutState: layoutState
            )
        }

        override var placeholderResolver: PlaceholderPredicateResolver { injectedResolver }
    }

    func test_shouldApply_shortCircuitsPlaceholderPredicatesWhenCheapPredicateFails() {
        let parser = CountingPropertyChainDataParser()
        let resolver = PlaceholderPredicateResolver(parser: parser)
        let predicates: [WhenPredicate] = [
            .staticBoolean(StaticBooleanPredicate(condition: .isTrue, value: false)),
            .placeholder(.textValue(.init(condition: .is, input: "%^DATA.creativeCopy.title^%", value: "Hello")))
        ]
        let whenVM = CountingWhenViewModel(
            predicates: predicates,
            offers: [get_slot_offer(copy: ["title": "Hello"])],
            layoutState: LayoutState(),
            resolver: resolver
        )

        XCTAssertFalse(whenVM.shouldApply(get_mock_uistate()))
        XCTAssertEqual(parser.parseCount, 0)
        XCTAssertNil(whenVM.placeholderPredicateCache?.value(offerIndex: 0, activeCatalogItem: nil))
    }

    func test_shouldApply_placeholderPredicates_cacheAndInvalidateOnOfferChange() {
        let parser = CountingPropertyChainDataParser()
        let resolver = PlaceholderPredicateResolver(parser: parser)
        let state = LayoutState()
        let offer0 = get_slot_offer(copy: ["title": "Match", "price": "10"])
        let offer1 = get_slot_offer(copy: ["title": "Other", "price": "20"])
        let predicates: [WhenPredicate] = [
            .placeholder(.textValue(.init(condition: .is, input: "%^DATA.creativeCopy.title^%", value: "Match"))),
            .placeholder(.textLength(.init(condition: .is, input: "%^DATA.creativeCopy.title^%", value: "5"))),
            .placeholder(.numeric(.init(condition: .isAbove, input: "%^DATA.creativeCopy.price^%", value: "5")))
        ]
        let whenVM = CountingWhenViewModel(
            predicates: predicates,
            offers: [offer0, offer1],
            layoutState: state,
            resolver: resolver
        )

        XCTAssertTrue(whenVM.shouldApply(get_mock_uistate(currentProgress: 0, width: 320, isDarkMode: false)))
        // 4 unique operands across the 3 predicates (title, "Match", "5", price); repeated title and "5" are memoized.
        XCTAssertEqual(parser.parseCount, 4)
        XCTAssertEqual(whenVM.placeholderPredicateCache?.value(offerIndex: 0, activeCatalogItem: nil), true)

        // Unrelated UI state changes reuse the cached placeholder predicate verdict without re-parsing.
        XCTAssertTrue(whenVM.shouldApply(get_mock_uistate(currentProgress: 0, width: 640, isDarkMode: true)))
        XCTAssertEqual(parser.parseCount, 4)

        // Moving to another offer index invalidates and recomputes the cached verdict.
        XCTAssertFalse(whenVM.shouldApply(get_mock_uistate(currentProgress: 1, width: 640, isDarkMode: true)))
        XCTAssertGreaterThan(parser.parseCount, 4)
        XCTAssertEqual(whenVM.placeholderPredicateCache?.value(offerIndex: 1, activeCatalogItem: nil), false)
    }

    func test_shouldApply_placeholderPredicates_shortCircuitsOnFirstMismatch() {
        let parser = CountingPropertyChainDataParser()
        let resolver = PlaceholderPredicateResolver(parser: parser)
        let predicates: [WhenPredicate] = [
            .placeholder(.textValue(.init(condition: .is, input: "%^DATA.creativeCopy.title^%", value: "Wrong"))),
            .placeholder(.textLength(.init(condition: .is, input: "%^DATA.creativeCopy.other^%", value: "5")))
        ]
        let whenVM = CountingWhenViewModel(
            predicates: predicates,
            offers: [get_slot_offer(copy: ["title": "Hello", "other": "World"])],
            layoutState: LayoutState(),
            resolver: resolver
        )

        XCTAssertFalse(whenVM.shouldApply(get_mock_uistate()))
        // Only the first predicate's input and RHS value are parsed; the second predicate is skipped.
        XCTAssertEqual(parser.parseCount, 2)
        XCTAssertEqual(whenVM.placeholderPredicateCache?.value(offerIndex: 0, activeCatalogItem: nil), false)
    }

    func test_shouldApply_placeholderPredicates_textLengthCachesOnlyLength() {
        let parser = CountingPropertyChainDataParser()
        let resolver = PlaceholderPredicateResolver(parser: parser)
        let predicates: [WhenPredicate] = [
            .placeholder(.textLength(.init(condition: .is, input: "%^DATA.creativeCopy.title^%", value: "5"))),
            .placeholder(.textLength(.init(condition: .isAbove, input: "%^DATA.creativeCopy.title^%", value: "3"))),
            .placeholder(.textValue(.init(condition: .is, input: "%^DATA.creativeCopy.title^%", value: "Hello")))
        ]
        let whenVM = CountingWhenViewModel(
            predicates: predicates,
            offers: [get_slot_offer(copy: ["title": "Hello"])],
            layoutState: LayoutState(),
            resolver: resolver
        )

        XCTAssertTrue(whenVM.shouldApply(get_mock_uistate()))
        // 1st textLength parses title + "5" (2); 2nd textLength reuses cached length and parses "3" (3);
        // textValue re-parses title (not retained by textLength) + "Hello" (5).
        XCTAssertEqual(parser.parseCount, 5)
    }

    func test_shouldApply_placeholderPredicates_boundsMemoizedStringBytes() {
        // Multibyte UTF-8 characters (2 bytes each): character count is below the cap while UTF-8 byte count exceeds it.
        let oversized = String(repeating: "é", count: (PlaceholderPredicateCache.maxMemoizedStringBytes/2) + 1)
        let oversizedParser = CountingPropertyChainDataParser()
        let oversizedVM = CountingWhenViewModel(
            predicates: [
                .placeholder(.textValue(.init(condition: .exists, input: "%^DATA.creativeCopy.large^%", value: ""))),
                .placeholder(.textValue(.init(condition: .exists, input: "%^DATA.creativeCopy.large^%", value: "")))
            ],
            offers: [get_slot_offer(copy: ["large": oversized])],
            layoutState: LayoutState(),
            resolver: PlaceholderPredicateResolver(parser: oversizedParser)
        )

        XCTAssertTrue(oversizedVM.shouldApply(get_mock_uistate()))
        // Exceeding the string-cache byte budget skips memoization, so the second predicate resolves again.
        XCTAssertEqual(oversizedParser.parseCount, 2)

        let halfPlusOne = String(repeating: "b", count: (PlaceholderPredicateCache.maxMemoizedStringBytes/2) + 1)
        let aggregateParser = CountingPropertyChainDataParser()
        let aggregateVM = CountingWhenViewModel(
            predicates: [
                .placeholder(.textValue(.init(condition: .exists, input: "%^DATA.creativeCopy.first^%", value: ""))),
                .placeholder(.textValue(.init(condition: .exists, input: "%^DATA.creativeCopy.second^%", value: ""))),
                .placeholder(.textValue(.init(condition: .exists, input: "%^DATA.creativeCopy.first^%", value: ""))),
                .placeholder(.textValue(.init(condition: .exists, input: "%^DATA.creativeCopy.second^%", value: "")))
            ],
            offers: [get_slot_offer(copy: ["first": halfPlusOne, "second": halfPlusOne])],
            layoutState: LayoutState(),
            resolver: PlaceholderPredicateResolver(parser: aggregateParser)
        )

        XCTAssertTrue(aggregateVM.shouldApply(get_mock_uistate()))
        // First fits in budget and is reused on repeat; second exceeds remaining budget and re-parses on repeat.
        XCTAssertEqual(aggregateParser.parseCount, 3)
    }

    func test_shouldApply_textLengthPredicates_sharesScanAcrossNodesAndOfferChanges() {
        let inlineImageURI = "data:image/png;base64," + String(
            repeating: "A",
            count: SelectDecodeLimits.maxPlaceholderValueLength + 4_096
        )
        let exactLength = String(inlineImageURI.count)
        let sharedState = LayoutState()
        let sharedItem = CatalogItem.mock(
            catalogItemId: "item1",
            images: ["hero": CreativeImage(light: inlineImageURI, dark: nil, alt: nil, title: nil)]
        )
        let offer0 = get_slot_offer(copy: ["title": "Offer 0"], catalogItems: [sharedItem])
        let offer1 = get_slot_offer(copy: ["title": "Offer 1"], catalogItems: [sharedItem])
        sharedState.items[LayoutState.activeCatalogItemKey] = sharedItem

        let predicateA = WhenPredicate.placeholder(
            .textLength(.init(condition: .is, input: "%^DATA.catalogItem.images.hero.light^%", value: exactLength))
        )
        let predicateB = WhenPredicate.placeholder(
            .textLength(.init(condition: .is, input: "%^DATA.catalogItem.images.hero.light|fallback^%", value: exactLength))
        )

        let firstVM = WhenViewModel(
            predicates: [predicateA],
            transition: nil,
            offers: [offer0, offer1],
            globalBreakPoints: nil,
            layoutState: sharedState
        )
        let secondVM = WhenViewModel(
            predicates: [predicateA],
            transition: nil,
            offers: [offer0, offer1],
            globalBreakPoints: nil,
            layoutState: sharedState
        )
        let alternatePlaceholderVM = WhenViewModel(
            predicates: [predicateB],
            transition: nil,
            offers: [offer0, offer1],
            globalBreakPoints: nil,
            layoutState: sharedState
        )

        XCTAssertTrue(firstVM.shouldApply(get_mock_uistate(currentProgress: 0)))
        let bytesAfterFirstScan = sharedState.placeholderTextLengthCache?.scanBytesUsed ?? 0
        XCTAssertEqual(bytesAfterFirstScan, inlineImageURI.utf8.count)

        // Subsequent nodes, alternate placeholder expressions, and offer changes reuse the cached length.
        XCTAssertTrue(secondVM.shouldApply(get_mock_uistate(currentProgress: 0)))
        XCTAssertTrue(alternatePlaceholderVM.shouldApply(get_mock_uistate(currentProgress: 0)))
        XCTAssertTrue(firstVM.shouldApply(get_mock_uistate(currentProgress: 1)))
        XCTAssertEqual(sharedState.placeholderTextLengthCache?.scanBytesUsed, bytesAfterFirstScan)
    }

    func test_placeholderTextLengthCache_resumesPrefixAndKeepsShortCopyIndependent() {
        let oversizedA = "data:image/png;base64," + String(
            repeating: "a",
            count: SelectDecodeLimits.maxPlaceholderValueLength + 1_000
        )
        let oversizedB = "data:image/png;base64," + String(
            repeating: "b",
            count: SelectDecodeLimits.maxPlaceholderValueLength + 1_000
        )
        let oversizedC = "data:image/png;base64," + String(
            repeating: "c",
            count: SelectDecodeLimits.maxPlaceholderValueLength + 1_000
        )
        let cache = PlaceholderTextLengthCache(maxCachedEntries: 2)
        let halfLength = oversizedA.count/2

        XCTAssertEqual(
            cache.compareOversizedTextLength(
                of: oversizedA,
                utf8Count: oversizedA.utf8.count,
                against: halfLength
            )?.comparison,
            .orderedDescending
        )
        XCTAssertEqual(
            cache.compareOversizedTextLength(
                of: oversizedA,
                utf8Count: oversizedA.utf8.count,
                against: oversizedA.count
            )?.comparison,
            .orderedSame
        )
        XCTAssertEqual(cache.scanBytesUsed, oversizedA.utf8.count)

        // Distinct values within cache capacity scan once.
        XCTAssertEqual(
            cache.compareOversizedTextLength(
                of: oversizedB,
                utf8Count: oversizedB.utf8.count,
                against: oversizedB.count
            )?.comparison,
            .orderedSame
        )
        XCTAssertEqual(cache.scanBytesUsed, oversizedA.utf8.count + oversizedB.utf8.count)

        // Re-touch oversizedA so oversizedB becomes least recently used, then insert equal-length oversizedC.
        XCTAssertEqual(
            cache.compareOversizedTextLength(
                of: oversizedA,
                utf8Count: oversizedA.utf8.count,
                against: oversizedA.count
            )?.comparison,
            .orderedSame
        )
        XCTAssertEqual(cache.scanBytesUsed, oversizedA.utf8.count + oversizedB.utf8.count)

        // An equal-length value past maxCachedEntries evicts LRU (oversizedB), keeps oversizedA, and never returns nil.
        XCTAssertEqual(
            cache.compareOversizedTextLength(
                of: oversizedC,
                utf8Count: oversizedC.utf8.count,
                against: oversizedC.count
            )?.comparison,
            .orderedSame
        )
        let bytesAfterC = cache.scanBytesUsed
        XCTAssertEqual(bytesAfterC, oversizedA.utf8.count + oversizedB.utf8.count + oversizedC.utf8.count)

        for _ in 0..<5 {
            XCTAssertEqual(
                cache.compareOversizedTextLength(
                    of: oversizedC,
                    utf8Count: oversizedC.utf8.count,
                    against: oversizedC.count
                )?.comparison,
                .orderedSame
            )
            XCTAssertEqual(
                cache.compareOversizedTextLength(
                    of: oversizedA,
                    utf8Count: oversizedA.utf8.count,
                    against: oversizedA.count
                )?.comparison,
                .orderedSame
            )
        }
        XCTAssertEqual(cache.scanBytesUsed, bytesAfterC)

        // 65 distinct equal-length oversized images preserve identical predicate results across view models.
        let catalogState = LayoutState()
        let basePayload = String(repeating: "z", count: SelectDecodeLimits.maxPlaceholderValueLength + 512)
        var catalogItems: [CatalogItem] = []
        var expectedTotalCatalogBytes = 0
        for idx in 0..<65 {
            let tag = String(format: "%04d", idx)
            let uri = "data:image/png;base64," + tag + basePayload
            expectedTotalCatalogBytes += uri.utf8.count
            catalogItems.append(
                CatalogItem.mock(
                    catalogItemId: "item-\(idx)",
                    images: ["hero": CreativeImage(light: uri, dark: nil, alt: nil, title: nil)]
                )
            )
        }
        let expectedCatalogLength = String(catalogItems[0].images["hero"]?.light?.count ?? 0)
        let catalogOffer = get_slot_offer(copy: ["title": "Catalog"], catalogItems: catalogItems)
        let catalogPredicate = WhenPredicate.placeholder(
            .textLength(.init(
                condition: .is,
                input: "%^DATA.catalogItem.images.hero.light^%",
                value: expectedCatalogLength
            ))
        )
        for item in catalogItems {
            catalogState.items[LayoutState.activeCatalogItemKey] = item
            let vm = WhenViewModel(
                predicates: [catalogPredicate],
                transition: nil,
                offers: [catalogOffer],
                globalBreakPoints: nil,
                layoutState: catalogState
            )
            XCTAssertTrue(vm.shouldApply(get_mock_uistate(currentProgress: 0)))
        }
        let bytesAfter65 = catalogState.placeholderTextLengthCache?.scanBytesUsed ?? 0
        XCTAssertEqual(bytesAfter65, expectedTotalCatalogBytes)
        for _ in 0..<5 {
            let vm = WhenViewModel(
                predicates: [catalogPredicate],
                transition: nil,
                offers: [catalogOffer],
                globalBreakPoints: nil,
                layoutState: catalogState
            )
            XCTAssertTrue(vm.shouldApply(get_mock_uistate(currentProgress: 0)))
        }
        XCTAssertEqual(catalogState.placeholderTextLengthCache?.scanBytesUsed, bytesAfter65)

        // Multiple distinct offers scanning over maxImageDataURILength total keep evaluating accurately.
        let multiOfferState = LayoutState()
        let perOfferImageCount = 600_000
        let image0 = "data:image/png;base64," + String(repeating: "x", count: perOfferImageCount)
        let image1 = "data:image/png;base64," + String(repeating: "y", count: perOfferImageCount)
        let item0 = CatalogItem.mock(
            catalogItemId: "item-0",
            images: ["hero": CreativeImage(light: image0, dark: nil, alt: nil, title: nil)]
        )
        let item1 = CatalogItem.mock(
            catalogItemId: "item-1",
            images: ["hero": CreativeImage(light: image1, dark: nil, alt: nil, title: nil)]
        )
        let offer0 = get_slot_offer(copy: ["title": "Hello"], catalogItems: [item0])
        let offer1 = get_slot_offer(copy: ["title": "World"], catalogItems: [item1])

        let imageVM = WhenViewModel(
            predicates: [
                .placeholder(.textLength(.init(
                    condition: .is,
                    input: "%^DATA.catalogItem.images.hero.light^%",
                    value: String(image0.count)
                ))),
                .placeholder(.textLength(.init(
                    condition: .isNot,
                    input: "%^DATA.catalogItem.images.hero.light^%",
                    value: String(image0.count - 1)
                )))
            ],
            transition: nil,
            offers: [offer0, offer1],
            globalBreakPoints: nil,
            layoutState: multiOfferState
        )
        multiOfferState.items[LayoutState.activeCatalogItemKey] = item0
        XCTAssertTrue(imageVM.shouldApply(get_mock_uistate(currentProgress: 0)))
        multiOfferState.items[LayoutState.activeCatalogItemKey] = item1
        XCTAssertTrue(imageVM.shouldApply(get_mock_uistate(currentProgress: 1)))
        XCTAssertEqual(
            multiOfferState.placeholderTextLengthCache?.scanBytesUsed,
            image0.utf8.count + image1.utf8.count
        )

        let copyVM = WhenViewModel(
            predicates: [
                .placeholder(.textLength(.init(condition: .is, input: "%^DATA.creativeCopy.title^%", value: "5")))
            ],
            transition: nil,
            offers: [offer0, offer1],
            globalBreakPoints: nil,
            layoutState: multiOfferState
        )
        XCTAssertTrue(copyVM.shouldApply(get_mock_uistate(currentProgress: 0)))
    }

    func test_placeholderTextLengthCache_remembersMatchedDistinctBuffers() {
        let payloadLength = SelectDecodeLimits.maxPlaceholderValueLength + 2_048
        let makeDistinctCopy: () -> String = {
            ["data:image/png;base64,", String(repeating: "Q", count: payloadLength)].joined()
        }

        // Small alias capacity evicts LRU aliases while keeping recently touched aliases as O(1) hits.
        let smallAliasCache = PlaceholderTextLengthCache(maxCachedEntries: 4, maxTotalMatchedValues: 2)
        let copies = (0..<4).map { _ in makeDistinctCopy() }
        for idx in 0..<3 {
            XCTAssertEqual(
                smallAliasCache.compareOversizedTextLength(
                    of: copies[idx],
                    utf8Count: copies[idx].utf8.count,
                    against: copies[idx].count
                )?.comparison,
                .orderedSame
            )
        }
        // Touch copies[1] so copies[2] becomes the LRU alias before inserting copies[3].
        XCTAssertEqual(
            smallAliasCache.compareOversizedTextLength(
                of: copies[1],
                utf8Count: copies[1].utf8.count,
                against: copies[1].count
            )?.comparison,
            .orderedSame
        )
        XCTAssertEqual(
            smallAliasCache.compareOversizedTextLength(
                of: copies[3],
                utf8Count: copies[3].utf8.count,
                against: copies[3].count
            )?.comparison,
            .orderedSame
        )
        let comparisonsAfterEviction = smallAliasCache.fullEqualityComparisonCount
        XCTAssertEqual(comparisonsAfterEviction, 3)
        for _ in 0..<5 {
            XCTAssertEqual(
                smallAliasCache.compareOversizedTextLength(
                    of: copies[3],
                    utf8Count: copies[3].utf8.count,
                    against: copies[3].count
                )?.comparison,
                .orderedSame
            )
            XCTAssertEqual(
                smallAliasCache.compareOversizedTextLength(
                    of: copies[1],
                    utf8Count: copies[1].utf8.count,
                    against: copies[1].count
                )?.comparison,
                .orderedSame
            )
        }
        XCTAssertEqual(smallAliasCache.fullEqualityComparisonCount, comparisonsAfterEviction)
        XCTAssertEqual(smallAliasCache.scanBytesUsed, copies[0].utf8.count)

        // Default cache handles 66 separately allocated copies without repeating full equality on the 66th buffer.
        let defaultCache = PlaceholderTextLengthCache()
        let manyCopies = (0..<66).map { _ in makeDistinctCopy() }
        for copy in manyCopies {
            XCTAssertEqual(
                defaultCache.compareOversizedTextLength(
                    of: copy,
                    utf8Count: copy.utf8.count,
                    against: copy.count
                )?.comparison,
                .orderedSame
            )
        }
        let comparisonsAfter66 = defaultCache.fullEqualityComparisonCount
        for _ in 0..<5 {
            XCTAssertEqual(
                defaultCache.compareOversizedTextLength(
                    of: manyCopies[65],
                    utf8Count: manyCopies[65].utf8.count,
                    against: manyCopies[65].count
                )?.comparison,
                .orderedSame
            )
        }
        XCTAssertEqual(defaultCache.fullEqualityComparisonCount, comparisonsAfter66)
        XCTAssertEqual(defaultCache.scanBytesUsed, manyCopies[0].utf8.count)
    }

    func test_placeholderTextLengthCache_resumesAfterMultibyteGrapheme() {
        let multibyteImage = String(repeating: "😀", count: 20_000)
        let cache = PlaceholderTextLengthCache()

        XCTAssertEqual(
            cache.compareOversizedTextLength(
                of: multibyteImage,
                utf8Count: multibyteImage.utf8.count,
                against: 5_000
            )?.comparison,
            .orderedDescending
        )
        XCTAssertEqual(cache.scanBytesUsed, 20_000)

        XCTAssertEqual(
            cache.compareOversizedTextLength(
                of: multibyteImage,
                utf8Count: multibyteImage.utf8.count,
                against: multibyteImage.count
            )?.comparison,
            .orderedSame
        )
        XCTAssertEqual(cache.scanBytesUsed, multibyteImage.utf8.count)
    }

    func test_placeholderTextLengthCache_boundsEqualityWorkOnFingerprintCollisions() {
        let edge = String(repeating: "A", count: 64)
        let halfPad = String(repeating: "B", count: (SelectDecodeLimits.maxPlaceholderValueLength/2) + 512)
        let makeCollidingImage: (Int) -> String = { idx in
            let tag = String(format: "%04d", idx)
            return edge + tag + halfPad + edge + halfPad + edge
        }

        let cache = PlaceholderTextLengthCache()
        for idx in 0..<10 {
            let image = makeCollidingImage(idx)
            XCTAssertEqual(
                cache.compareOversizedTextLength(
                    of: image,
                    utf8Count: image.utf8.count,
                    against: image.count
                )?.comparison,
                .orderedSame
            )
        }

        let shortProbe = makeCollidingImage(100)
        let comparisonsBeforeShort = cache.fullEqualityComparisonCount
        let scanBytesBeforeShort = cache.scanBytesUsed
        XCTAssertEqual(
            cache.compareOversizedTextLength(
                of: shortProbe,
                utf8Count: shortProbe.utf8.count,
                against: 1
            )?.comparison,
            .orderedDescending
        )
        XCTAssertEqual(cache.fullEqualityComparisonCount, comparisonsBeforeShort)
        XCTAssertEqual(cache.scanBytesUsed, scanBytesBeforeShort + 1)

        for idx in 10..<20 {
            let image = makeCollidingImage(idx)
            XCTAssertEqual(
                cache.compareOversizedTextLength(
                    of: image,
                    utf8Count: image.utf8.count,
                    against: image.count
                )?.comparison,
                .orderedSame
            )
        }

        let shortProbeAfterGrowth = makeCollidingImage(101)
        let comparisonsBeforeShortAfterGrowth = cache.fullEqualityComparisonCount
        let scanBytesBeforeShortAfterGrowth = cache.scanBytesUsed
        XCTAssertEqual(
            cache.compareOversizedTextLength(
                of: shortProbeAfterGrowth,
                utf8Count: shortProbeAfterGrowth.utf8.count,
                against: 1
            )?.comparison,
            .orderedDescending
        )
        XCTAssertEqual(cache.fullEqualityComparisonCount, comparisonsBeforeShortAfterGrowth)
        XCTAssertEqual(cache.scanBytesUsed, scanBytesBeforeShortAfterGrowth + 1)

        let fullProbe = makeCollidingImage(102)
        let comparisonsBeforeFull = cache.fullEqualityComparisonCount
        XCTAssertEqual(
            cache.compareOversizedTextLength(
                of: fullProbe,
                utf8Count: fullProbe.utf8.count,
                against: fullProbe.count
            )?.comparison,
            .orderedSame
        )
        XCTAssertLessThanOrEqual(cache.fullEqualityComparisonCount - comparisonsBeforeFull, 4)
    }

    private func get_slot_offer(copy: [String: String], catalogItems: [CatalogItem]? = nil) -> OfferModel {
        OfferModel(
            campaignId: "campaign1",
            creative: CreativeModel(
                referralCreativeId: "referralCreativeId1",
                instanceGuid: "instanceGuid",
                copy: copy,
                images: nil,
                links: nil,
                responseOptionsMap: nil,
                jwtToken: "jwtToken1"
            ),
            catalogItems: catalogItems,
            catalogItemGroup: nil,
            transactionData: nil
        )
    }

    func get_shared_data_with_breakpoints() -> BreakPoint {
        return ["mobile": 1, "tablet": 500, "desktop": 1000] as BreakPoint
    }
}
