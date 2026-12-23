import Foundation
import DcuiSchema

/// Selection response for a `v2/sessions/offers` request — the single canonical,
/// helper-owned response model the renderer consumes.
///
/// The layout-schema fields arrive on the wire as JSON **strings** and are parsed
/// into the renderer's typed ``OuterLayoutSchemaNetworkModel`` / `LayoutSchemaModel`
/// during decode (see ``SelectSchemaParsing``). ``getPageModel()`` maps this tree
/// into the renderer's ``RoktUXPageModel`` / ``LayoutPlugin`` domain models.
///
/// Only the fields the renderer, events, catalog, payments and the Rokt SDK
/// consume are typed; any other keys on the wire are ignored.
///
/// > Important: `public` only so the Rokt SDK can read `sessionToken` / `eventData`
/// > off ``RoktUXParseResult/response``. Not a supported public integration type.
@available(iOS 13, *)
public struct SelectResponse: Decodable {
    public let sessionId: String
    public let sessionToken: SessionToken
    public let pageInstanceGuid: String
    let pageContext: SelectPageContext?
    private let decodedPlugins: SelectPlugins?
    public let eventData: [String: SelectEventDataEntry]?

    var plugins: [SelectPlugin]? { decodedPlugins?.values }
    /// Why skipped placements exceeded a size limit, in response order (trailing placements past
    /// `maxPlacementCount` are summarized in a single `.placements` entry).
    var rejectedPlacements: [SelectDecodeLimits.Exceeded] { decodedPlugins?.rejections ?? [] }

    /// Returns `true` when the response can produce a renderable page.
    ///
    /// Normally only the first placement decides renderability (the first-placement rule).
    /// When a decode size limit — including catalog size — rejected the first placement,
    /// fall back across the remaining placements so any surviving outer layout can render.
    var hasRenderablePlacement: Bool {
        guard let decodedPlugins else { return false }
        if decodedPlugins.rejectedFirstPlacement {
            return decodedPlugins.values.contains(where: \.hasOuterLayout)
        }
        return decodedPlugins.values.first?.hasOuterLayout == true
    }

    enum CodingKeys: String, CodingKey {
        case sessionId = "session_id"
        case sessionToken = "session_token"
        case pageInstanceGuid = "page_instance_guid"
        case pageContext = "page_context"
        case plugins
        case eventData = "event_data"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sessionId = try container.decode(String.self, forKey: .sessionId)
        sessionToken = try container.decode(SessionToken.self, forKey: .sessionToken)
        // Defaults to an empty string when the key is absent.
        pageInstanceGuid = try container.decodeIfPresent(String.self, forKey: .pageInstanceGuid) ?? ""
        pageContext = try container.decodeIfPresent(SelectPageContext.self, forKey: .pageContext)
        decodedPlugins = try container.decodeIfPresent(SelectPlugins.self, forKey: .plugins)
        eventData = try container.decodeIfPresent([String: SelectEventDataEntry].self, forKey: .eventData)
    }
}

/// The session token is treated as **opaque** — only the raw token string and its
/// expiry are modelled. The JWT is deliberately NOT decoded here.
public struct SessionToken: Decodable {
    public let token: String
    public let expiresAt: Int64

    enum CodingKeys: String, CodingKey {
        case token
        case expiresAt = "expires_at"
    }
}

struct SelectPageContext: Decodable {
    let roktTagId: String?
    let pageInstanceGuid: String?
    let pageId: String?
    let pageType: String?
    let language: String?
    let isPageDetected: Bool?
    let pageVariantName: String?
    let partnerContentTemplate: String?
    let token: String?

    enum CodingKeys: String, CodingKey {
        case roktTagId = "rokt_tag_id"
        case pageInstanceGuid = "page_instance_guid"
        case pageId = "page_id"
        case pageType = "page_type"
        case language
        case isPageDetected = "is_page_detected"
        case pageVariantName = "page_variant_name"
        case partnerContentTemplate = "partner_content_template"
        case token
    }
}

/// Each plugin object has a single key, `plugin`, whose value is the layout.
struct SelectPlugin: Decodable {
    let plugin: SelectPluginLayout?

    fileprivate var hasOuterLayout: Bool { plugin?.config?.outerLayoutSchema?.layout != nil }

    enum CodingKeys: String, CodingKey {
        case plugin
    }

    init(from decoder: Decoder) throws {
        try self.init(from: decoder, responseBudget: nil)
    }

    init(from decoder: Decoder, responseBudget: SelectDecodeLimits.ResponseBudget?) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if container.contains(.plugin), !(try container.decodeNil(forKey: .plugin)) {
            let layoutDecoder = try container.superDecoder(forKey: .plugin)
            plugin = try SelectPluginLayout(from: layoutDecoder, responseBudget: responseBudget)
        } else {
            plugin = nil
        }
    }
}

struct SelectPluginLayout: Decodable {
    let id: String?
    let name: String?
    let targetElementSelector: String?
    let config: SelectPluginConfig?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case targetElementSelector = "target_element_selector"
        case config
    }

    init(from decoder: Decoder) throws {
        try self.init(from: decoder, responseBudget: nil)
    }

    init(from decoder: Decoder, responseBudget: SelectDecodeLimits.ResponseBudget?) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        targetElementSelector = try container.decodeIfPresent(String.self, forKey: .targetElementSelector)
        if container.contains(.config), !(try container.decodeNil(forKey: .config)) {
            let configDecoder = try container.superDecoder(forKey: .config)
            config = try SelectPluginConfig(from: configDecoder, responseBudget: responseBudget)
        } else {
            config = nil
        }
    }
}

/// Reject only placements that exceed a size limit, not the entire selection.
private struct SelectPlugins: Decodable {
    let values: [SelectPlugin]
    let rejectedFirstPlacement: Bool
    let rejections: [SelectDecodeLimits.Exceeded]

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        let responseBudget = SelectDecodeLimits.responseBudget(from: decoder)
        var plugins: [SelectPlugin] = []
        var rejections: [SelectDecodeLimits.Exceeded] = []
        var rejectedFirst = false
        var decodedCount = 0
        while !container.isAtEnd {
            guard decodedCount < responseBudget.maxPlacements else {
                let omittedTailCount = container.count.map { max(1, $0 - decodedCount) }
                rejections.append(
                    .placements(limit: responseBudget.maxPlacements, omittedCount: omittedTailCount)
                )
                break
            }
            let isFirst = decodedCount == 0
            decodedCount += 1
            // Advance before decoding so a rejected placement does not prevent reading the next one.
            let pluginDecoder = try container.superDecoder()
            do {
                let plugin = try SelectPlugin(from: pluginDecoder, responseBudget: responseBudget)
                responseBudget.chargeAccepted(plugin)
                plugins.append(plugin)
            } catch let rejection as SelectDecodeLimits.Exceeded {
                rejections.append(rejection)
                if isFirst { rejectedFirst = true }
            }
        }
        if !rejections.isEmpty {
            RoktUXLogger.shared.warning("Skipped oversized placements in the selection response.")
        }
        values = plugins
        rejectedFirstPlacement = rejectedFirst
        self.rejections = rejections
    }
}

