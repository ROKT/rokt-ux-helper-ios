import Combine
import Foundation

enum BNFExpansionLimits {
    /// Placeholders resolved in one pass over a text; text from the first placeholder past this is dropped.
    static let maxPlaceholderCount = 256
    /// UTF-16 length one pass may grow a text to. A template already longer than this is never cut.
    static let maxExpandedLength = 65_536
    /// Maximum `|`-separated alternatives parsed in a single placeholder token.
    static let maxAlternativesPerToken = 16
    /// Maximum `:`-separated text operations parsed on a single placeholder alternative.
    static let maxTextOperationsPerAlternative = 16
    /// Aggregate allowance (in UTF-16 units) for generated text across one placement.
    static let maxPlacementExpandedLength = 1_048_576
    /// Aggregate allowance (in UTF-16 units) for generated text across all placements in one response.
    static let maxResponseExpandedLength = maxPlacementExpandedLength
}

/// Charges live generated growth, not an equal share for each potential text field.
final class BNFPlacementTextBudget {
    private let lock = NSRecursiveLock()
    private let identity = UUID()
    private var remaining: Int
    private var buildingCard: CardReservations?
    private let refunds = PassthroughSubject<Void, Never>()
    private var refundScheduled = false

    init(limit: Int = BNFExpansionLimits.maxPlacementExpandedLength) {
        remaining = limit
    }

    final class CardReservations {
        fileprivate let budgetID: UUID
        fileprivate let parent: CardReservations?
        fileprivate var growth = 0
        fileprivate var retired = false

        fileprivate init(budgetID: UUID, parent: CardReservations?) {
            self.budgetID = budgetID
            self.parent = parent
        }

        fileprivate var isActive: Bool { !retired && parent?.isActive != false }

        fileprivate func adjustGrowth(by delta: Int) {
            growth += delta
            if !retired { parent?.adjustGrowth(by: delta) }
        }
    }

    private enum CardBuildError: Error {
        case unavailableCard
    }

    /// The synchronous build and its reservations run on the same thread. Other threads must
    /// not spend the outgoing card's allowance before the build either commits or rolls back.
    func buildCard<Children>(
        replacing previous: CardReservations? = nil,
        _ build: () throws -> Children
    ) throws -> (Children, CardReservations) {
        lock.lock()
        defer { lock.unlock() }
        if let previous, previous.budgetID != identity || !previous.isActive {
            throw CardBuildError.unavailableCard
        }

        let enclosingCard = buildingCard
        let candidate = CardReservations(budgetID: identity, parent: previous == nil ? enclosingCard : previous?.parent)
        let before = remaining
        buildingCard = candidate
        if let previous { retire(previous) }
        defer {
            buildingCard = enclosingCard
            if remaining > before { scheduleRefund() }
        }

        do {
            return (try build(), candidate)
        } catch {
            retire(candidate)
            if let previous {
                previous.retired = false
                previous.parent?.adjustGrowth(by: previous.growth)
                remaining -= previous.growth
            }
            throw error
        }
    }

    private func retire(_ card: CardReservations) {
        remaining += card.growth
        card.parent?.adjustGrowth(by: -card.growth)
        card.retired = true
    }

    /// Called under `lock`. Coalesce refunds, but never call observers under the lock.
    private func setRemaining(_ next: Int) {
        let refunded = next > remaining
        remaining = next
        if refunded { scheduleRefund() }
    }

    private func scheduleRefund() {
        guard buildingCard == nil, !refundScheduled else { return }
        refundScheduled = true
        DispatchQueue.main.async { [weak self] in self?.publishRefund() }
    }

    private func publishRefund() {
        lock.lock()
        refundScheduled = false
        lock.unlock()
        refunds.send(())
    }

    /// One reservation for the mapper template and another for reactive output. Updating a
    /// reservation replaces its charge; releasing its owner returns the space to the placement.
    final class Reservation {
        fileprivate let budget: BNFPlacementTextBudget
        private let card: CardReservations?
        private var storedGrowth = 0

        fileprivate var isActive: Bool { card?.isActive != false }

