import Foundation
import DcuiSchema
import SwiftUI
import Combine

private enum CachedTextLength {
    case unavailable
    case exact(Int)
    case atLeast(Int)
}

@available(iOS 13.0, *)
final class PlaceholderPredicateCache {
    static let maxMemoizedStringBytes = 65_536

    private struct Entry {
        let offerIndex: Int
        let activeCatalogItem: CatalogItem?
        let matched: Bool
    }

    private var lastEntry: Entry?

    static func make(for predicates: [WhenPredicate]?) -> PlaceholderPredicateCache? {
        guard let predicates, predicates.contains(where: {
            if case .placeholder = $0 { return true }
            return false
        }) else { return nil }
        return PlaceholderPredicateCache()
    }

    func value(offerIndex: Int, activeCatalogItem: CatalogItem?) -> Bool? {
        guard let lastEntry,
              lastEntry.offerIndex == offerIndex,
              lastEntry.activeCatalogItem == activeCatalogItem else {
            return nil
        }
        return lastEntry.matched
    }

    func store(_ matched: Bool, offerIndex: Int, activeCatalogItem: CatalogItem?) {
        lastEntry = Entry(offerIndex: offerIndex, activeCatalogItem: activeCatalogItem, matched: matched)
    }
}

@available(iOS 13.0, *)
protocol PredicateHandling {
    var layoutState: (any LayoutStateRepresenting)? { get }
    var predicates: [WhenPredicate]? { get }
    var currentProgress: Binding<Int> { get }
    var totalItems: Int { get }
    var customStateMap: Binding<RoktUXCustomStateMap?> { get }
    var globalCustomStateMap: Binding<RoktUXCustomStateMap?> { get }
    var globalBreakPoints: BreakPoint? { get }
    var offers: [OfferModel?] { get }
    var catalogItemContext: CatalogItemContext? { get }
    var predicateOfferIndex: Int? { get }
    var placeholderResolver: PlaceholderPredicateResolver { get }
    var placeholderPredicateCache: PlaceholderPredicateCache? { get }
    var width: CGFloat { get }
    var componentConfig: ComponentConfig? { get }
    var animate: Bool { get set }
    var cancellable: AnyCancellable? { get }

    func shouldApply(_ uiState: WhenComponentUIState) -> Bool
    func shouldApply() -> Bool
}

@available(iOS 13.0, *)
extension PredicateHandling {

    var placeholderResolver: PlaceholderPredicateResolver { .shared }

    var catalogItemContext: CatalogItemContext? { nil }
    var predicateOfferIndex: Int? { nil }
    var placeholderPredicateCache: PlaceholderPredicateCache? { nil }

    var currentProgress: Binding<Int> {
        layoutState?.items[LayoutState.currentProgressKey] as? Binding<Int> ?? .constant(0)
    }

    var viewableItems: Binding<Int> {
        layoutState?.items[LayoutState.viewableItemsKey] as? Binding<Int> ?? .constant(1)
    }

    var totalItems: Int {
        layoutState?.items[LayoutState.totalItemsKey] as? Int ?? 0
    }

    var customStateMap: Binding<RoktUXCustomStateMap?> {
        layoutState?.items[LayoutState.customStateMap] as? Binding<RoktUXCustomStateMap?> ?? .constant(nil)
    }

    var globalCustomStateMap: Binding<RoktUXCustomStateMap?> {
        layoutState?.items[LayoutState.globalCustomStateMapKey] as? Binding<RoktUXCustomStateMap?> ?? .constant(nil)
    }

    var activeCatalogItem: CatalogItem? {
        catalogItemContext?.catalogItem ?? layoutState?.items[LayoutState.activeCatalogItemKey] as? CatalogItem
    }

    func shouldApply() -> Bool {
        shouldApply(
            WhenComponentUIState(
                currentProgress: currentProgress.wrappedValue,
                totalOffers: totalItems,
                position: componentConfig?.position ?? 0,
                width: width,
                isDarkMode: layoutState?.colorMode == .dark,
                customStateMap: customStateMap.wrappedValue,
                globalCustomStateMap: globalCustomStateMap.wrappedValue
            )
        )
    }

