import Foundation

protocol DataExtracting {
    associatedtype MappingSource: DomainMappingSource

    func extractDataRepresentedBy<T>(
        _ type: T.Type,
        propertyChain: String,
        responseKey: String?,
        from data: MappingSource?
    ) throws -> DataBinding<T>

    func extractDataRepresentedBy<T>(
        _ type: T.Type,
        propertyChain: String,
        responseKey: String?,
        from data: MappingSource?,
        maxExpandedLength: Int
    ) throws -> DataBinding<T>
}

extension DataExtracting {
    func extractDataRepresentedBy<T>(
        _ type: T.Type,
        propertyChain: String,
        responseKey: String?,
        from data: MappingSource?,
        maxExpandedLength: Int
    ) throws -> DataBinding<T> {
        try extractDataRepresentedBy(type, propertyChain: propertyChain, responseKey: responseKey, from: data)
    }
}

enum PlaceholderScalarCoercion {
    static func isCollection(_ value: Any) -> Bool {
        !(value is String) && !(value is Substring) && value is any Collection
    }

    static func isNonEmptyCollection(_ value: Any) -> Bool {
        guard !(value is String), !(value is Substring),
              let collection = value as? any Collection else {
            return false
        }
        return !collection.isEmpty
    }

    static func stringValue(from value: Any) -> String? {
        switch value {
        case let stringValue as String:
            return stringValue
        case let substringValue as Substring:
            return String(substringValue)
        case let decimalValue as Decimal:
            return NSDecimalNumber(decimal: decimalValue).stringValue
        case let boolValue as Bool:
            return String(boolValue)
        case let intValue as Int:
            return String(intValue)
        case let int64Value as Int64:
            return String(int64Value)
        case let int32Value as Int32:
            return String(int32Value)
        case let int16Value as Int16:
            return String(int16Value)
        case let int8Value as Int8:
            return String(int8Value)
        case let uintValue as UInt:
            return String(uintValue)
        case let uint64Value as UInt64:
            return String(uint64Value)
        case let uint32Value as UInt32:
            return String(uint32Value)
        case let uint16Value as UInt16:
            return String(uint16Value)
        case let uint8Value as UInt8:
            return String(uint8Value)
        case let doubleValue as Double:
            return String(doubleValue)
        case let floatValue as Float:
            return String(floatValue)
        default:
            return nil
        }
    }
}

enum DataBinding<T>: Hashable where T: Hashable {
    case value(T)
    case state(T)
}

enum DataBindingStateKeys {
    static let indicatorPosition = "IndicatorPosition"
    static let totalOffers = "TotalOffers"

    static func isIndicatorPosition(_ key: String) -> Bool {
        key.caseInsensitiveCompare(DataBindingStateKeys.indicatorPosition) == .orderedSame
    }

    static func isTotalOffers(_ key: String) -> Bool {
        key.caseInsensitiveCompare(DataBindingStateKeys.totalOffers) == .orderedSame
    }

    static func isValidKey(_ key: String) -> Bool {
        isIndicatorPosition(key) || isTotalOffers(key)
    }
}
