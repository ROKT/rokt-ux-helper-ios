import Foundation

/// Text operations belong to one namespace/key alternative, not its fallback literal.
enum BNFTextOperation: Equatable {
    case sliceCharacters(Int)
    case invalid

    init(_ expression: String) {
        let prefix = "sliceText[Chars,"
        guard expression.hasPrefix(prefix), expression.hasSuffix("]") else {
            self = .invalid
            return
        }
        let argument = expression.dropFirst(prefix.count).dropLast()
        guard !argument.isEmpty,
              argument.allSatisfy({ $0.isASCII && $0.isNumber }),
              let count = Int(argument) else {
            self = .invalid
            return
        }
        self = .sliceCharacters(count)
    }

    func apply(to value: String, maxLength: Int = BNFExpansionLimits.maxExpandedLength) throws -> String {
        switch self {
        case .sliceCharacters(let count):
            // Match PlaceholderPredicateResolver's String.count, including joined emoji.
            return Self.slicePrefix(of: value, count: count, maxUTF16Length: maxLength)
        case .invalid:
            throw BNFPlaceholderError.invalidTextOperation
        }
    }

    /// Slices at most `count` characters in one bounded pass, bounding scalar consumption before
    /// constructing the sliced string so an oversized composed character cannot scan past
    /// `maxUTF16Length` UTF-16 code units while callers still observe overflow and report truncation.
    static func slicePrefix(of value: String, count: Int, maxUTF16Length: Int) -> String {
        guard count > 0, !value.isEmpty else { return "" }
        let scalars = value.unicodeScalars
        var scalarEnd = scalars.startIndex
        var scalarUTF16 = 0
        while scalarEnd < scalars.endIndex {
            scalarUTF16 += scalars[scalarEnd].utf16.count
            scalarEnd = scalars.index(after: scalarEnd)
            if scalarUTF16 > maxUTF16Length { break }
        }
        // Materialize an owned String when cutting on a scalar boundary: on iOS 15's Swift
        // runtime, Substring.index(after:) can step past a non-character-aligned endIndex.
        let bounded = scalarEnd == scalars.endIndex
            ? value
            : String(String.UnicodeScalarView(scalars[..<scalarEnd]))
        var index = bounded.startIndex
        var taken = 0
        while index < bounded.endIndex && taken < count {
            index = bounded.index(after: index)
            taken += 1
        }
        return String(bounded[..<index])
    }
}

extension BNFKeyAndNamespace {
    func applyingTextOperations(to value: String, maxLength: Int = BNFExpansionLimits.maxExpandedLength) throws -> String {
        var minSliceCount: Int?
        for operation in textOperations {
            switch operation {
            case .sliceCharacters(let count):
                minSliceCount = minSliceCount.map { min($0, count) } ?? count
            case .invalid:
                throw BNFPlaceholderError.invalidTextOperation
            }
        }
        guard let minSliceCount else { return value }
        return BNFTextOperation.slicePrefix(of: value, count: minSliceCount, maxUTF16Length: maxLength)
    }
}