    private var darkModePredicates: [DarkModePredicate] {
        predicates?.compactMap {
            switch $0 {
            case .darkMode(let predicate): return predicate
            default: return nil
            }
        } ?? []
    }

    private var progressionPredicates: [ProgressionPredicate] { predicates?.compactMap {
        switch $0 {
        case .progression(let predicate): return predicate
        default: return nil
        }
    } ?? [] }

    private var breakPointPredicates: [BreakpointPredicate] { predicates?.compactMap {
        switch $0 {
        case .breakpoint(let predicate): return predicate
        default: return nil
        }
    } ?? [] }

    private var positionPredicates: [PositionPredicate] { predicates?.compactMap {
        switch $0 {
        case .position(let predicate): return predicate
        default: return nil
        }
    } ?? [] }

    private var staticBooleanPredicates: [StaticBooleanPredicate] { predicates?.compactMap {
        switch $0 {
        case .staticBoolean(let predicate): return predicate
        default: return nil
        }
    } ?? [] }

    private var creativeCopyPredicates: [CreativeCopyPredicate] { predicates?.compactMap {
        switch $0 {
        case .creativeCopy(let predicate): return predicate
        default: return nil
        }
    } ?? [] }

    private var staticStringPredicates: [StaticStringPredicate] { predicates?.compactMap {
        switch $0 {
        case .staticString(let predicate): return predicate
        default: return nil
        }
    } ?? [] }

    private var customStatePredicates: [CustomStatePredicate] { predicates?.compactMap {
        switch $0 {
        case .customState(let predicate): return predicate
        default: return nil
        }
    } ?? [] }

    private var placeholderPredicates: [PlaceholderPredicate] { predicates?.compactMap {
        switch $0 {
        case .placeholder(let predicate): return predicate
        default: return nil
        }
    } ?? [] }

    private func progressionPredicatesMatched(currentProgress: Int) -> Bool? {
        // currentProgress refer to currentOffer in Onebyone and current page in carousel

        // don't apply if the predicates is empty
        guard !progressionPredicates.isEmpty else { return nil }

        for predicate in progressionPredicates {
            if let value = Int(predicate.value) {
                // If the predicate value is negative, the value should be calculated from last
                // Eg: Total items = 4, Predicate value = -1 then the result should be 3(last position)
                //     Total items = 4, Predicate value = -2 then the result should be 2(second last position)
                let totalPages = Int(ceil(Double(totalItems))/Double(viewableItems.wrappedValue))
                let progression = value >= 0 ? value : totalPages + value
                let isMatch: Bool
                switch predicate.condition {
                case .is:
                    isMatch = currentProgress == progression
                case .isNot:
                    isMatch = currentProgress != progression
                case .isAbove:
                    isMatch = currentProgress > progression
                case .isBelow:
                    isMatch = currentProgress < progression
                }
                if !isMatch { return false }
            }
        }

        return true
    }

    private func positionPredicatesMatched(offerPosition: Int?, totalOffers: Int) -> Bool? {

        // don't apply if the predicates is empty
        guard !positionPredicates.isEmpty else { return nil }

        // position should not apply on outer layer to match web behaviour
        guard let offerPosition else { return false}

        for predicate in positionPredicates {
            if let value = Int(predicate.value) {
                // If the predicate value is negative, the value should be calculated from last
                // Eg: Total offers = 4, Predicate value = -1 then the result should be 3(last position)
                //     Total offers = 4, Predicate value = -2 then the result should be 2(second last position)
                let position = value >= 0 ? value : totalOffers + value

                let isMatch: Bool
                switch predicate.condition {
                case .is:
                    isMatch = offerPosition == position
                case .isNot:
                    isMatch = offerPosition != position
                case .isAbove:
                    isMatch = offerPosition > position
                case .isBelow:
                    isMatch = offerPosition < position
                }
                if !isMatch { return false }
            }
        }

        return true
    }