enum SelectDecodeLimits {
    static let maxPlacementCount = 16
    static let maxSlotCount = 128
    static let maxCatalogItemCount = 128
    static let maxCatalogItemGroupIdCount = maxCatalogItemCount
    static let maxCatalogItemGroupAttributeCount = 64
    static let maxCatalogItemGroupOptionCount = maxCatalogItemCount
    static let maxLayoutNodeCount = 4_096
    static let maxLayoutStyleBlockCount = maxLayoutNodeCount
    /// Maximum number of responsive breakpoint style blocks included per element slot in a node's unit cost.
    /// Caps the per-slot free allowance so an adversarial `breakpoints` dictionary cannot inflate it.
    static let maxIncludedStyleBlocksPerElement = 8
    /// Bounds the outer layout and each distribution's slot layouts, including authored text,
    /// progress indicator page views, style-block arrays, and the structural cost of catalog
    /// templates, gallery images, and image-key matching.
    static let maxExpandedLayoutCost = 4_096
    static let maxExpandedLayoutNodeCount = maxExpandedLayoutCost
    static let maxResponseExpandedLayoutCost = 16_384

    static func includedStyleBlocksPerElement(breakpointCount: Int) -> Int {
        min(max(breakpointCount, 0) + 1, maxIncludedStyleBlocksPerElement)
    }
    /// Bounds dropdown option and eligibility work separately from the expanded layout node/text budget.
    static let maxDropdownOptionWork = 131_072
    static let maxResponseDropdownOptionWork = 524_288
    /// Bounds the UTF-8 length of any single outer or slot layout JSON string before typed decoding.
    static let maxSingleLayoutSchemaBytes = 1_048_576
    /// Bounds the aggregate UTF-8 length of the outer and slot layout JSON across a placement.
    static let maxLayoutSchemaBytes = 16_777_216
    static let maxResponseLayoutSchemaBytes = maxLayoutSchemaBytes
    /// Maximum UTF-8 length of an image node's image key or a creative image key a carousel compares against.
    static let maxImageKeyLength = 256
    /// Bounds aggregate decode-time DataImage catalog key lookups across a placement.
    static let maxImageKeyLookupWork = 16_384
    static let maxResponseImageKeyLookupWork = 65_536

    static let placementCountKey = CodingUserInfoKey(rawValue: "RoktUXHelper.selectPlacementCount")
    static let expandedLayoutCostKey = CodingUserInfoKey(rawValue: "RoktUXHelper.selectExpandedLayoutCost")
    static let responseExpandedLayoutCostKey = CodingUserInfoKey(
        rawValue: "RoktUXHelper.selectResponseExpandedLayoutCost"
    )
    /// An internal decoder may request a stricter limit; the wire response cannot set it.
    static let expandedLayoutNodeLimitKey = CodingUserInfoKey(rawValue: "RoktUXHelper.expandedLayoutNodeLimit")
    static let dropdownOptionWorkKey = CodingUserInfoKey(rawValue: "RoktUXHelper.selectDropdownOptionWork")
    static let responseDropdownOptionWorkKey = CodingUserInfoKey(
        rawValue: "RoktUXHelper.selectResponseDropdownOptionWork"
    )
    static let singleLayoutSchemaBytesKey = CodingUserInfoKey(rawValue: "RoktUXHelper.selectSingleLayoutSchemaBytes")
    static let layoutSchemaBytesKey = CodingUserInfoKey(rawValue: "RoktUXHelper.selectLayoutSchemaBytes")
    static let responseLayoutSchemaBytesKey = CodingUserInfoKey(
        rawValue: "RoktUXHelper.selectResponseLayoutSchemaBytes"
    )
    static let responseImageKeyLookupWorkKey = CodingUserInfoKey(
        rawValue: "RoktUXHelper.selectResponseImageKeyLookupWork"
    )

    static func responseBudget(from decoder: Decoder) -> ResponseBudget {
        func clampedLimit(for key: CodingUserInfoKey?, defaultLimit: Int) -> Int {
            guard let key, let limit = decoder.userInfo[key] as? Int else { return defaultLimit }
            return max(1, min(limit, defaultLimit))
        }
        return ResponseBudget(
            maxPlacements: clampedLimit(for: placementCountKey, defaultLimit: maxPlacementCount),
            maxExpandedLayoutCost: clampedLimit(
                for: responseExpandedLayoutCostKey,
                defaultLimit: maxResponseExpandedLayoutCost
            ),
            maxDropdownOptionWork: clampedLimit(
                for: responseDropdownOptionWorkKey,
                defaultLimit: maxResponseDropdownOptionWork
            ),
            maxLayoutSchemaBytes: clampedLimit(
                for: responseLayoutSchemaBytesKey,
                defaultLimit: maxResponseLayoutSchemaBytes
            ),
            maxImageKeyLookupWork: clampedLimit(
                for: responseImageKeyLookupWorkKey,
                defaultLimit: maxResponseImageKeyLookupWork
            )
        )
    }

    final class ResponseBudget {
        let maxPlacements: Int
        let maxExpandedLayoutCost: Int
        let maxDropdownOptionWork: Int
        let maxLayoutSchemaBytes: Int
        let maxImageKeyLookupWork: Int

        private(set) var remainingExpandedLayoutCost: Int
        private(set) var remainingDropdownOptionWork: Int
        private(set) var remainingLayoutSchemaBytes: Int
        private(set) var remainingImageKeyLookups: Int

        var spentExpandedLayoutCost: Int { maxExpandedLayoutCost - remainingExpandedLayoutCost }
        var spentDropdownOptionWork: Int { maxDropdownOptionWork - remainingDropdownOptionWork }

        init(
            maxPlacements: Int,
            maxExpandedLayoutCost: Int,
            maxDropdownOptionWork: Int,
            maxLayoutSchemaBytes: Int,
            maxImageKeyLookupWork: Int
        ) {
            self.maxPlacements = maxPlacements
            self.maxExpandedLayoutCost = maxExpandedLayoutCost
            self.maxDropdownOptionWork = maxDropdownOptionWork
            self.maxLayoutSchemaBytes = maxLayoutSchemaBytes
            self.maxImageKeyLookupWork = maxImageKeyLookupWork
            remainingExpandedLayoutCost = maxExpandedLayoutCost
            remainingDropdownOptionWork = maxDropdownOptionWork
            remainingLayoutSchemaBytes = maxLayoutSchemaBytes
            remainingImageKeyLookups = maxImageKeyLookupWork
        }

        func chargeLayoutSchemaBytes(_ bytes: Int) {
            remainingLayoutSchemaBytes = max(0, remainingLayoutSchemaBytes - bytes)
        }

        func chargeImageKeyLookups(_ count: Int) {
            remainingImageKeyLookups = max(0, remainingImageKeyLookups - count)
        }

