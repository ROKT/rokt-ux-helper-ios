import Foundation
import DcuiSchema
import SwiftUI
import Combine

enum CachedTextLength: Equatable {
    case unavailable
    case exact(Int)
    case atLeast(Int)
}

@available(iOS 13.0, *)
final class PlaceholderTextLengthCache {
    static let maxCachedEntries = 128
    static let maxTotalMatchedValues = 128
    static let maxEqualityBytesPerLookup = SelectDecodeLimits.maxImageDataURILength
    private static let fingerprintEdgeBytes = 32

    private struct BufferIdentity: Hashable {
        let address: UInt
        let utf8Count: Int
    }

    private struct EdgeSamples {
        let head: [UInt8]
        let mid: [UInt8]
        let tail: [UInt8]
    }

    private struct Fingerprint: Hashable {
        let utf8Count: Int
        let head: [UInt8]
        let mid: [UInt8]
        let tail: [UInt8]

        init(_ value: String, utf8Count: Int) {
            self.utf8Count = utf8Count
            let edge = PlaceholderTextLengthCache.fingerprintEdgeBytes
            if let samples = value.utf8.withContiguousStorageIfAvailable({ buffer -> EdgeSamples in
                let sampleCount = min(edge, buffer.count)
                let headBytes = Array(buffer[0..<sampleCount])
                let midStart = max(0, (buffer.count - sampleCount)/2)
                let midEnd = min(buffer.count, midStart + sampleCount)
                let midBytes = Array(buffer[midStart..<midEnd])
                let tailStart = max(0, buffer.count - sampleCount)
                let tailBytes = Array(buffer[tailStart..<buffer.count])
                return EdgeSamples(head: headBytes, mid: midBytes, tail: tailBytes)
            }) {
                head = samples.head
                mid = samples.mid
                tail = samples.tail
            } else {
                let utf8 = value.utf8
                let midOffset = max(0, (utf8Count - edge)/2)
                let midStart = utf8.index(utf8.startIndex, offsetBy: midOffset)
                head = Array(utf8.prefix(edge))
                mid = Array(utf8[midStart...].prefix(edge))
                tail = Array(utf8.suffix(edge))
            }
        }
    }

    private struct Entry {
        let id: Int
        let fingerprint: Fingerprint
        let retainedValue: String
        let bufferIdentity: BufferIdentity?
        var length: CachedTextLength
        var resumeCount: Int
        var resumeUTF8Offset: Int
        var lastAccessTick: UInt64
    }

    private struct AliasRecord {
        let entryId: Int
        let retainedValue: String
        var lastAccessTick: UInt64
    }

    private let lock = NSLock()
    private let maxCachedEntries: Int
    private let maxTotalMatchedValues: Int
    private var nextEntryId: Int = 1
    private var accessTick: UInt64 = 0
    private var entriesById: [Int: Entry] = [:]
    private var entryIdsByFingerprint: [Fingerprint: [Int]] = [:]
    private var entryIdByBuffer: [BufferIdentity: Int] = [:]
    private var aliasesByBuffer: [BufferIdentity: AliasRecord] = [:]
    private var _scanBytesUsed: Int = 0
    private var _fullEqualityComparisonCount: Int = 0

    var scanBytesUsed: Int {
        lock.lock()
        defer { lock.unlock() }
        return _scanBytesUsed
    }