    private func breakPointOrientationPredicatesMatched(width: CGFloat) -> Bool? {
        guard !breakPointPredicates.isEmpty,
                let globalBreakPoints, !globalBreakPoints.isEmpty
        else { return nil }

        let preciseWidth = Double(width).precised()
        for predicate in breakPointPredicates {
            if let globalBreakPointValue = globalBreakPoints[predicate.value] {
                let threshold = Double(globalBreakPointValue).precised()
                let isMatch: Bool
                switch predicate.condition {
                case .is:
                    isMatch = preciseWidth == threshold
                case .isNot:
                    isMatch = preciseWidth != threshold
                case .isAbove:
                    isMatch = preciseWidth > threshold
                case .isBelow:
                    isMatch = preciseWidth < threshold
                }
                if !isMatch { return false }
            }
        }

        return true
    }

    private func darkModePredicatesMatched(isDarkMode: Bool) -> Bool? {
        // don't apply if the predicates is empty
        guard !darkModePredicates.isEmpty else { return nil }

        for predicate in darkModePredicates {
            let isMatch: Bool
            switch predicate.condition {
            case .is:
                isMatch = isDarkMode == predicate.value
            case .isNot:
                isMatch = isDarkMode != predicate.value
            }
            if !isMatch { return false }
        }

        return true
    }

    private func staticBooleanPredicatesMatched() -> Bool? {

        guard !staticBooleanPredicates.isEmpty else { return nil }

        for predicate in staticBooleanPredicates {
            let isMatch: Bool
            switch predicate.condition {
            case .isTrue:
                isMatch = predicate.value
            case .isFalse:
                isMatch = !predicate.value
            }
            if !isMatch { return false }
        }

        return true
    }

    private func creativeCopyMatched(offerPosition: Int) -> Bool? {
        guard !creativeCopyPredicates.isEmpty else { return nil }

        let creativeCopy = getCreativeCopy(offerPosition)
        let catalogCopy = getCatalogCopy()
        for predicate in creativeCopyPredicates {
            let value = predicate.value
            let isMatch: Bool
            switch predicate.condition {
            case .exists:
                isMatch = !(creativeCopy[value] ?? "").isEmpty || !(catalogCopy[value] ?? "").isEmpty
            case .notExists:
                isMatch = creativeCopy[value] == nil && catalogCopy[value] == nil
            }
            if !isMatch { return false }
        }

        return true
    }

    private func getCreativeCopy(_ offerPosition: Int) -> [String: String] {
        if let catalogItemContext { return catalogItemContext.offer.creative.copy }
        guard offers.count > offerPosition else { return [:] }
        return offers[offerPosition]?.creative.copy ?? [:]
    }

    private func getCatalogCopy() -> [String: String] {
        return activeCatalogItem?.copy ?? [:]
    }

    private func staticStringPredicatesMatched() -> Bool? {

        guard !staticStringPredicates.isEmpty else { return nil }

        for predicate in staticStringPredicates {
            let isMatch: Bool
            switch predicate.condition {
            case .is:
                isMatch = predicate.input == predicate.value
            case .isNot:
                isMatch = predicate.input != predicate.value
            }
            if !isMatch { return false }
        }

        return true
    }

    private func customStatePredicatesMatched(customStateMap: RoktUXCustomStateMap?,
                                              globalCustomStateMap: RoktUXCustomStateMap?,
                                              position: Int?) -> Bool? {
        guard !customStatePredicates.isEmpty else { return nil }

        for predicate in customStatePredicates {
            let localIdentifier = CustomStateIdentifiable(position: position, key: predicate.key)
            let globalIdentifier = CustomStateIdentifiable(position: nil, key: predicate.key)
            let customStateValue: Int
            if let position,
               let localValue = customStateMap?[localIdentifier] {
                customStateValue = localValue
            } else if let globalValue = globalCustomStateMap?[globalIdentifier] {
                customStateValue = globalValue
            } else {
                customStateValue = 0
            }
            let isMatch: Bool
            switch predicate.condition {
            case .is:
                isMatch = customStateValue == predicate.value
            case .isNot:
                isMatch = customStateValue != predicate.value
            case .isAbove:
                isMatch = customStateValue > predicate.value
            case .isBelow:
                isMatch = customStateValue < predicate.value
            }
            if !isMatch { return false }
        }

        return true
    }