        func chargeAccepted(_ plugin: SelectPlugin) {
            guard let config = plugin.plugin?.config else { return }
            remainingExpandedLayoutCost = max(0, remainingExpandedLayoutCost - config.expandedLayoutCost)
            remainingDropdownOptionWork = max(0, remainingDropdownOptionWork - config.dropdownOptionWork)
        }
    }

    /// Tests can lower the limit to exercise the same decoder with small layouts.
    static func expandedLayoutCostLimit(from decoder: Decoder) -> Int {
        if let key = expandedLayoutCostKey, let limit = decoder.userInfo[key] as? Int {
            return max(1, min(limit, maxExpandedLayoutCost))
        }
        return expandedLayoutNodeLimit(for: decoder)
    }

    static func expandedLayoutNodeLimit(for decoder: Decoder) -> Int {
        guard let key = expandedLayoutNodeLimitKey,
              let limit = decoder.userInfo[key] as? Int, limit > 0
        else { return maxExpandedLayoutNodeCount }
        return min(limit, maxExpandedLayoutNodeCount)
    }
    /// UTF-8 bytes in a placeholder string value decoded from creative, catalog item, or transaction data.
    static let maxPlaceholderValueLength = 65_536
    /// Maximum encoded payload bytes for an inline `data:image/` URI, matching `Base64Image.maxBase64PayloadBytes`.
    static let maxImageDataURIPayloadBytes = 1_048_576
    /// Maximum total UTF-8 bytes for an inline `data:image/` URI including header and surrounding whitespace.
    static let maxImageDataURILength = maxImageDataURIPayloadBytes + maxPlaceholderValueLength

    /// Tests can lower the limit to exercise the same decoder with small catalogs.
    static func dropdownOptionWorkLimit(from decoder: Decoder) -> Int {
        guard let key = dropdownOptionWorkKey, let limit = decoder.userInfo[key] as? Int else {
            return maxDropdownOptionWork
        }
        return max(1, min(limit, maxDropdownOptionWork))
    }

    /// Saturates when accumulating nonnegative costs for slots that may never be rendered.
    static func expandedCost(_ subtotal: Int, units: Int, weight: Int = 1) -> Int {
        let (weighted, productOverflow) = units.multipliedReportingOverflow(by: weight)
        let (cost, sumOverflow) = subtotal.addingReportingOverflow(weighted)
        return productOverflow || sumOverflow ? Int.max : cost
    }

    static func addExpandedCost(
        _ subtotal: Int,
        units: Int,
        weight: Int,
        distributions: Int,
        limit: Int
    ) throws -> Int {
        let cost = expandedCost(subtotal, units: units, weight: weight)
        guard cost <= limit else {
            throw Exceeded.expandedLayoutNodes(count: cost, distributions: distributions, limit: limit)
        }
        return cost
    }

    static func addDropdownOptionWork(
        _ subtotal: Int,
        units: Int,
        weight: Int,
        distributions: Int,
        limit: Int
    ) throws -> Int {
        let work = expandedCost(subtotal, units: units, weight: weight)
        guard work <= limit else {
            throw Exceeded.dropdownOptionWork(count: work, distributions: distributions, limit: limit)
        }
        return work
    }

    static func schemaByteBudget(
        from decoder: Decoder,
        responseBudget: ResponseBudget? = nil
    ) -> SchemaByteBudget {
        let requestedTotal = layoutSchemaBytesKey.flatMap { decoder.userInfo[$0] as? Int }
        let placementLimit = max(1, min(requestedTotal ?? maxLayoutSchemaBytes, maxLayoutSchemaBytes))
        let requestedSingle = singleLayoutSchemaBytesKey.flatMap { decoder.userInfo[$0] as? Int }
        let singleCap = min(maxSingleLayoutSchemaBytes, placementLimit)
        let perSchemaLimit = max(1, min(requestedSingle ?? singleCap, singleCap))
        return SchemaByteBudget(
            perSchemaLimit: perSchemaLimit,
            placementLimit: placementLimit,
            responseBudget: responseBudget
        )
    }

    struct SchemaByteBudget {
        private let perSchemaLimit: Int
        private let placementLimit: Int
        private var placementRemaining: Int
        let imageKeyLookupLimit: Int
        private var placementImageKeyLookupsRemaining: Int
        private let responseBudget: ResponseBudget?

        var remainingImageKeyLookups: Int {
            if let responseBudget {
                return min(placementImageKeyLookupsRemaining, responseBudget.remainingImageKeyLookups)
            }
            return placementImageKeyLookupsRemaining
        }

        var imageKeyLookupExceeded: Exceeded {
            if let responseBudget,
               responseBudget.remainingImageKeyLookups < placementImageKeyLookupsRemaining {
                return .responseImageKeyLookupWork(limit: responseBudget.maxImageKeyLookupWork)
            }
            return .imageKeyLookupWork(limit: imageKeyLookupLimit)
        }

        init(
            perSchemaLimit: Int,
            placementLimit: Int,
            imageKeyLookupLimit: Int = SelectDecodeLimits.maxImageKeyLookupWork,
            responseBudget: ResponseBudget? = nil
        ) {
            self.perSchemaLimit = perSchemaLimit
            self.placementLimit = placementLimit
            placementRemaining = placementLimit
            self.imageKeyLookupLimit = imageKeyLookupLimit
            placementImageKeyLookupsRemaining = imageKeyLookupLimit
            self.responseBudget = responseBudget
        }

        mutating func charge(_ bytes: Int) throws {
            guard bytes <= perSchemaLimit else { throw Exceeded.layoutSchemaBytes(limit: perSchemaLimit) }
            guard bytes <= placementRemaining else { throw Exceeded.layoutSchemaBytes(limit: placementLimit) }
            if let responseBudget, bytes > responseBudget.remainingLayoutSchemaBytes {
                throw Exceeded.responseLayoutSchemaBytes(limit: responseBudget.maxLayoutSchemaBytes)
            }
            placementRemaining -= bytes
            responseBudget?.chargeLayoutSchemaBytes(bytes)
        }

        mutating func chargeImageKeyLookups(_ count: Int) throws {
            guard count <= placementImageKeyLookupsRemaining else {
                throw Exceeded.imageKeyLookupWork(limit: imageKeyLookupLimit)
            }
            if let responseBudget, count > responseBudget.remainingImageKeyLookups {
                throw Exceeded.responseImageKeyLookupWork(limit: responseBudget.maxImageKeyLookupWork)
            }
            placementImageKeyLookupsRemaining -= count
            responseBudget?.chargeImageKeyLookups(count)
        }

        mutating func recordImageKeyLookups(_ count: Int) {
            guard count > 0 else { return }
            placementImageKeyLookupsRemaining = max(0, placementImageKeyLookupsRemaining - count)
            responseBudget?.chargeImageKeyLookups(count)
        }
    }