    var fullEqualityComparisonCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _fullEqualityComparisonCount
    }

    init(
        maxCachedEntries: Int = PlaceholderTextLengthCache.maxCachedEntries,
        maxTotalMatchedValues: Int = PlaceholderTextLengthCache.maxTotalMatchedValues
    ) {
        self.maxCachedEntries = max(0, maxCachedEntries)
        self.maxTotalMatchedValues = max(0, maxTotalMatchedValues)
    }

    func compareOversizedTextLength(
        of rawValue: String,
        utf8Count: Int,
        against expectedInt: Int
    ) -> (comparison: ComparisonResult, cached: CachedTextLength?)? {
        guard utf8Count <= SelectDecodeLimits.maxImageDataURILength else {
            return nil
        }
        if expectedInt <= 0 {
            return (.orderedDescending, .atLeast(1))
        }
        if utf8Count < expectedInt {
            return (.orderedAscending, nil)
        }

        let bufferId = Self.bufferIdentity(of: rawValue, utf8Count: utf8Count)

        lock.lock()
        defer { lock.unlock() }

        var resumeCount = 0
        var resumeUTF8Offset = 0
        var matchedEntryId: Int?
        var computedFingerprint: Fingerprint?

        if let bufferId, let entryId = entryIdByBuffer[bufferId] {
            matchedEntryId = entryId
        } else if let bufferId, var alias = aliasesByBuffer[bufferId] {
            alias.lastAccessTick = nextTickLocked()
            aliasesByBuffer[bufferId] = alias
            matchedEntryId = alias.entryId
        } else {
            let fingerprint = Fingerprint(rawValue, utf8Count: utf8Count)
            computedFingerprint = fingerprint
            var remainingEqualityBytes = expectedInt <= Self.maxEqualityBytesPerLookup/4
                ? expectedInt * 4
                : Self.maxEqualityBytesPerLookup
            if remainingEqualityBytes >= utf8Count, let bucket = entryIdsByFingerprint[fingerprint] {
                for entryId in bucket {
                    guard remainingEqualityBytes >= utf8Count else { break }
                    guard let entry = entriesById[entryId] else { continue }
                    remainingEqualityBytes -= utf8Count
                    _fullEqualityComparisonCount += 1
                    if entry.retainedValue.utf8.elementsEqual(rawValue.utf8) {
                        matchedEntryId = entryId
                        if let bufferId {
                            recordAliasLocked(bufferId: bufferId, entryId: entryId, value: rawValue)
                        }
                        break
                    }
                }
            }
        }

        if let entryId = matchedEntryId, var existing = entriesById[entryId] {
            existing.lastAccessTick = nextTickLocked()
            entriesById[entryId] = existing
            switch existing.length {
            case .unavailable:
                return nil
            case .exact(let length):
                return (Self.compare(length, expectedInt), .exact(length))
            case .atLeast(let lowerBound) where expectedInt < lowerBound:
                return (.orderedDescending, existing.length)
            case .atLeast:
                resumeCount = existing.resumeCount
                resumeUTF8Offset = existing.resumeUTF8Offset
            }
        }

        var count = resumeCount
        var bytesScanned = 0
        var index = rawValue.utf8.index(rawValue.startIndex, offsetBy: resumeUTF8Offset)

        while index < rawValue.endIndex {
            if count == expectedInt {
                let bound = CachedTextLength.atLeast(expectedInt + 1)
                let offset = resumeUTF8Offset + bytesScanned
                recordLocked(
                    bytesScanned: bytesScanned,
                    existingEntryId: matchedEntryId,
                    fingerprint: computedFingerprint,
                    bufferId: bufferId,
                    value: rawValue,
                    length: bound,
                    resumeCount: count,
                    resumeUTF8Offset: offset
                )
                return (.orderedDescending, bound)
            }
            let stepStart = index
            index = rawValue.index(after: index)
            bytesScanned += rawValue.utf8.distance(from: stepStart, to: index)
            count += 1
        }

        let exact = CachedTextLength.exact(count)
        recordLocked(
            bytesScanned: bytesScanned,
            existingEntryId: matchedEntryId,
            fingerprint: computedFingerprint,
            bufferId: bufferId,
            value: rawValue,
            length: exact,
            resumeCount: count,
            resumeUTF8Offset: utf8Count
        )
        return (Self.compare(count, expectedInt), exact)
    }

    static func merge(_ existing: CachedTextLength, _ updated: CachedTextLength) -> CachedTextLength {
        switch (existing, updated) {
        case (.exact, _):
            return existing
        case (_, .exact):
            return updated
        case (.atLeast(let oldBound), .atLeast(let newBound)):
            return .atLeast(max(oldBound, newBound))
        case (.unavailable, _):
            return existing
        case (_, .unavailable):
            return updated
        }
    }

    private func nextTickLocked() -> UInt64 {
        accessTick &+= 1
        return accessTick
    }

    private func recordLocked(
        bytesScanned: Int,
        existingEntryId: Int?,
        fingerprint: Fingerprint?,
        bufferId: BufferIdentity?,
        value: String,
        length: CachedTextLength,
        resumeCount: Int,
        resumeUTF8Offset: Int
    ) {
        if bytesScanned > 0 {
            _scanBytesUsed += bytesScanned
        }
        if let entryId = existingEntryId, var entry = entriesById[entryId] {
            entry.length = Self.merge(entry.length, length)
            if resumeUTF8Offset > entry.resumeUTF8Offset {
                entry.resumeUTF8Offset = resumeUTF8Offset
                entry.resumeCount = resumeCount
            }
            entry.lastAccessTick = nextTickLocked()
            entriesById[entryId] = entry
            return
        }
        guard maxCachedEntries > 0 else { return }
        if entriesById.count >= maxCachedEntries {
            evictLeastRecentlyUsedEntryLocked()
        }
        let resolvedFingerprint = fingerprint ?? Fingerprint(value, utf8Count: value.utf8.count)
        let entryId = nextEntryId
        nextEntryId += 1
        let entry = Entry(
            id: entryId,
            fingerprint: resolvedFingerprint,
            retainedValue: value,
            bufferIdentity: bufferId,
            length: length,
            resumeCount: resumeCount,
            resumeUTF8Offset: resumeUTF8Offset,
            lastAccessTick: nextTickLocked()
        )
        entriesById[entryId] = entry
        entryIdsByFingerprint[resolvedFingerprint, default: []].append(entryId)
        if let bufferId {
            entryIdByBuffer[bufferId] = entryId
        }
    }

    private func recordAliasLocked(bufferId: BufferIdentity, entryId: Int, value: String) {
        guard maxTotalMatchedValues > 0 else { return }
        if aliasesByBuffer[bufferId] == nil,
           aliasesByBuffer.count >= maxTotalMatchedValues,
           let victimKey = aliasesByBuffer.min(by: { $0.value.lastAccessTick < $1.value.lastAccessTick })?.key {
            aliasesByBuffer.removeValue(forKey: victimKey)
        }
        aliasesByBuffer[bufferId] = AliasRecord(
            entryId: entryId,
            retainedValue: value,
            lastAccessTick: nextTickLocked()
        )
    }

    private func evictLeastRecentlyUsedEntryLocked() {
        guard let victim = entriesById.values.min(by: { $0.lastAccessTick < $1.lastAccessTick }) else {
            return
        }
        entriesById.removeValue(forKey: victim.id)
        if let victimBufferId = victim.bufferIdentity {
            entryIdByBuffer.removeValue(forKey: victimBufferId)
        }
        if var bucket = entryIdsByFingerprint[victim.fingerprint] {
            bucket.removeAll { $0 == victim.id }
            if bucket.isEmpty {
                entryIdsByFingerprint.removeValue(forKey: victim.fingerprint)
            } else {
                entryIdsByFingerprint[victim.fingerprint] = bucket
            }
        }
        aliasesByBuffer = aliasesByBuffer.filter { $0.value.entryId != victim.id }
    }

    private static func bufferIdentity(of value: String, utf8Count: Int) -> BufferIdentity? {
        value.utf8.withContiguousStorageIfAvailable { buffer -> BufferIdentity? in
            guard let baseAddress = buffer.baseAddress else { return nil }
            return BufferIdentity(address: UInt(bitPattern: baseAddress), utf8Count: utf8Count)
        } ?? nil
    }

    private static func compare(_ lhs: Int, _ rhs: Int) -> ComparisonResult {
        if lhs < rhs { return .orderedAscending }
        if lhs > rhs { return .orderedDescending }
        return .orderedSame
    }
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
        let textLengthCache = layoutState?.placeholderTextLengthCache ?? PlaceholderTextLengthCache()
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

            let rawValue: String
            if let cachedString = resolvedStrings[key] {
                guard let value = cachedString else {
                    resolvedLengths[key] = .unavailable
                    return nil
                }
                rawValue = value
            } else {
                guard let value = resolver.resolveString(placeholder: key, context: context) else {
                    resolvedLengths[key] = .unavailable
                    return nil
                }
                rawValue = value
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

            guard let result = textLengthCache.compareOversizedTextLength(
                of: rawValue,
                utf8Count: utf8Count,
                against: expectedInt
            ) else {
                return nil
            }
            if let cached = result.cached {
                if let existing = resolvedLengths[key] {
                    resolvedLengths[key] = PlaceholderTextLengthCache.merge(existing, cached)
                } else {
                    resolvedLengths[key] = cached
                }
            }
            return result.comparison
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