        fileprivate var growth: Int {
            get { isActive ? storedGrowth : 0 }
            set {
                card?.adjustGrowth(by: newValue - storedGrowth)
                storedGrowth = newValue
            }
        }

        init(_ budget: BNFPlacementTextBudget) {
            self.budget = budget
            budget.lock.lock()
            card = budget.buildingCard
            budget.lock.unlock()
        }

        deinit {
            budget.lock.lock()
            budget.setRemaining(budget.remaining + growth)
            growth = 0
            budget.lock.unlock()
        }

        var refunds: AnyPublisher<Void, Never> { budget.refunds.eraseToAnyPublisher() }

        /// A snapshot for building a display. Admission must still be checked when it is retained.
        func displayLimit(baseLength: Int, replacing previous: Reservation? = nil) -> Int {
            budget.lock.lock()
            defer { budget.lock.unlock() }
            guard isActive else { return baseLength }
            let available = budget.remaining + growth + (replaceable(previous)?.growth ?? 0)
            return lengthLimit(baseLength: baseLength, available: available)
        }

        /// Replace a display charge only when the entire new representation fits.
        func retainDisplay(length: Int, baseLength: Int, replacing previous: Reservation? = nil) -> Bool {
            let nextGrowth = max(0, length - baseLength)
            budget.lock.lock()
            defer { budget.lock.unlock() }
            guard isActive else { return length <= baseLength }
            let replaced = replaceable(previous)
            let available = budget.remaining + growth + (replaced?.growth ?? 0)
            guard length <= lengthLimit(baseLength: baseLength, available: available) else { return false }
            replaced?.growth = 0
            budget.setRemaining(available - nextGrowth)
            growth = nextGrowth
            return true
        }

        func expansionLimit(baseLength: Int, replacingDisplays displays: [Reservation]) -> Int {
            budget.lock.lock()
            defer { budget.lock.unlock() }
            guard isActive else { return baseLength }
            let available = replaceableDisplays(displays).reduce(budget.remaining + growth) { $0 + $1.growth }
            return lengthLimit(baseLength: baseLength, available: available)
        }

        func expand(
            base: String,
            replacingDisplays displays: [Reservation] = [],
            transferring parent: Reservation? = nil,
            currentText: String? = nil,
            _ expand: (Int) -> BNFExpander.Result
        ) -> BNFExpander.Result {
            let baseLength = base.utf16.count
            budget.lock.lock()
            defer { budget.lock.unlock() }
            guard isActive else { return expand(baseLength) }
            let available = budget.remaining + growth
            let replaced = replaceableDisplays(displays)
            let displayGrowth = replaced.reduce(0) { $0 + $1.growth }
            let transferred = replaceable(parent).flatMap { candidate in
                replaced.contains(where: { $0 === candidate }) ? nil : candidate
            }
            let transferredGrowth = transferred?.growth ?? 0
            let limit = lengthLimit(baseLength: baseLength, available: available + displayGrowth + transferredGrowth)
            let result = expand(limit)
            let nextGrowth = max(0, (result.chargedLength ?? result.text.utf16.count) - baseLength)
            // Repeated state notifications must not borrow the charge for a display that stays live.
            if let currentText, result.text.utf8.elementsEqual(currentText.utf8), nextGrowth <= available {
                budget.setRemaining(available - nextGrowth)
            } else if result.text.isEmpty, result.truncation == .expandedLength {
                // Refused expansion does not take over the parent reservation.
                replaced.forEach { $0.growth = 0 }
                budget.setRemaining(available + displayGrowth - nextGrowth)
            } else {
                replaced.forEach { $0.growth = 0 }
                transferred?.growth = 0
                budget.setRemaining(available + displayGrowth + transferredGrowth - nextGrowth)
            }
            growth = nextGrowth
            return result
        }

        private func replaceableDisplays(_ displays: [Reservation]) -> [Reservation] {
            var seen = Set<ObjectIdentifier>()
            return displays.compactMap { replaceable($0) }.filter { seen.insert(ObjectIdentifier($0)).inserted }
        }

        private func replaceable(_ previous: Reservation?) -> Reservation? {
            guard let previous, previous !== self, previous.budget === budget, previous.card === card else { return nil }
            return previous
        }