    enum Exceeded: Error, Equatable, CustomStringConvertible {
        case placements(limit: Int, omittedCount: Int? = nil)
        case slots
        case catalogItems
        case catalogItemGroup
        case layoutNodes
        case layoutStyleBlocks
        case expandedLayoutNodes(count: Int, distributions: Int, limit: Int = SelectDecodeLimits.maxExpandedLayoutCost)
        case responseExpandedLayoutNodes(count: Int, limit: Int)
        case dropdownOptionWork(count: Int, distributions: Int, limit: Int)
        case responseDropdownOptionWork(count: Int, limit: Int)
        case layoutSchemaBytes(limit: Int)
        case responseLayoutSchemaBytes(limit: Int)
        case imageKey
        case imageKeyLookupWork(limit: Int)
        case responseImageKeyLookupWork(limit: Int)
        case placeholderValue

        var skippedPlacementCount: Int? {
            switch self {
            case .placements(_, let omittedCount):
                return omittedCount.map { max(1, $0) }
            default:
                return 1
            }
        }

        var description: String {
            switch self {
            case let .placements(limit, omittedCount):
                if let omittedCount {
                    let count = max(1, omittedCount)
                    let noun = count == 1 ? "placement" : "placements"
                    return "more than \(limit) placements in a response (\(count) trailing \(noun) omitted)"
                }
                return "more than \(limit) placements in a response"
            case .slots:
                return "more than \(SelectDecodeLimits.maxSlotCount) slots"
            case .catalogItems:
                return "an offer with more than \(SelectDecodeLimits.maxCatalogItemCount) catalog items"
            case .catalogItemGroup:
                return "an offer with an oversized catalog item group"
            case .layoutNodes:
                return "a layout schema over \(SelectDecodeLimits.maxLayoutNodeCount) nodes"
            case .layoutStyleBlocks:
                return "a layout schema over \(SelectDecodeLimits.maxLayoutStyleBlockCount) extra style blocks"
            case let .expandedLayoutNodes(count, distributions, limit):
                let source = distributions > 0 ? " over \(distributions) distribution nodes" : ""
                return "\(count) expanded layout units\(source), above \(limit)"
            case let .responseExpandedLayoutNodes(count, limit):
                return "at least \(count) aggregate expanded layout units across response, above \(limit)"
            case let .dropdownOptionWork(count, distributions, limit):
                let source = distributions > 0 ? " over \(distributions) distribution nodes" : ""
                return "\(count) dropdown option work units\(source), above \(limit)"
            case let .responseDropdownOptionWork(count, limit):
                return "at least \(count) aggregate dropdown option work units across response, above \(limit)"
            case .layoutSchemaBytes(let limit):
                return "layout schema JSON over \(limit) bytes in a placement"
            case .responseLayoutSchemaBytes(let limit):
                return "aggregate layout schema JSON over \(limit) bytes across response"
            case .imageKey:
                return "an image key (node or creative image map) over \(SelectDecodeLimits.maxImageKeyLength) bytes"
            case .imageKeyLookupWork(let limit):
                return "data image key lookups over \(limit) in a placement"
            case .responseImageKeyLookupWork(let limit):
                return "aggregate data image key lookups over \(limit) across response"
            case .placeholderValue:
                return "a placeholder value over \(SelectDecodeLimits.maxPlaceholderValueLength) bytes"
            }
        }
    }

    static func validatePlaceholderValue(_ value: String?) throws -> String? {
        if let value, value.utf8.count > maxPlaceholderValueLength {
            throw Exceeded.placeholderValue
        }
        return value
    }

    static func validatePlaceholderValues(_ values: [String: String]?) throws -> [String: String]? {
        if let values {
            for (key, value) in values where
                key.utf8.count > maxPlaceholderValueLength || value.utf8.count > maxPlaceholderValueLength {
                throw Exceeded.placeholderValue
            }
        }
        return values
    }

    static let dataSchemePrefixUTF8 = Array("data:".utf8)
    static let dataImagePrefixUTF8 = Array("data:image/".utf8)
    static let base64MarkerUTF8 = Array(";base64".utf8)

    static func asciiCaseInsensitivePrefixEnd(
        in utf8: Substring.UTF8View,
        matching lowercaseASCII: [UInt8]
    ) -> String.Index? {
        var index = utf8.startIndex
        for expected in lowercaseASCII {
            guard index < utf8.endIndex else { return nil }
            let byte = utf8[index]
            let lowered = (byte >= 0x41 && byte <= 0x5A) ? (byte | 0x20) : byte
            guard lowered == expected else { return nil }
            index = utf8.index(after: index)
        }
        return index
    }

    static func containsASCIICaseInsensitive(
        _ needle: [UInt8],
        in haystack: Substring.UTF8View
    ) -> Bool {
        guard !needle.isEmpty else { return true }
        var start = haystack.startIndex
        while start < haystack.endIndex {
            var cursor = start
            var matched = true
            for expected in needle {
                guard cursor < haystack.endIndex else {
                    return false
                }
                let byte = haystack[cursor]
                let lowered = (byte >= 0x41 && byte <= 0x5A) ? (byte | 0x20) : byte
                if lowered != expected {
                    matched = false
                    break
                }
                cursor = haystack.index(after: cursor)
            }
            if matched {
                return true
            }
            start = haystack.index(after: start)
        }
        return false
    }

    static func hasASCIICaseInsensitiveSuffix(
        _ suffix: [UInt8],
        in utf8: Substring.UTF8View
    ) -> Bool {
        guard utf8.count >= suffix.count else { return false }
        var index = utf8.index(utf8.endIndex, offsetBy: -suffix.count)
        for expected in suffix {
            let byte = utf8[index]
            let lowered = (byte >= 0x41 && byte <= 0x5A) ? (byte | 0x20) : byte
            guard lowered == expected else { return false }
            index = utf8.index(after: index)
        }
        return true
    }

    static func validateImageURLValue(_ value: String?) throws -> String? {
        try validateImageURLWithUnits(value).url
    }

    static func validateImageURLWithUnits(_ value: String?) throws -> (url: String?, inlineImageUnits: Int) {
        guard let value else { return (nil, 0) }
        let byteCount = value.utf8.count
        if byteCount <= maxPlaceholderValueLength {
            if value.isEmpty {
                return ("", 0)
            }
            let whitespace = CharacterSet.whitespacesAndNewlines
            guard let start = value.unicodeScalars.firstIndex(where: { !whitespace.contains($0) }) else {
                return ("", 0)
            }
            return (value, SelectSchemaParsing.inlineImageUnits(for: value, firstNonWhitespace: start))
        }
        guard let start = boundedFirstNonWhitespaceIndex(in: value, maxBytes: maxPlaceholderValueLength) else {
            throw Exceeded.placeholderValue
        }
        let trimmedStart = value[start...]
        guard let prefixEnd = asciiCaseInsensitivePrefixEnd(
            in: trimmedStart.utf8,
            matching: dataImagePrefixUTF8
        ) else {
            throw Exceeded.placeholderValue
        }
        // Oversized or malformed inline `data:image/` URIs drop only this image field so a single
        // oversized variant (for example a dark-mode image in light mode) does not drop the placement.
        guard byteCount <= maxImageDataURILength,
              let end = value.unicodeScalars.lastIndex(where: { !$0.properties.isWhitespace })
        else {
            return (nil, 0)
        }
        let endExclusive = value.unicodeScalars.index(after: end)
        let trimmed = value[start..<endExclusive]
        guard isValidInLimitImageDataURI(trimmed, afterPrefix: prefixEnd) else {
            return (nil, 0)
        }
        return (value, SelectSchemaParsing.inlineImageUnits(forDataImageByteCount: byteCount))
    }