    func shouldApply(_ uiState: WhenComponentUIState) -> Bool {
        guard let predicates, !predicates.isEmpty else { return true }

        if staticBooleanPredicatesMatched() == false { return false }
        if staticStringPredicatesMatched() == false { return false }
        if darkModePredicatesMatched(isDarkMode: uiState.isDarkMode) == false { return false }
        if progressionPredicatesMatched(currentProgress: uiState.currentProgress) == false { return false }
        if positionPredicatesMatched(offerPosition: uiState.position, totalOffers: uiState.totalOffers) == false {
            return false
        }
        if breakPointOrientationPredicatesMatched(width: uiState.width) == false { return false }
        if customStatePredicatesMatched(customStateMap: uiState.customStateMap,
                                        globalCustomStateMap: uiState.globalCustomStateMap,
                                        position: uiState.position) == false {
            return false
        }
        if creativeCopyMatched(offerPosition: predicateOfferIndex ?? uiState.currentProgress) == false {
            return false
        }
        if placeholderPredicatesMatched(uiState: uiState) == false { return false }

        return true
    }

    private func placeholderPredicatesMatched(uiState: WhenComponentUIState) -> Bool? {
        guard !placeholderPredicates.isEmpty else { return nil }

        let effectiveOfferIndex = catalogItemContext?.offerIndex ?? predicateOfferIndex ?? uiState.currentProgress
        let effectiveCatalogItem = catalogItemContext?.catalogItem ?? activeCatalogItem
        if let cached = placeholderPredicateCache?.value(
            offerIndex: effectiveOfferIndex,
            activeCatalogItem: effectiveCatalogItem
        ) {
            return cached
        }

        let context: PlaceholderResolutionContext
        if let catalogItemContext {
            context = PlaceholderResolutionContext(catalogItemContext: catalogItemContext)
        } else {
            context = PlaceholderResolutionContext(offers: offers,
                                                   currentOfferIndex: effectiveOfferIndex,
                                                   activeCatalogItem: effectiveCatalogItem)
        }

        let resolver = placeholderResolver
        var resolvedStrings: [String: String?] = [:]
        var resolvedStringBytes = 0
        var resolvedLengths: [String: CachedTextLength] = [:]
        var resolvedDecimals: [String: Decimal?] = [:]

        func resolveString(_ key: String) -> String? {
            if let cached = resolvedStrings[key] { return cached }
            let value = resolver.resolveString(placeholder: key, context: context)
            let valueBytes = value?.utf8.count ?? 0
            if valueBytes <= PlaceholderPredicateCache.maxMemoizedStringBytes - resolvedStringBytes {
                resolvedStrings[key] = value
                resolvedStringBytes += valueBytes
            }
            return value
        }

        func compare(_ lhs: Int, _ rhs: Int) -> ComparisonResult {
            if lhs < rhs { return .orderedAscending }
            if lhs > rhs { return .orderedDescending }
            return .orderedSame
        }

        func compareTextLength(_ key: String, against expectedInt: Int) -> ComparisonResult? {
            if let cached = resolvedLengths[key] {
                switch cached {
                case .unavailable:
                    return nil
                case .exact(let length):
                    return compare(length, expectedInt)
                case .atLeast(let lowerBound) where expectedInt < lowerBound:
                    return .orderedDescending
                case .atLeast:
                    break
                }
            }

            if let cachedString = resolvedStrings[key] {
                guard let rawValue = cachedString else {
                    resolvedLengths[key] = .unavailable
                    return nil
                }
                let length = rawValue.count
                resolvedLengths[key] = .exact(length)
                return compare(length, expectedInt)
            }

            guard let rawValue = resolver.resolveString(placeholder: key, context: context) else {
                resolvedLengths[key] = .unavailable
                return nil
            }
            let utf8Count = rawValue.utf8.count
            guard utf8Count <= SelectDecodeLimits.maxImageDataURILength else {
                resolvedLengths[key] = .unavailable
                return nil
            }
            if utf8Count <= SelectDecodeLimits.maxPlaceholderValueLength {
                let length = rawValue.count
                resolvedLengths[key] = .exact(length)
                return compare(length, expectedInt)
            }
            if expectedInt <= 0 {
                resolvedLengths[key] = .atLeast(1)
                return .orderedDescending
            }
            if utf8Count < expectedInt {
                return .orderedAscending
            }
            var count = 0
            var index = rawValue.startIndex
            while index < rawValue.endIndex {
                count += 1
                if count > expectedInt {
                    resolvedLengths[key] = .atLeast(expectedInt + 1)
                    return .orderedDescending
                }
                index = rawValue.index(after: index)
            }
            resolvedLengths[key] = .exact(count)
            return compare(count, expectedInt)
        }

        func resolveDecimal(_ key: String) -> Decimal? {
            if let cached = resolvedDecimals[key] { return cached }
            let value = resolver.resolveDecimal(placeholder: key, context: context)
            resolvedDecimals[key] = value
            return value
        }

        func resolveInt(_ key: String) -> Int? {
            resolveDecimal(key).map { NSDecimalNumber(decimal: $0).intValue }
        }

        func isPresent(_ key: String) -> Bool {
            if let value = resolveString(key), !value.isEmpty { return true }
            return resolver.resolveExists(placeholder: key, context: context)
        }

        var matched = true

        for predicate in placeholderPredicates {
            let isMatch: Bool
            switch predicate {
            case .textValue(let stringPredicate):
                switch stringPredicate.condition {
                case .is:
                    let resolved = resolveString(stringPredicate.input)
                    let expectedValue = resolveString(stringPredicate.value) ?? stringPredicate.value
                    isMatch = resolved == expectedValue
                case .isNot:
                    let resolved = resolveString(stringPredicate.input)
                    let expectedValue = resolveString(stringPredicate.value) ?? stringPredicate.value
                    isMatch = resolved != expectedValue
                case .exists:
                    isMatch = isPresent(stringPredicate.input)
                case .notExists:
                    isMatch = !isPresent(stringPredicate.input)
                }
            case .textLength(let lengthPredicate):
                if let expectedInt = resolveInt(lengthPredicate.value) ?? Int(lengthPredicate.value),
                   let comparison = compareTextLength(lengthPredicate.input, against: expectedInt) {
                    switch lengthPredicate.condition {
                    case .is:
                        isMatch = comparison == .orderedSame
                    case .isNot:
                        isMatch = comparison != .orderedSame
                    case .isAbove:
                        isMatch = comparison == .orderedDescending
                    case .isBelow:
                        isMatch = comparison == .orderedAscending
                    }
                } else {
                    isMatch = false
                }
            case .numeric(let numericPredicate):
                if let resolvedInputDecimal = resolveDecimal(numericPredicate.input),
                   let expectedDecimal = resolveDecimal(numericPredicate.value)
                    ?? Decimal(string: numericPredicate.value) {
                    switch numericPredicate.condition {
                    case .is:
                        isMatch = resolvedInputDecimal == expectedDecimal
                    case .isNot:
                        isMatch = resolvedInputDecimal != expectedDecimal
                    case .isAbove:
                        isMatch = resolvedInputDecimal > expectedDecimal
                    case .isBelow:
                        isMatch = resolvedInputDecimal < expectedDecimal
                    }
                } else {
                    isMatch = false
                }
            }
            if !isMatch {
                matched = false
                break
            }
        }

        placeholderPredicateCache?.store(
            matched,
            offerIndex: effectiveOfferIndex,
            activeCatalogItem: effectiveCatalogItem
        )
        return matched
    }
}