        private func lengthLimit(baseLength: Int, available: Int) -> Int {
            baseLength + min(max(0, BNFExpansionLimits.maxExpandedLength - baseLength), available)
        }
    }

    struct Field {
        let template: Reservation
        let runtime: Reservation

        init(_ budget: BNFPlacementTextBudget) {
            template = Reservation(budget)
            runtime = Reservation(budget)
        }

        var chargedGrowth: Int {
            let budget = template.budget
            budget.lock.lock()
            defer { budget.lock.unlock() }
            return template.growth + runtime.growth
        }

        /// The final, non-reactive output replaces both intermediate strings. Keep only
        /// its growth over the authored text, even if one expansion pass shortened it.
        func retainFinalOutput(_ output: String, base: String) {
            let finalGrowth = max(0, output.utf16.count - base.utf16.count)
            let budget = template.budget
            budget.lock.lock()
            defer { budget.lock.unlock() }
            guard template.isActive else { return }
            let chargedGrowth = template.growth + runtime.growth
            let retainedGrowth = min(chargedGrowth, finalGrowth)
            budget.setRemaining(budget.remaining + chargedGrowth - retainedGrowth)
            template.growth = retainedGrowth
            runtime.growth = 0
        }
    }
}

/// The one place text placeholders are substituted. Every mapper and resolver goes through it so
/// that each pass is single-pass and bounded:
///
/// - Each token is resolved once, left to right, and the resolved value is copied into the output
///   as-is. A value that itself contains `%^…^%` is never rescanned by the same pass, so a server
///   value cannot expand itself.
/// - At most `maxPlaceholders` tokens are resolved. Text from the next token on is dropped.
/// - The output fits `max(maxLength, input length)` UTF-16 units by trimming only replacements,
///   on character boundaries. Authored text beyond a length-limited replacement is retained.
///
/// A capped pass reports why in `truncation`, so the caller can send a diagnostic.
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
        let clippedUTF16Ends: Set<Int>
        let chargedLength: Int?

        init(
            text: String,
            truncation: Truncation?,
            clippedUTF16Ends: Set<Int> = [],
            chargedLength: Int? = nil
        ) {
            self.text = text
            self.truncation = truncation
            self.clippedUTF16Ends = clippedUTF16Ends
            self.chargedLength = chargedLength
        }
    }

    private struct Splice {
        let range: NSRange
        let value: String
        let maximumUsableLength: Int?
    }

    private struct Plan {
        let end: Int
        let headroom: Int
        let splices: [Splice]
        let truncation: Truncation?

        var requiresRendering: Bool { !splices.isEmpty || truncation != nil }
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
        let scan = BNFTokenScanner.scan(text, matching: regex, limit: maxPlaceholders)
        guard !scan.tokens.isEmpty || scan.overflowLocation != nil else { return Result(text: text, truncation: nil) }

        let plan = try makePlan(
            textLength: text.utf16.count, scan: scan, maxLength: maxLength,
            replaceAfterUnresolvedOverlap: replaceAfterUnresolvedOverlap, resolve: resolve
        )
        guard plan.requiresRendering else { return Result(text: text, truncation: nil) }
        return renderString(text, plan: plan)
    }

    static func effectiveMaxLength(
        for utf16Length: Int,
        maxLength: Int = BNFExpansionLimits.maxExpandedLength
    ) -> Int {
        max(maxLength, utf16Length)
    }

    static func expandWithScalars<Scalars: Sequence>(
        _ text: String,
        matching regex: NSRegularExpression,
        maxPlaceholders: Int = BNFExpansionLimits.maxPlaceholderCount,
        maxLength: Int = BNFExpansionLimits.maxExpandedLength,
        replaceAfterUnresolvedOverlap: Bool = false,
        resolveScalars: (BNFTokenScanner.Token) throws -> Scalars?
    ) rethrows -> Result where Scalars.Element == Unicode.Scalar {
        let scan = BNFTokenScanner.scan(text, matching: regex, limit: maxPlaceholders)
        guard !scan.tokens.isEmpty || scan.overflowLocation != nil else { return Result(text: text, truncation: nil) }

        let plan = try makeScalarPlan(
            textLength: text.utf16.count, scan: scan, maxLength: maxLength,
            replaceAfterUnresolvedOverlap: replaceAfterUnresolvedOverlap, resolveScalars: resolveScalars
        )
        guard plan.requiresRendering else { return Result(text: text, truncation: nil) }
        return renderString(text, plan: plan)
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
        let plan = try makePlan(
            textLength: text.length, scan: scan, maxLength: maxLength,
            replaceAfterUnresolvedOverlap: replaceAfterUnresolvedOverlap, resolve: resolve
        )
        guard plan.requiresRendering else { return (text, nil) }
        return renderAttributed(text, plan: plan)
    }

    static func expandWithScalars<Scalars: Sequence>(
        _ text: NSAttributedString,
        matching regex: NSRegularExpression,
        maxPlaceholders: Int = BNFExpansionLimits.maxPlaceholderCount,
        maxLength: Int = BNFExpansionLimits.maxExpandedLength,
        replaceAfterUnresolvedOverlap: Bool = false,
        resolveScalars: (BNFTokenScanner.Token) throws -> Scalars?
    ) rethrows -> (text: NSAttributedString, truncation: Truncation?) where Scalars.Element == Unicode.Scalar {
        let scan = BNFTokenScanner.scan(text.string, matching: regex, limit: maxPlaceholders)
        let plan = try makeScalarPlan(
            textLength: text.length, scan: scan, maxLength: maxLength,
            replaceAfterUnresolvedOverlap: replaceAfterUnresolvedOverlap, resolveScalars: resolveScalars
        )
        guard plan.requiresRendering else { return (text, nil) }
        return renderAttributed(text, plan: plan)
    }

    private static func renderString(_ text: String, plan: Plan) -> Result {
        // Scanner offsets are UTF-16 offsets. Advance through the original once and
        // build a plain String without bridging it through attributed storage.
        let utf16 = text.utf16
        var sourceIndex = utf16.startIndex
        var output = ""
        var outputLength = 0
        var clippedEnds = Set<Int>()
        let truncation = render(plan, appendLiteral: { range in
            let end = utf16.index(sourceIndex, offsetBy: range.length)
            if end != sourceIndex {
                output.append(String(decoding: utf16[sourceIndex..<end], as: UTF16.self))
                outputLength += range.length
            }
            sourceIndex = end
        }, appendReplacement: { range, value, length, clipped in
            output.append(value)
            outputLength += length
            if clipped { clippedEnds.insert(outputLength) }
            utf16.formIndex(&sourceIndex, offsetBy: range.length)
        }, lastCharacter: {
            output.last.map { String($0) } ?? ""
        })
        if plan.truncation == .placeholderCount { clippedEnds.insert(outputLength) }
        return Result(text: output, truncation: truncation, clippedUTF16Ends: clippedEnds)
    }

    private static func renderAttributed(
        _ text: NSAttributedString,
        plan: Plan
    ) -> (text: NSAttributedString, truncation: Truncation?) {
        let output = NSMutableAttributedString()
        let truncation = render(plan, appendLiteral: { range in
            if range.length > 0 { output.append(text.attributedSubstring(from: range)) }
        }, appendReplacement: { range, value, _, _ in
            let attributes = text.attributes(at: range.location, effectiveRange: nil)
            output.append(NSAttributedString(string: value, attributes: attributes))
        }, lastCharacter: {
            guard output.length > 0 else { return "" }
            let storage = output.mutableString
            return storage.substring(with: storage.rangeOfComposedCharacterSequence(at: storage.length - 1))
        })
        return (output, truncation)
    }

    /// Returns whether `value` is at most `maxLength` UTF-16 code units without scanning past `maxLength`.
    static func fits(_ value: String, maxLength: Int) -> Bool {
        guard maxLength >= 0 else { return false }
        let utf16 = value.utf16
        guard let bound = utf16.index(utf16.startIndex, offsetBy: maxLength, limitedBy: utf16.endIndex) else {
            return true
        }
        return bound == utf16.endIndex
    }

    /// Bounds a single resolved value to `max(maxLength, baseLength)` UTF-16 code units on
    /// character boundaries, scanning at most one lookahead scalar past the limit.
    static func clip(
        _ value: String,
        baseLength: Int,
        maxLength: Int = BNFExpansionLimits.maxExpandedLength
    ) -> Result {
        let limit = max(maxLength, baseLength)
        guard !fits(value, maxLength: limit) else {
            return Result(text: value, truncation: nil)
        }
        let prefix = replacementPrefix(value, remaining: limit)
        let clipped = clippedReplacement(
            prefix.text,
            maximumLength: min(limit, prefix.usableLength ?? limit),
            after: ""
        )
        return Result(text: clipped, truncation: .expandedLength, clippedUTF16Ends: [clipped.utf16.count])
    }

    private static func makePlan(
        textLength: Int,
        scan: BNFTokenScanner.Scan,
        maxLength: Int,
        replaceAfterUnresolvedOverlap: Bool,
        resolve: (BNFTokenScanner.Token) throws -> String?
    ) rethrows -> Plan {
        let end = scan.overflowLocation ?? textLength
        var headroom = effectiveMaxLength(for: textLength, maxLength: maxLength) - end
        let truncation: Truncation? = scan.overflowLocation == nil ? nil : .placeholderCount

        // Plan splices before copying output. Credit shrinking replacements even when they
        // occur later, so a value is not shortened when the full set of replacements fits.
        // Keep only bounded prefixes of growing values, even during planning. No more than
        // the scanned token lengths can be reclaimed by shrinking replacements.
        var planningHeadroom = scan.tokens.reduce(headroom) { $0 + $1.tokenRange.length }
        var splices: [Splice] = []
        var cursor = 0
        for token in scan.tokens {
            let replacement = try resolve(token)
            let range = token.tokenRange
            guard let replacement, range.location >= cursor,
                  token.isSpliceable || replaceAfterUnresolvedOverlap else { continue }
            let utf16 = replacement.utf16
            let bound = utf16.index(utf16.startIndex, offsetBy: range.length, limitedBy: utf16.endIndex)
            if let bound, bound != utf16.endIndex {
                let prefix = replacementPrefix(replacement, remaining: planningHeadroom + range.length)
                planningHeadroom -= min(planningHeadroom, prefix.text.utf16.count - range.length)
                splices.append(Splice(range: range, value: prefix.text, maximumUsableLength: prefix.usableLength))
            } else {
                if bound == nil { headroom += range.length - utf16.count }
                splices.append(Splice(range: range, value: replacement, maximumUsableLength: nil))
            }
            cursor = NSMaxRange(range)
        }
        return Plan(end: end, headroom: headroom, splices: splices, truncation: truncation)
    }

    private static func makeScalarPlan<Scalars: Sequence>(
        textLength: Int,
        scan: BNFTokenScanner.Scan,
        maxLength: Int,
        replaceAfterUnresolvedOverlap: Bool,
        resolveScalars: (BNFTokenScanner.Token) throws -> Scalars?
    ) rethrows -> Plan where Scalars.Element == Unicode.Scalar {
        let end = scan.overflowLocation ?? textLength
        var headroom = effectiveMaxLength(for: textLength, maxLength: maxLength) - end
        let truncation: Truncation? = scan.overflowLocation == nil ? nil : .placeholderCount

        var reclaimable = scan.tokens.reduce(0) { $0 + $1.tokenRange.length }
        var planningHeadroom = headroom
        var splices: [Splice] = []
        var cursor = 0
        for token in scan.tokens {
            let range = token.tokenRange
            reclaimable -= range.length
            let replacement = try resolveScalars(token)
            guard let replacement, range.location >= cursor,
                  token.isSpliceable || replaceAfterUnresolvedOverlap else { continue }
            let available = max(0, planningHeadroom + reclaimable)
            let prefix = scalarReplacementPrefix(of: replacement, remaining: available + range.length)
            let prefixLength = prefix.text.utf16.count
            let effectiveLength = prefix.usableLength ?? prefixLength
            if effectiveLength > range.length {
                planningHeadroom -= effectiveLength - range.length
            } else if prefix.usableLength == nil, prefixLength < range.length {
                let reclaimed = range.length - prefixLength
                headroom += reclaimed
                planningHeadroom += reclaimed
            }
            splices.append(Splice(range: range, value: prefix.text, maximumUsableLength: prefix.usableLength))
            cursor = NSMaxRange(range)
        }
        return Plan(end: end, headroom: headroom, splices: splices, truncation: truncation)
    }

    private static func render(
        _ plan: Plan,
        appendLiteral: (NSRange) -> Void,
        appendReplacement: (NSRange, String, Int, Bool) -> Void,
        lastCharacter: () -> String
    ) -> Truncation? {
        var headroom = plan.headroom
        var truncation = plan.truncation
        var cursor = 0
        for splice in plan.splices {
            let location = splice.range.location
            appendLiteral(NSRange(location: cursor, length: location - cursor))

            var value = splice.value
            var length = value.utf16.count
            var clipped = false
            if length > splice.range.length {
                let limit = min(headroom + splice.range.length, splice.maximumUsableLength ?? .max)
                if length > limit {
                    truncation = .expandedLength
                    clipped = true
                    value = clippedReplacement(value, maximumLength: limit, after: lastCharacter())
                    length = value.utf16.count
                }
                headroom += splice.range.length - length
            }
            appendReplacement(splice.range, value, length, clipped)
            cursor = NSMaxRange(splice.range)
        }

        appendLiteral(NSRange(location: cursor, length: plan.end - cursor))
        return truncation
    }

    /// Copy at most the remaining UTF-16 units plus one scalar of lookahead for the final
    /// composed-character boundary check. Do not materialize the rest of the replacement.
    private static func replacementPrefix(_ value: String, remaining: Int) -> (text: String, usableLength: Int?) {
        guard remaining <= Int.max - 2 else { return (value, nil) }
        let utf16 = value.utf16
        guard var end = utf16.index(utf16.startIndex, offsetBy: remaining + 2, limitedBy: utf16.endIndex),
              end != utf16.endIndex else { return (value, nil) }

        // Keep the prefix valid if the lookahead ends after a high surrogate.
        let last = utf16.index(before: end)
        if (0xD800...0xDBFF).contains(utf16[last]) { end = last }
        let buffered = utf16[..<end]
        // Leave the last complete scalar for the boundary check, even when reusing spare headroom.
        let lookaheadLength = (0xDC00...0xDFFF).contains(utf16[utf16.index(before: end)]) ? 2 : 1
        return (String(decoding: buffered, as: UTF16.self), buffered.count - lookaheadLength)
    }

    private static func scalarReplacementPrefix<Scalars: Sequence>(
        of scalars: Scalars,
        remaining: Int
    ) -> (text: String, usableLength: Int?) where Scalars.Element == Unicode.Scalar {
        guard remaining <= Int.max - 2 else {
            return (String(String.UnicodeScalarView(scalars)), nil)
        }
        var prefix = ""
        var used = 0
        for scalar in scalars {
            let scalarLength = scalar.value > 0xFFFF ? 2 : 1
            prefix.unicodeScalars.append(scalar)
            used += scalarLength
            if used > remaining {
                return (prefix, used - scalarLength)
            }
        }
        return (prefix, nil)
    }

    private static func clippedReplacement(_ value: String, maximumLength: Int, after tail: String) -> String {
        // A grapheme can cross the splice, for example when the preceding text ends
        // with an unpaired regional indicator. Keep the authored prefix intact.
        let tailLength = tail.utf16.count
        let boundary = characterPrefixLength(tail + value, maximumLength: tailLength + maximumLength)
        return String(decoding: value.utf16.prefix(max(0, boundary - tailLength)), as: UTF16.self)
    }

    /// The planning prefix includes a lookahead scalar so Swift can see a cluster
    /// that continues across the UTF-16 allowance boundary.
    private static func characterPrefixLength(_ value: String, maximumLength: Int) -> Int {
        var end = value.startIndex
        var length = 0
        let utf16 = value.utf16
        while end < value.endIndex, length < maximumLength {
            let next = value.index(after: end)
            let width = utf16.distance(from: end, to: next)
            guard width <= maximumLength - length else { break }
            end = next
            length += width
        }
        return length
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