    private static func boundedFirstNonWhitespaceIndex(in value: String, maxBytes: Int) -> String.Index? {
        let scalars = value.unicodeScalars
        var index = scalars.startIndex
        var scannedBytes = 0
        while index < scalars.endIndex {
            let scalar = scalars[index]
            if !scalar.properties.isWhitespace {
                return index
            }
            scannedBytes += scalar.utf8.count
            if scannedBytes > maxBytes {
                return nil
            }
            index = scalars.index(after: index)
        }
        return nil
    }

    private static func isValidInLimitImageDataURI(
        _ trimmed: Substring,
        afterPrefix prefixEnd: Substring.Index
    ) -> Bool {
        let afterPrefixUTF8 = trimmed[prefixEnd...].utf8
        guard let commaIndex = afterPrefixUTF8.firstIndex(of: UInt8(ascii: ",")) else {
            return false
        }
        let headerUTF8 = trimmed[prefixEnd..<commaIndex].utf8
        let payloadStartIndex = afterPrefixUTF8.index(after: commaIndex)
        let payload = trimmed[payloadStartIndex...]
        if containsASCIICaseInsensitive(base64MarkerUTF8, in: headerUTF8) {
            guard headerUTF8.count > base64MarkerUTF8.count,
                  hasASCIICaseInsensitiveSuffix(base64MarkerUTF8, in: headerUTF8)
            else {
                return false
            }
            guard let payloadStart = payload.unicodeScalars.firstIndex(where: { !$0.properties.isWhitespace }) else {
                return false
            }
            let trimmedPayload = payload[payloadStart...]
            return trimmedPayload.utf8.count <= maxImageDataURIPayloadBytes
        }
        guard let firstHeaderByte = headerUTF8.first,
              firstHeaderByte != UInt8(ascii: ";")
        else { return false }
        return !payload.utf8.isEmpty && payload.utf8.count <= maxImageDataURIPayloadBytes
    }
}

extension KeyedDecodingContainer {
    func decodeBoundedPlaceholderIfPresent(forKey key: Key) throws -> String? {
        try SelectDecodeLimits.validatePlaceholderValue(try decodeIfPresent(String.self, forKey: key))
    }

    func decodeBoundedPlaceholderDictionaryIfPresent(forKey key: Key) throws -> [String: String]? {
        try SelectDecodeLimits.validatePlaceholderValues(try decodeIfPresent([String: String].self, forKey: key))
    }

    func decodeBoundedImageURLWithUnitsIfPresent(forKey key: Key) throws -> (url: String?, inlineImageUnits: Int) {
        try SelectDecodeLimits.validateImageURLWithUnits(try decodeIfPresent(String.self, forKey: key))
    }
}

@available(iOS 13, *)
struct SelectPluginConfig: Decodable {
    let slots: [SelectSlot]
    let instanceGuid: String?
    /// Parsed from the `outer_layout_schema` JSON string into the renderer's typed
    /// schema model. Nullable.
    let outerLayoutSchema: OuterLayoutSchemaNetworkModel?
    let expandedLayoutCost: Int
    let dropdownOptionWork: Int
    let token: String?

    enum CodingKeys: String, CodingKey {
        case slots
        case instanceGuid = "instance_guid"
        case outerLayoutSchema = "outer_layout_schema"
        case token
    }

    init(from decoder: Decoder) throws {
        try self.init(from: decoder, responseBudget: nil)
    }

    init(from decoder: Decoder, responseBudget: SelectDecodeLimits.ResponseBudget?) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        var budget = SelectDecodeLimits.schemaByteBudget(from: decoder, responseBudget: responseBudget)
        let placementExpandedLimit = SelectDecodeLimits.expandedLayoutCostLimit(from: decoder)
        let limit = responseBudget.map {
            min(placementExpandedLimit, $0.remainingExpandedLayoutCost)
        } ?? placementExpandedLimit
        let placementDropdownLimit = SelectDecodeLimits.dropdownOptionWorkLimit(from: decoder)
        let dropdownWorkLimit = responseBudget.map {
            min(placementDropdownLimit, $0.remainingDropdownOptionWork)
        } ?? placementDropdownLimit

        func mapResponseLimitError(_ error: SelectDecodeLimits.Exceeded) -> SelectDecodeLimits.Exceeded {
            guard let responseBudget else { return error }
            switch error {
            case let .expandedLayoutNodes(count, distributions, exceededLimit)
                where limit < placementExpandedLimit && exceededLimit == limit:
                if count > placementExpandedLimit {
                    return .expandedLayoutNodes(
                        count: count,
                        distributions: distributions,
                        limit: placementExpandedLimit
                    )
                }
                return .responseExpandedLayoutNodes(
                    count: SelectDecodeLimits.expandedCost(responseBudget.spentExpandedLayoutCost, units: count),
                    limit: responseBudget.maxExpandedLayoutCost
                )
            case let .dropdownOptionWork(count, distributions, exceededLimit)
                where dropdownWorkLimit < placementDropdownLimit && exceededLimit == dropdownWorkLimit:
                if count > placementDropdownLimit {
                    return .dropdownOptionWork(
                        count: count,
                        distributions: distributions,
                        limit: placementDropdownLimit
                    )
                }
                return .responseDropdownOptionWork(
                    count: SelectDecodeLimits.expandedCost(responseBudget.spentDropdownOptionWork, units: count),
                    limit: responseBudget.maxDropdownOptionWork
                )
            default:
                return error
            }
        }

