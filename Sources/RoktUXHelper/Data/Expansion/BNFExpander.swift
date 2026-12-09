import Foundation

enum BNFExpansionLimits {
    /// Placeholders resolved in one pass over a text; text from the first placeholder past this is dropped.
    static let maxPlaceholderCount = 256
    /// UTF-16 length one pass may grow a text to. A template already longer than this is never cut.
    static let maxExpandedLength = 65_536
}

/// The one place text placeholders are substituted. Every mapper and resolver goes through it so
/// that each pass is single-pass and bounded:
///
/// - Each token is resolved once, left to right, and the resolved value is copied into the output
///   as-is. A value that itself contains `%^…^%` is never rescanned by the same pass, so a server
///   value cannot expand itself.
/// - At most `maxPlaceholders` tokens are resolved. Text from the next token on is dropped.
/// - The output stops at `max(maxLength, input length)` UTF-16 units, cut on a character boundary.
///
/// A capped pass keeps what it produced and reports why in `truncation`, so the caller can send a
/// diagnostic instead of showing a blank line.
enum BNFExpander {

    enum Truncation: String, Equatable {
        case placeholderCount
        case expandedLength
    }

    static let standardRegex: NSRegularExpression? = try? NSRegularExpression(pattern: BNFPlaceholder.expression)
    static let deferredRegex: NSRegularExpression? = try? NSRegularExpression(pattern: BNFPlaceholder.deferredExpression)

    struct Result: Equatable {
        let text: String
        let truncation: Truncation?
    }

    /// - Parameters:
    ///   - replaceAfterUnresolvedOverlap: Allows a token to use a shared delimiter when the preceding
    ///     token was left literal. Preserves the behavior of plain-text passes that used string replacement.
    ///   - resolve: Called once per scanned token, including overlapping tokens that cannot be spliced.
    ///     Return nil to leave the token as literal text.
    static func expand(
        _ text: String,
        matching regex: NSRegularExpression,
        maxPlaceholders: Int = BNFExpansionLimits.maxPlaceholderCount,
        maxLength: Int = BNFExpansionLimits.maxExpandedLength,
        replaceAfterUnresolvedOverlap: Bool = false,
        resolve: (BNFTokenScanner.Token) throws -> String?
    ) rethrows -> Result {
        let expanded = try expand(NSAttributedString(string: text), matching: regex,
                                  maxPlaceholders: maxPlaceholders, maxLength: maxLength,
                                  replaceAfterUnresolvedOverlap: replaceAfterUnresolvedOverlap, resolve: resolve)
        return Result(text: expanded.text.string, truncation: expanded.truncation)
    }

    /// Same as the `String` form. A replacement takes the attributes of the token's first character.
    static func expand(
        _ text: NSAttributedString,
        matching regex: NSRegularExpression,
        maxPlaceholders: Int = BNFExpansionLimits.maxPlaceholderCount,
        maxLength: Int = BNFExpansionLimits.maxExpandedLength,
        replaceAfterUnresolvedOverlap: Bool = false,
        resolve: (BNFTokenScanner.Token) throws -> String?
    ) rethrows -> (text: NSAttributedString, truncation: Truncation?) {
        let scan = BNFTokenScanner.scan(text.string, matching: regex, limit: maxPlaceholders)
        guard !scan.tokens.isEmpty || scan.overflowLocation != nil else { return (text, nil) }

        let outputLimit = max(maxLength, text.length)
        let output = NSMutableAttributedString()
        var cursor = 0

        for token in scan.tokens {
            let replacement = try resolve(token)
            let location = token.tokenRange.location
            guard let replacement, location >= cursor,
                  token.isSpliceable || replaceAfterUnresolvedOverlap else { continue }
            output.append(text.attributedSubstring(from: NSRange(location: cursor, length: location - cursor)))
            output.append(NSAttributedString(string: replacement, attributes: text.attributes(at: location, effectiveRange: nil)))
            cursor = NSMaxRange(token.tokenRange)
            if output.length > outputLimit { break }
        }

        var truncation: Truncation? = scan.overflowLocation == nil ? nil : .placeholderCount
        if output.length <= outputLimit {
            let end = scan.overflowLocation ?? text.length
            output.append(text.attributedSubstring(from: NSRange(location: cursor, length: end - cursor)))
        }
        if output.length > outputLimit {
            let cut = characterBoundary(atOrBefore: outputLimit, in: output.string as NSString)
            output.deleteCharacters(in: NSRange(location: cut, length: output.length - cut))
            truncation = .expandedLength
        }
        return (output, truncation)
    }

    /// Largest offset <= `limit` that does not split a composed character (an emoji, a base letter
    /// and its combining marks, or a surrogate pair).
    private static func characterBoundary(atOrBefore limit: Int, in text: NSString) -> Int {
        guard limit > 0, limit < text.length else { return min(max(limit, 0), text.length) }
        let character = text.rangeOfComposedCharacterSequence(at: limit)
        return character.location
    }

    /// A shared diagnostic for a capped pass, so every caller reports it the same way.
    static func reportTruncation(_ truncation: Truncation, to service: DiagnosticServicing?) {
        service?.sendDiagnostics(
            message: kValidationErrorCode,
            callStack: "Placeholder expansion truncated: \(truncation.rawValue) limit reached",
            severity: .warning
        )
    }
}
