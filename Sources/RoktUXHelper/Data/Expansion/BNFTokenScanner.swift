import Foundation

/// Locates the placeholders a `BNFPlaceholder` pattern matches and reports, for each one, the span
/// of the whole token — `%^`, the chain, and `^%` — so callers can splice a replacement in by
/// position instead of searching for the token text.
enum BNFTokenScanner {

    struct Token {
        /// The property chain between the delimiters, as the pattern matched it.
        let chain: String
        /// The span of `%^` + `chain` + `^%`, in UTF-16 offsets into the scanned text.
        let tokenRange: NSRange
        /// False when this token's span overlaps the previous token's — two placeholders sharing
        /// a delimiter character, since the pattern's delimiters are lookarounds and are not
        /// consumed. The default splice policy reserves the shared character for the earlier token.
        /// The overlapping chain must still be evaluated so a mandatory placeholder can fail loud.
        let isSpliceable: Bool
    }

    struct Scan {
        /// At most `limit` tokens, in reading order.
        let tokens: [Token]
        /// UTF-16 cutoff that preserves the last retained token's delimiter, if the count exceeds `limit`.
        let overflowLocation: Int?
    }

    /// - Returns: every token `regex` matches in `text`, in reading order.
    ///
    /// The pattern's delimiters are lookarounds, so they are not consumed and the `%` that closes
    /// one token can also open the next: `%^a^%^b^%` matches twice over spans that share that
    /// character. Splicing both would combine overlapping ranges of a string whose length changes
    /// as it is edited, so only the first of an overlapping pair is `isSpliceable`. The rest of
    /// that pair is still returned so callers can validate it or use an unconsumed delimiter.
    static func tokens(in text: String, matching regex: NSRegularExpression) -> [Token] {
        scan(text, matching: regex, limit: .max).tokens
    }

    /// Returns at most `limit` tokens and stops matching as soon as one more is found, so the
    /// cost of a scan is bounded by `limit` rather than by how many placeholders the text holds.
    static func scan(_ text: String, matching regex: NSRegularExpression, limit: Int) -> Scan {
        let searchRange = NSRange(text.startIndex..<text.endIndex, in: text)
        let startLength = BNFSeparator.startDelimiter.utf16Count
        let endLength = BNFSeparator.endDelimiter.utf16Count

        var tokens: [Token] = []
        var nextSpliceableStart = 0
        var overflowLocation: Int?

        regex.enumerateMatches(in: text, options: [], range: searchRange) { match, _, stop in
            guard let match else { return }
            let tokenRange = NSRange(location: match.range.location - startLength,
                                     length: match.range.length + startLength + endLength)
            guard NSMaxRange(tokenRange) <= searchRange.length,
                  let chainRange = Range(match.range, in: text)
            else { return }

            guard tokens.count < limit else {
                let lastTokenEnd = tokens.last.map { NSMaxRange($0.tokenRange) } ?? 0
                overflowLocation = max(tokenRange.location, lastTokenEnd)
                stop.pointee = true
                return
            }

            let isSpliceable = tokenRange.location >= nextSpliceableStart
            if isSpliceable {
                nextSpliceableStart = NSMaxRange(tokenRange)
            }

            tokens.append(Token(chain: String(text[chainRange]), tokenRange: tokenRange, isSpliceable: isSpliceable))
        }

        return Scan(tokens: tokens, overflowLocation: overflowLocation)
    }
}