        do {
            let outerSchema = try container.decodeIfPresent(String.self, forKey: .outerLayoutSchema)
            try budget.charge(outerSchema?.utf8.count ?? 0)
            let decodedOuter = try SelectSchemaParsing.decodeOuterLayout(outerSchema, limit: limit)
            let breakpointCount = decodedOuter?.schema.breakpoints?.count ?? 0
            let rendersSlots = decodedOuter?.rendersSlots ?? false
            let hasStaticOuterLayout = decodedOuter?.hasLayout == true && !rendersSlots
            let checkSlotExpandedLimit = !hasStaticOuterLayout
            let slotExpandedLimit = rendersSlots ? limit : placementExpandedLimit
            var decodedSlots: [SelectSlot] = []
            var slotExpansions: [LayoutExpansion] = []
            // Defaults `slots` to an empty list when the key is absent or null.
            if container.contains(.slots), !(try container.decodeNil(forKey: .slots)) {
                var slotsContainer = try container.nestedUnkeyedContainer(forKey: .slots)
                while !slotsContainer.isAtEnd {
                    guard decodedSlots.count < SelectDecodeLimits.maxSlotCount else {
                        throw SelectDecodeLimits.Exceeded.slots
                    }
                    // Skip expanded budget enforcement for unused slots on a static outer layout
                    // that has no distribution to render them.
                    var slot = try SelectSlot(
                        from: slotsContainer.superDecoder(),
                        budget: &budget,
                        checkExpandedLimit: checkSlotExpandedLimit,
                        expandedLayoutCostLimit: slotExpandedLimit,
                        breakpointCount: breakpointCount
                    )
                    if rendersSlots, let expansion = slot.layoutVariant?.layoutExpansion {
                        slotExpansions.append(expansion)
                    }
                    slot.layoutVariant?.layoutExpansion = nil
                    decodedSlots.append(slot)
                }
            }
            slots = decodedSlots
            instanceGuid = try container.decodeIfPresent(String.self, forKey: .instanceGuid)
            token = try container.decodeIfPresent(String.self, forKey: .token)
            let outer = try decodedOuter.map {
                try SelectSchemaParsing.finalizeOuterLayout(
                    $0,
                    slots: decodedSlots,
                    slotExpansions: slotExpansions,
                    limit: limit,
                    dropdownWorkLimit: dropdownWorkLimit
                )
            }
            outerLayoutSchema = outer?.schema
            expandedLayoutCost = outer?.cost ?? 0
            dropdownOptionWork = outer?.dropdownOptionWork ?? 0
        } catch let error as SelectDecodeLimits.Exceeded {
            throw mapResponseLimitError(error)
        }
    }
}

@available(iOS 13, *)
struct SelectSlot: Decodable {
    let instanceGuid: String?
    var layoutVariant: SelectLayoutVariant?
    let offer: SelectOffer?
    let token: String?

    enum CodingKeys: String, CodingKey {
        case instanceGuid = "instance_guid"
        case layoutVariant = "layout_variant"
        case offer
        case token
    }

    init(from decoder: Decoder) throws {
        var budget = SelectDecodeLimits.schemaByteBudget(from: decoder)
        try self.init(from: decoder, budget: &budget)
    }

    init(
        from decoder: Decoder,
        budget: inout SelectDecodeLimits.SchemaByteBudget,
        checkExpandedLimit: Bool = true,
        expandedLayoutCostLimit: Int? = nil,
        breakpointCount: Int = 0
    ) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        instanceGuid = try container.decodeIfPresent(String.self, forKey: .instanceGuid)
        // Decode the offer first: its catalog items and images decide how far the layout variant expands.
        offer = try container.decodeIfPresent(SelectOffer.self, forKey: .offer)
        if container.contains(.layoutVariant), !(try container.decodeNil(forKey: .layoutVariant)) {
            let layoutDecoder = try container.superDecoder(forKey: .layoutVariant)
            layoutVariant = try SelectLayoutVariant(
                from: layoutDecoder,
                offer: offer,
                budget: &budget,
                checkExpandedLimit: checkExpandedLimit,
                expandedLayoutCostLimit: expandedLayoutCostLimit,
                breakpointCount: breakpointCount
            )
        } else {
            layoutVariant = nil
        }
        token = try container.decodeIfPresent(String.self, forKey: .token)
    }
}

@available(iOS 13, *)
struct SelectLayoutVariant {
    let layoutVariantId: String?
    let moduleName: String?
    /// Parsed from the `layout_variant_schema` JSON string into the renderer's
    /// typed `LayoutSchemaModel`. Nullable.
    let layoutVariantSchema: LayoutSchemaModel?
    /// Expanded cost of `layoutVariantSchema` for the slot's offer, or 0 when it is absent.
    /// Text contributes to the placement limit only if a distribution renders the slot.
    var layoutVariantCost: Int {
        fallbackDropdowns.reduce(baseCost) {
            $1.addingCost(to: $0, offer: SelectSchemaParsing.DropdownOfferCost.none)
        }
    }
    var hasFallbackDropdowns: Bool { !fallbackDropdowns.isEmpty }
    let canSetFallbackDropdownOffer: Bool
    var layoutExpansion: LayoutExpansion?
    private let baseCost: Int
    private let baseDropdownOptionWork: Int
    private let fallbackDropdowns: [SelectSchemaParsing.FallbackDropdownText]

    func cost(fallbackOffer: SelectSchemaParsing.FallbackOfferText?) -> Int {
        fallbackOffer.map { offer in
            fallbackDropdowns.reduce(baseCost) { $1.addingCost(to: $0, offer: offer) }
        } ?? baseCost
    }

    func dropdownOptionWork(fallbackOffer: SelectSchemaParsing.FallbackOfferText?) -> Int {
        fallbackOffer.map { offer in
            fallbackDropdowns.reduce(baseDropdownOptionWork) { $1.addingWork(to: $0, offer: offer) }
        } ?? baseDropdownOptionWork
    }

    enum CodingKeys: String, CodingKey {
        case layoutVariantId = "layout_variant_id"
        case moduleName = "module_name"
        case layoutVariantSchema = "layout_variant_schema"
    }

    init(
        from decoder: Decoder,
        offer: SelectOffer?,
        budget: inout SelectDecodeLimits.SchemaByteBudget,
        checkExpandedLimit: Bool = true,
        expandedLayoutCostLimit: Int? = nil,
        breakpointCount: Int = 0
    ) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        layoutVariantId = try container.decodeIfPresent(String.self, forKey: .layoutVariantId)
        moduleName = try container.decodeIfPresent(String.self, forKey: .moduleName)
        let schema = try container.decodeIfPresent(String.self, forKey: .layoutVariantSchema)
        try budget.charge(schema?.utf8.count ?? 0)
        let limit = expandedLayoutCostLimit ?? SelectDecodeLimits.expandedLayoutCostLimit(from: decoder)
        let variant = try SelectSchemaParsing.decodeLayoutVariantSchema(
            schema,
            offer: offer,
            limit: limit,
            budget: &budget,
            checkExpandedLimit: checkExpandedLimit,
            breakpointCount: breakpointCount
        )
        layoutVariantSchema = variant?.schema
        baseCost = variant?.cost ?? 0
        baseDropdownOptionWork = variant?.dropdownOptionWork ?? 0
        fallbackDropdowns = variant?.fallbackDropdowns ?? []
        canSetFallbackDropdownOffer = variant?.canSetFallbackDropdownOffer ?? false
        layoutExpansion = variant?.expansion
    }
}

struct SelectOffer: Decodable {
    let campaignId: String?
    let creative: SelectCreative?
    let catalogItems: [SelectCatalogItem]?
    let catalogItemGroup: SelectCatalogItemGroup?
    let transactionData: SelectTransactionData?
    let accountId: String?
    let catalogItemResponseAction: String?

    enum CodingKeys: String, CodingKey {
        case campaignId = "campaign_id"
        case creative
        case catalogItems = "catalog_items"
        case catalogItemGroup = "catalog_item_group"
        case transactionData = "transaction_data"
        case accountId = "account_id"
        case catalogItemResponseAction = "catalog_item_response_action"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        campaignId = try container.decodeIfPresent(String.self, forKey: .campaignId)
        creative = try container.decodeIfPresent(SelectCreative.self, forKey: .creative)
        // Stop at the cap before decoding the rest: an empty object is a valid catalog item.
        if container.contains(.catalogItems), !(try container.decodeNil(forKey: .catalogItems)) {
            var itemsContainer = try container.nestedUnkeyedContainer(forKey: .catalogItems)
            var items: [SelectCatalogItem] = []
            while !itemsContainer.isAtEnd {
                guard items.count < SelectDecodeLimits.maxCatalogItemCount else {
                    throw SelectDecodeLimits.Exceeded.catalogItems
                }
                items.append(try itemsContainer.decode(SelectCatalogItem.self))
            }
            catalogItems = items
        } else {
            catalogItems = nil
        }
        catalogItemGroup = try container.decodeIfPresent(SelectCatalogItemGroup.self, forKey: .catalogItemGroup)
        transactionData = try container.decodeIfPresent(SelectTransactionData.self, forKey: .transactionData)
        accountId = try container.decodeIfPresent(String.self, forKey: .accountId)
        catalogItemResponseAction = try container.decodeIfPresent(String.self, forKey: .catalogItemResponseAction)
    }
}

struct SelectCreative: Decodable {
    let referralCreativeId: String?
    let instanceGuid: String?
    let token: String?
    let responseOptionsMap: [String: SelectResponseOption]?
    let copy: [String: String]?
    let images: [String: SelectImage]?
    let links: [String: SelectLink]?
    let icons: [String: SelectIcon]?

    enum CodingKeys: String, CodingKey {
        case referralCreativeId = "referral_creative_id"
        case instanceGuid = "instance_guid"
        case token
        case responseOptionsMap = "response_options_map"
        case copy
        case images
        case links
        case icons
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        referralCreativeId = try container.decodeBoundedPlaceholderIfPresent(forKey: .referralCreativeId)
        instanceGuid = try container.decodeBoundedPlaceholderIfPresent(forKey: .instanceGuid)
        token = try container.decodeBoundedPlaceholderIfPresent(forKey: .token)
        responseOptionsMap = try container.decodeIfPresent([String: SelectResponseOption].self, forKey: .responseOptionsMap)
        copy = try container.decodeBoundedPlaceholderDictionaryIfPresent(forKey: .copy)
        images = try container.decodeIfPresent([String: SelectImage].self, forKey: .images)
        links = try container.decodeIfPresent([String: SelectLink].self, forKey: .links)
        icons = try container.decodeIfPresent([String: SelectIcon].self, forKey: .icons)
    }
}

struct SelectResponseOption: Decodable, Equatable {
    let id: String?
    let action: String?
    let instanceGuid: String?
    let token: String?
    let signalType: String?
    let shortLabel: String?
    let longLabel: String?
    let shortSuccessLabel: String?
    let isPositive: Bool
    let url: String?
    let ignoreBranch: Bool?
    let urlBehavior: String?

    var creativeResponseKey: BNFNamespace.CreativeResponseKey { isPositive ? .positive : .negative }

    enum CodingKeys: String, CodingKey {
        case id
        case action
        case instanceGuid = "instance_guid"
        case token
        case signalType = "signal_type"
        case shortLabel = "short_label"
        case longLabel = "long_label"
        case shortSuccessLabel = "short_success_label"
        case isPositive = "is_positive"
        case url
        case ignoreBranch = "ignore_branch"
        case urlBehavior = "url_behavior"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeBoundedPlaceholderIfPresent(forKey: .id)
        action = try container.decodeBoundedPlaceholderIfPresent(forKey: .action)
        instanceGuid = try container.decodeBoundedPlaceholderIfPresent(forKey: .instanceGuid)
        token = try container.decodeBoundedPlaceholderIfPresent(forKey: .token)
        signalType = try container.decodeBoundedPlaceholderIfPresent(forKey: .signalType)
        shortLabel = try container.decodeBoundedPlaceholderIfPresent(forKey: .shortLabel)
        longLabel = try container.decodeBoundedPlaceholderIfPresent(forKey: .longLabel)
        shortSuccessLabel = try container.decodeBoundedPlaceholderIfPresent(forKey: .shortSuccessLabel)
        // Defaults `is_positive` to false when absent.
        isPositive = try container.decodeIfPresent(Bool.self, forKey: .isPositive) ?? false
        url = try container.decodeBoundedPlaceholderIfPresent(forKey: .url)
        ignoreBranch = try container.decodeIfPresent(Bool.self, forKey: .ignoreBranch)
        urlBehavior = try container.decodeBoundedPlaceholderIfPresent(forKey: .urlBehavior)
    }
}

struct SelectImage: Decodable, Equatable {
    let light: String?
    let dark: String?
    let alt: String?
    let title: String?
    let inlineImageUnits: Int

    enum CodingKeys: String, CodingKey {
        case light, dark, alt, title
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedLight = try container.decodeBoundedImageURLWithUnitsIfPresent(forKey: .light)
        let decodedDark = try container.decodeBoundedImageURLWithUnitsIfPresent(forKey: .dark)
        light = decodedLight.url
        dark = decodedDark.url
        alt = try container.decodeBoundedPlaceholderIfPresent(forKey: .alt)
        title = try container.decodeBoundedPlaceholderIfPresent(forKey: .title)
        if let light, let dark, decodedLight.inlineImageUnits > 0, light == dark {
            inlineImageUnits = decodedLight.inlineImageUnits
        } else {
            inlineImageUnits = SelectDecodeLimits.expandedCost(
                decodedLight.inlineImageUnits,
                units: decodedDark.inlineImageUnits
            )
        }
    }
}

struct SelectLink: Decodable {
    let url: String?
    let title: String?

    enum CodingKeys: String, CodingKey {
        case url, title
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        url = try container.decodeBoundedPlaceholderIfPresent(forKey: .url)
        title = try container.decodeBoundedPlaceholderIfPresent(forKey: .title)
    }
}

struct SelectIcon: Decodable {
    let name: String?

    enum CodingKeys: String, CodingKey {
        case name
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decodeBoundedPlaceholderIfPresent(forKey: .name)
    }
}

/// A group of catalog items with selectable attributes (e.g. size / colour).
/// Mirrors the backend `catalog_item_group`; maps to the renderer's ``CatalogItemGroup``.
struct SelectCatalogItemGroup: Decodable {
    let groupId: String?
    let catalogItemIds: [String]?
    let attributes: [SelectCatalogItemGroupAttribute]?
    let metadata: [String: String]?

    enum CodingKeys: String, CodingKey {
        case groupId = "group_id"
        case catalogItemIds = "catalog_item_ids"
        case attributes
        case metadata
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        groupId = try container.decodeIfPresent(String.self, forKey: .groupId)
        catalogItemIds = try container.decodeBoundedArrayIfPresent(
            String.self,
            forKey: .catalogItemIds,
            limit: SelectDecodeLimits.maxCatalogItemGroupIdCount,
            exceeded: .catalogItemGroup
        )
        attributes = try container.decodeBoundedArrayIfPresent(
            SelectCatalogItemGroupAttribute.self,
            forKey: .attributes,
            limit: SelectDecodeLimits.maxCatalogItemGroupAttributeCount,
            exceeded: .catalogItemGroup
        )
        metadata = try container.decodeIfPresent([String: String].self, forKey: .metadata)
    }
}

struct SelectCatalogItemGroupAttribute: Decodable {
    let attributeId: String?
    let label: String?
    let options: [SelectCatalogItemGroupOption]?
    let metadata: [String: String]?

    enum CodingKeys: String, CodingKey {
        case attributeId = "attribute_id"
        case label
        case options
        case metadata
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        attributeId = try container.decodeIfPresent(String.self, forKey: .attributeId)
        label = try container.decodeIfPresent(String.self, forKey: .label)
        options = try container.decodeBoundedArrayIfPresent(
            SelectCatalogItemGroupOption.self,
            forKey: .options,
            limit: SelectDecodeLimits.maxCatalogItemGroupOptionCount,
            exceeded: .catalogItemGroup
        )
        metadata = try container.decodeIfPresent([String: String].self, forKey: .metadata)
    }
}

struct SelectCatalogItemGroupOption: Decodable {
    let label: String?
    let catalogItemIds: [String]?
    let metadata: [String: String]?

    enum CodingKeys: String, CodingKey {
        case label
        case catalogItemIds = "catalog_item_ids"
        case metadata
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        label = try container.decodeIfPresent(String.self, forKey: .label)
        catalogItemIds = try container.decodeBoundedArrayIfPresent(
            String.self,
            forKey: .catalogItemIds,
            limit: SelectDecodeLimits.maxCatalogItemGroupIdCount,
            exceeded: .catalogItemGroup
        )
        metadata = try container.decodeIfPresent([String: String].self, forKey: .metadata)
    }
}

private extension KeyedDecodingContainer {
    func decodeBoundedArrayIfPresent<T: Decodable>(
        _ type: T.Type,
        forKey key: Key,
        limit: Int,
        exceeded: SelectDecodeLimits.Exceeded
    ) throws -> [T]? {
        guard contains(key), !(try decodeNil(forKey: key)) else { return nil }
        var arrayContainer = try nestedUnkeyedContainer(forKey: key)
        if let count = arrayContainer.count, count > limit {
            throw exceeded
        }
        var values: [T] = []
        while !arrayContainer.isAtEnd {
            guard values.count < limit else { throw exceeded }
            values.append(try arrayContainer.decode(T.self))
        }
        return values
    }
}

/// Partner-supplied transaction context on an offer (billing / shipping /
/// supported payment methods). Mirrors the backend `transaction_data`; maps to
/// the renderer's ``TransactionData``.
struct SelectTransactionData: Decodable {
    let shippingAddress: SelectAddress?
    let billingAddress: SelectAddress?
    let paymentType: String?
    let supportedPaymentMethods: [SelectPaymentMethod]?
    let isPartnerManagedPurchase: Bool?
    let partnerPaymentReference: String?
    let confirmationRef: String?
    let metadata: [String: String]?

    enum CodingKeys: String, CodingKey {
        case shippingAddress = "shipping_address"
        case billingAddress = "billing_address"
        case paymentType = "payment_type"
        case supportedPaymentMethods = "supported_payment_methods"
        case isPartnerManagedPurchase = "is_partner_managed_purchase"
        case partnerPaymentReference = "partner_payment_reference"
        case confirmationRef = "confirmation_ref"
        case metadata
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        shippingAddress = try container.decodeIfPresent(SelectAddress.self, forKey: .shippingAddress)
        billingAddress = try container.decodeIfPresent(SelectAddress.self, forKey: .billingAddress)
        paymentType = try container.decodeBoundedPlaceholderIfPresent(forKey: .paymentType)
        supportedPaymentMethods = try container.decodeIfPresent([SelectPaymentMethod].self, forKey: .supportedPaymentMethods)
        isPartnerManagedPurchase = try container.decodeIfPresent(Bool.self, forKey: .isPartnerManagedPurchase)
        partnerPaymentReference = try container.decodeBoundedPlaceholderIfPresent(forKey: .partnerPaymentReference)
        confirmationRef = try container.decodeBoundedPlaceholderIfPresent(forKey: .confirmationRef)
        metadata = try container.decodeBoundedPlaceholderDictionaryIfPresent(forKey: .metadata)
    }
}

struct SelectAddress: Decodable {
    let name: String?
    let address1: String?
    let address2: String?
    let city: String?
    let state: String?
    let stateCode: String?
    let country: String?
    let countryCode: String?
    let zip: String?

    enum CodingKeys: String, CodingKey {
        case name
        case address1
        case address2
        case city
        case state
        case stateCode = "state_code"
        case country
        case countryCode = "country_code"
        case zip
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decodeBoundedPlaceholderIfPresent(forKey: .name)
        address1 = try container.decodeBoundedPlaceholderIfPresent(forKey: .address1)
        address2 = try container.decodeBoundedPlaceholderIfPresent(forKey: .address2)
        city = try container.decodeBoundedPlaceholderIfPresent(forKey: .city)
        state = try container.decodeBoundedPlaceholderIfPresent(forKey: .state)
        stateCode = try container.decodeBoundedPlaceholderIfPresent(forKey: .stateCode)
        country = try container.decodeBoundedPlaceholderIfPresent(forKey: .country)
        countryCode = try container.decodeBoundedPlaceholderIfPresent(forKey: .countryCode)
        zip = try container.decodeBoundedPlaceholderIfPresent(forKey: .zip)
    }
}

struct SelectPaymentMethod: Decodable {
    let type: String?

    enum CodingKeys: String, CodingKey {
        case type
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        type = try container.decodeBoundedPlaceholderIfPresent(forKey: .type)
    }
}

/// Token lookup for a trackable entity, echoed back on events. Exposed so the
/// Rokt SDK can forward real-time events from ``RoktUXParseResult/response``.
public struct SelectEventDataEntry: Decodable {
    public let token: String
    public let events: [String: SelectRealTimeEvent]?
}

/// A pre-serialized real-time event payload, keyed by signal type.
public struct SelectRealTimeEvent: Decodable {
    public let eventType: String?
    public let payload: String?

    enum CodingKeys: String, CodingKey {
        case eventType = "event_type"
        case payload
    }
}
