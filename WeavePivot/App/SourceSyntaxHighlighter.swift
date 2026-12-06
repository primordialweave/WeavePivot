import AppKit
import Foundation
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem

/// A read-only lexical preview. Token ranges use the UTF-16 offsets expected by NSTextStorage.
enum SourceSyntaxHighlighter {
    struct Token: Sendable, Equatable {
        let range: NSRange
        let kind: Kind
    }

    enum Kind: Sendable, Hashable, CaseIterable {
        case keyword, string, number, comment, literal, type, function, tag, attribute

        func srgb(isDark: Bool, highContrast: Bool) -> JadePalette.SRGB {
            let base: JadePalette.SRGB
            switch self {
            case .keyword, .tag:
                base = isDark ? .init(0.83, 0.70, 1.00) : .init(0.39, 0.22, 0.61)
            case .string:
                base = isDark ? .init(0.57, 0.87, 0.67) : .init(0.09, 0.36, 0.24)
            case .number, .literal:
                base = isDark ? .init(0.98, 0.76, 0.49) : .init(0.47, 0.25, 0.08)
            case .comment:
                return JadePalette.resolvedSRGB(for: .muted, isDark: isDark, highContrast: highContrast)
            case .type, .attribute:
                base = isDark ? .init(0.53, 0.86, 0.93) : .init(0.07, 0.36, 0.43)
            case .function:
                base = isDark ? .init(0.57, 0.76, 1.00) : .init(0.14, 0.33, 0.62)
            }
            guard highContrast else { return base }
            let target: CGFloat = isDark ? 1.0 : 0.0
            let fraction: CGFloat = 0.24
            return .init(
                base.red + (target - base.red) * fraction,
                base.green + (target - base.green) * fraction,
                base.blue + (target - base.blue) * fraction
            )
        }

        func color(isDark: Bool, highContrast: Bool) -> NSColor {
            srgb(isDark: isDark, highContrast: highContrast).nsColor
        }
    }

    static func buildAttributedString(
        text: String,
        tokens: [Token],
        fontSize: CGFloat,
        isDark: Bool,
        highContrast: Bool
    ) -> NSAttributedString {
        let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        let bodyColor = JadePalette.resolvedSRGB(for: .ink, isDark: isDark, highContrast: highContrast).nsColor
        let attributed = NSMutableAttributedString(
            string: text,
            attributes: [.font: font, .foregroundColor: bodyColor]
        )
        let totalLength = attributed.length
        guard totalLength > 0, !tokens.isEmpty else {
            return NSAttributedString(attributedString: attributed)
        }
        let syntaxColors = Dictionary(uniqueKeysWithValues: Kind.allCases.map {
            ($0, $0.color(isDark: isDark, highContrast: highContrast))
        })
        attributed.beginEditing()
        for token in tokens {
            guard token.range.location >= 0,
                  token.range.length > 0,
                  NSMaxRange(token.range) <= totalLength,
                  let color = syntaxColors[token.kind] else { continue }
            attributed.addAttribute(.foregroundColor, value: color, range: token.range)
        }
        attributed.endEditing()
        return NSAttributedString(attributedString: attributed)
    }

    static func tokens(in source: String, language: SourceCodeLanguage) -> [Token] {
        guard !source.isEmpty, !Task.isCancelled else { return [] }
        let units = Array(source.utf16)
        if [.html, .xml, .vue, .svelte].contains(language) {
            return markupTokens(in: units)
        }
        return scanCodeTokens(in: units, profile: profile(for: language))
    }

    private static let tokenLimit = 65_536
    private static let cancelCheckStride = 4_096
    private static let literals: Set<String> = [
        "true", "false", "null", "nil", "undefined", "None", "True", "False", "NULL", "nullptr", "NaN", "Infinity"
    ]

    private static func scanCodeTokens(in units: [UInt16], profile: Profile) -> [Token] {
        let count = units.count
        var tokens: [Token] = []
        tokens.reserveCapacity(min(count / 8, 2_048))
        var i = 0
        var nextCancelCheck = cancelCheckStride

        @inline(__always)
        func shouldAbort(at index: Int) -> Bool {
            if index >= nextCancelCheck {
                nextCancelCheck = index + cancelCheckStride
                if Task.isCancelled { return true }
            }
            return false
        }

        while i < count && tokens.count < tokenLimit {
            if shouldAbort(at: i) { return [] }
            let u = units[i]

            // 1. Comments (single-pass O(N))
            if let commentEnd = matchCommentEnd(at: i, in: units, lexing: profile.lexing, shouldAbort: shouldAbort) {
                if commentEnd < 0 { return [] }
                tokens.append(Token(range: NSRange(location: i, length: commentEnd - i), kind: .comment))
                i = commentEnd
                continue
            }

            // 2. Strings (single-pass O(N), zero backtracking on unclosed quotes)
            switch profile.lexing {
            case .swift:
                if u == 0x23 {
                    var hashEnd = i + 1
                    while hashEnd < count && units[hashEnd] == 0x23 { hashEnd += 1 }
                    let hashCount = hashEnd - i
                    if hashEnd < count && units[hashEnd] == 0x22 {
                        if hashEnd + 2 < count && units[hashEnd + 1] == 0x22 && units[hashEnd + 2] == 0x22 {
                            let end = scanSwiftMultilineRawString(
                                from: hashEnd + 3,
                                hashCount: hashCount,
                                in: units,
                                shouldAbort: shouldAbort
                            )
                            if end < 0 { return [] }
                            tokens.append(Token(range: NSRange(location: i, length: end - i), kind: .string))
                            i = end
                            continue
                        }
                        let (end, closed) = scanSwiftSingleLineRawString(
                            from: hashEnd + 1,
                            hashCount: hashCount,
                            in: units,
                            shouldAbort: shouldAbort
                        )
                        if end < 0 { return [] }
                        if closed {
                            let kind: Kind = (profile.hasKeys && follows(end, in: units, with: 58)) ? .attribute : .string
                            tokens.append(Token(range: NSRange(location: i, length: end - i), kind: kind))
                        }
                        i = end
                        continue
                    }
                    i = hashEnd
                    continue
                }
                if u == 0x22 {
                    if i + 2 < count && units[i + 1] == 0x22 && units[i + 2] == 0x22 {
                        let end = scanMultilineTripleQuote(from: i + 3, quote: 0x22, in: units, shouldAbort: shouldAbort)
                        if end < 0 { return [] }
                        tokens.append(Token(range: NSRange(location: i, length: end - i), kind: .string))
                        i = end
                        continue
                    }
                    let (end, closed) = scanSingleLineString(from: i + 1, quote: 0x22, in: units, shouldAbort: shouldAbort)
                    if end < 0 { return [] }
                    if closed {
                        let kind: Kind = (profile.hasKeys && follows(end, in: units, with: 58)) ? .attribute : .string
                        tokens.append(Token(range: NSRange(location: i, length: end - i), kind: kind))
                    }
                    i = end
                    continue
                }
            case .python:
                if u == 0x22 || u == 0x27 {
                    if i + 2 < count && units[i + 1] == u && units[i + 2] == u {
                        let end = scanMultilineTripleQuote(from: i + 3, quote: u, in: units, shouldAbort: shouldAbort)
                        if end < 0 { return [] }
                        tokens.append(Token(range: NSRange(location: i, length: end - i), kind: .string))
                        i = end
                        continue
                    }
                    let (end, closed) = scanSingleLineString(from: i + 1, quote: u, in: units, shouldAbort: shouldAbort)
                    if end < 0 { return [] }
                    if closed {
                        let kind: Kind = (profile.hasKeys && follows(end, in: units, with: 58)) ? .attribute : .string
                        tokens.append(Token(range: NSRange(location: i, length: end - i), kind: kind))
                    }
                    i = end
                    continue
                }
            case .sql:
                if u == 0x27 || u == 0x22 {
                    let (end, closed) = scanSQLString(from: i + 1, quote: u, in: units, shouldAbort: shouldAbort)
                    if end < 0 { return [] }
                    if closed {
                        tokens.append(Token(range: NSRange(location: i, length: end - i), kind: .string))
                    }
                    i = end
                    continue
                }
            case .slash, .hash:
                if u == 0x60 {
                    let (end, closed) = scanBacktickString(
                        from: i + 1,
                        in: units,
                        allowEscape: profile.backtickSupportsEscape,
                        shouldAbort: shouldAbort
                    )
                    if end < 0 { return [] }
                    if closed {
                        let kind: Kind = (profile.hasKeys && follows(end, in: units, with: 58)) ? .attribute : .string
                        tokens.append(Token(range: NSRange(location: i, length: end - i), kind: kind))
                    }
                    i = end
                    continue
                }
                if u == 0x22 || u == 0x27 {
                    let (end, closed) = scanSingleLineString(from: i + 1, quote: u, in: units, shouldAbort: shouldAbort)
                    if end < 0 { return [] }
                    if closed {
                        let kind: Kind = (profile.hasKeys && follows(end, in: units, with: 58)) ? .attribute : .string
                        tokens.append(Token(range: NSRange(location: i, length: end - i), kind: kind))
                    }
                    i = end
                    continue
                }
            default:
                if u == 0x22 || u == 0x27 {
                    let (end, closed) = scanSingleLineString(from: i + 1, quote: u, in: units, shouldAbort: shouldAbort)
                    if end < 0 { return [] }
                    if closed {
                        let kind: Kind = (profile.hasKeys && follows(end, in: units, with: 58)) ? .attribute : .string
                        tokens.append(Token(range: NSRange(location: i, length: end - i), kind: kind))
                    }
                    i = end
                    continue
                }
            }

            // 3. Numbers
            if u >= 0x30 && u <= 0x39, i == 0 || !isWordBoundaryBlockedBefore(i, in: units) {
                let (end, isValidNumber) = scanNumber(from: i, in: units)
                if isValidNumber {
                    tokens.append(Token(range: NSRange(location: i, length: end - i), kind: .number))
                }
                i = end
                continue
            }

            // 4. Identifiers / Keywords / Types / Functions / Attributes
            if let (_, firstStep) = wordScalar(at: i, in: units, allowContinuation: false) {
                let blockedBefore = isWordBoundaryBlockedBefore(i, in: units)
                let start = i
                i += firstStep
                while i < count {
                    if shouldAbort(at: i) { return [] }
                    guard let (_, step) = wordScalar(at: i, in: units, allowContinuation: true) else { break }
                    i += step
                }
                guard !blockedBefore else { continue }
                let range = NSRange(location: start, length: i - start)
                let word = String(decoding: units[start..<i], as: UTF16.self)
                let normalized = profile.ignoreCase ? word.lowercased() : word
                if literals.contains(normalized) {
                    tokens.append(Token(range: range, kind: .literal))
                } else if profile.keywords.contains(normalized) {
                    tokens.append(Token(range: range, kind: .keyword))
                } else if profile.hasKeys, follows(i, in: units, with: 58) {
                    tokens.append(Token(range: range, kind: .attribute))
                } else if follows(i, in: units, with: 40) {
                    tokens.append(Token(range: range, kind: .function))
                } else if !profile.ignoreCase, !profile.hasKeys, word.first?.isUppercase == true {
                    tokens.append(Token(range: range, kind: .type))
                }
                continue
            }

            i += 1
        }
        return tokens
    }

    private static func matchCommentEnd(
        at i: Int,
        in units: [UInt16],
        lexing: Lexing,
        shouldAbort: (Int) -> Bool
    ) -> Int? {
        let count = units.count
        let u = units[i]
        switch lexing {
        case .swift:
            guard u == 0x2F, i + 1 < count else { return nil }
            let next = units[i + 1]
            if next == 0x2A {
                return scanNestedBlockComment(from: i + 2, in: units, shouldAbort: shouldAbort)
            }
            if next == 0x2F {
                return scanToLineEnd(from: i + 2, in: units, shouldAbort: shouldAbort)
            }
            return nil
        case .slash:
            guard u == 0x2F, i + 1 < count else { return nil }
            let next = units[i + 1]
            if next == 0x2A {
                return scanUntilPair(from: i + 2, first: 0x2A, second: 0x2F, in: units, shouldAbort: shouldAbort)
            }
            if next == 0x2F {
                return scanToLineEnd(from: i + 2, in: units, shouldAbort: shouldAbort)
            }
            return nil
        case .hash, .python:
            guard u == 0x23 else { return nil }
            return scanToLineEnd(from: i + 1, in: units, shouldAbort: shouldAbort)
        case .dash:
            guard u == 0x2D, i + 1 < count, units[i + 1] == 0x2D else { return nil }
            return scanToLineEnd(from: i + 2, in: units, shouldAbort: shouldAbort)
        case .sql:
            if u == 0x2F, i + 1 < count, units[i + 1] == 0x2A {
                return scanUntilPair(from: i + 2, first: 0x2A, second: 0x2F, in: units, shouldAbort: shouldAbort)
            }
            if u == 0x2D, i + 1 < count, units[i + 1] == 0x2D {
                return scanToLineEnd(from: i + 2, in: units, shouldAbort: shouldAbort)
            }
            return nil
        case .lua:
            guard u == 0x2D, i + 1 < count, units[i + 1] == 0x2D else { return nil }
            if i + 3 < count, units[i + 2] == 0x5B, units[i + 3] == 0x5B {
                return scanUntilPair(from: i + 4, first: 0x5D, second: 0x5D, in: units, shouldAbort: shouldAbort)
            }
            return scanToLineEnd(from: i + 2, in: units, shouldAbort: shouldAbort)
        case .css:
            guard u == 0x2F, i + 1 < count, units[i + 1] == 0x2A else { return nil }
            return scanUntilPair(from: i + 2, first: 0x2A, second: 0x2F, in: units, shouldAbort: shouldAbort)
        case .ml:
            guard u == 0x28, i + 1 < count, units[i + 1] == 0x2A else { return nil }
            return scanUntilPair(from: i + 2, first: 0x2A, second: 0x29, in: units, shouldAbort: shouldAbort)
        case .percent:
            guard u == 0x25 else { return nil }
            return scanToLineEnd(from: i + 1, in: units, shouldAbort: shouldAbort)
        case .semicolon:
            guard u == 0x3B else { return nil }
            return scanToLineEnd(from: i + 1, in: units, shouldAbort: shouldAbort)
        case .apostrophe:
            guard u == 0x27 else { return nil }
            return scanToLineEnd(from: i + 1, in: units, shouldAbort: shouldAbort)
        case .bang:
            guard u == 0x21 else { return nil }
            return scanToLineEnd(from: i + 1, in: units, shouldAbort: shouldAbort)
        }
    }

    private static func scanToLineEnd(from start: Int, in units: [UInt16], shouldAbort: (Int) -> Bool) -> Int {
        var j = start
        let count = units.count
        while j < count {
            if shouldAbort(j) { return -1 }
            let u = units[j]
            if u == 0x0D || u == 0x0A { break }
            j += 1
        }
        return j
    }

    private static func scanUntilPair(
        from start: Int,
        first: UInt16,
        second: UInt16,
        in units: [UInt16],
        shouldAbort: (Int) -> Bool
    ) -> Int {
        var j = start
        let count = units.count
        while j < count {
            if shouldAbort(j) { return -1 }
            if units[j] == first && j + 1 < count && units[j + 1] == second {
                return j + 2
            }
            j += 1
        }
        return count
    }

    private static func scanNestedBlockComment(
        from start: Int,
        in units: [UInt16],
        shouldAbort: (Int) -> Bool
    ) -> Int {
        var j = start
        let count = units.count
        var depth = 1
        while j < count {
            if shouldAbort(j) { return -1 }
            let u = units[j]
            if u == 0x2F, j + 1 < count, units[j + 1] == 0x2A {
                depth += 1
                j += 2
                continue
            }
            if u == 0x2A, j + 1 < count, units[j + 1] == 0x2F {
                depth -= 1
                j += 2
                if depth == 0 { return j }
                continue
            }
            j += 1
        }
        return count
    }

    private static func scanSingleLineString(
        from start: Int,
        quote: UInt16,
        in units: [UInt16],
        shouldAbort: (Int) -> Bool
    ) -> (end: Int, closed: Bool) {
        var j = start
        let count = units.count
        while j < count {
            if shouldAbort(j) { return (-1, false) }
            let u = units[j]
            if u == 0x0D || u == 0x0A {
                return (j, false)
            }
            if u == 0x5C {
                if j + 1 < count && units[j + 1] != 0x0D && units[j + 1] != 0x0A {
                    j += 2
                } else {
                    j += 1
                }
                continue
            }
            if u == quote {
                return (j + 1, true)
            }
            j += 1
        }
        return (count, false)
    }

    private static func scanMultilineTripleQuote(
        from start: Int,
        quote: UInt16,
        in units: [UInt16],
        shouldAbort: (Int) -> Bool
    ) -> Int {
        var j = start
        let count = units.count
        while j < count {
            if shouldAbort(j) { return -1 }
            let u = units[j]
            if u == 0x5C {
                j += (j + 1 < count) ? 2 : 1
                continue
            }
            if u == quote && j + 2 < count && units[j + 1] == quote && units[j + 2] == quote {
                return j + 3
            }
            j += 1
        }
        return count
    }

    private static func scanSQLString(
        from start: Int,
        quote: UInt16,
        in units: [UInt16],
        shouldAbort: (Int) -> Bool
    ) -> (end: Int, closed: Bool) {
        var j = start
        let count = units.count
        while j < count {
            if shouldAbort(j) { return (-1, false) }
            if units[j] == quote {
                if j + 1 < count && units[j + 1] == quote {
                    j += 2
                    continue
                }
                return (j + 1, true)
            }
            j += 1
        }
        return (count, false)
    }

    private static func countConsecutiveHashes(at index: Int, in units: [UInt16], upTo limit: Int) -> Int {
        var matched = 0
        let maxOffset = min(limit, units.count - index)
        while matched < maxOffset && units[index + matched] == 0x23 {
            matched += 1
        }
        return matched
    }

    private static func scanSwiftSingleLineRawString(
        from start: Int,
        hashCount: Int,
        in units: [UInt16],
        shouldAbort: (Int) -> Bool
    ) -> (end: Int, closed: Bool) {
        var j = start
        let count = units.count
        while j < count {
            if shouldAbort(j) { return (-1, false) }
            let u = units[j]
            if u == 0x0D || u == 0x0A {
                return (j, false)
            }
            if u == 0x5C {
                let matched = countConsecutiveHashes(at: j + 1, in: units, upTo: hashCount)
                let afterHashes = j + 1 + matched
                if matched == hashCount {
                    if afterHashes < count && units[afterHashes] != 0x0D && units[afterHashes] != 0x0A {
                        j = afterHashes + 1
                    } else {
                        j = afterHashes
                    }
                } else {
                    j = afterHashes
                }
                continue
            }
            if u == 0x22 {
                let matched = countConsecutiveHashes(at: j + 1, in: units, upTo: hashCount)
                if matched == hashCount {
                    return (j + 1 + hashCount, true)
                }
                j += 1 + matched
                continue
            }
            j += 1
        }
        return (count, false)
    }

    private static func scanSwiftMultilineRawString(
        from start: Int,
        hashCount: Int,
        in units: [UInt16],
        shouldAbort: (Int) -> Bool
    ) -> Int {
        var j = start
        let count = units.count
        while j < count {
            if shouldAbort(j) { return -1 }
            let u = units[j]
            if u == 0x5C {
                let matched = countConsecutiveHashes(at: j + 1, in: units, upTo: hashCount)
                let afterHashes = j + 1 + matched
                if matched == hashCount {
                    j = (afterHashes < count) ? (afterHashes + 1) : afterHashes
                } else {
                    j = afterHashes
                }
                continue
            }
            if u == 0x22 {
                var quoteEnd = j + 1
                while quoteEnd < count && units[quoteEnd] == 0x22 {
                    if shouldAbort(quoteEnd) { return -1 }
                    quoteEnd += 1
                }
                if quoteEnd - j >= 3 {
                    let matched = countConsecutiveHashes(at: quoteEnd, in: units, upTo: hashCount)
                    if matched == hashCount {
                        return quoteEnd + hashCount
                    }
                    j = quoteEnd + matched
                    continue
                }
                j = quoteEnd
                continue
            }
            j += 1
        }
        return count
    }

    private static func scanBacktickString(
        from start: Int,
        in units: [UInt16],
        allowEscape: Bool,
        shouldAbort: (Int) -> Bool
    ) -> (end: Int, closed: Bool) {
        var j = start
        let count = units.count
        while j < count {
            if shouldAbort(j) { return (-1, false) }
            let u = units[j]
            if allowEscape && u == 0x5C {
                j += (j + 1 < count) ? 2 : 1
                continue
            }
            if u == 0x60 {
                return (j + 1, true)
            }
            j += 1
        }
        return (count, false)
    }

    private static func scanNumber(from start: Int, in units: [UInt16]) -> (end: Int, valid: Bool) {
        let count = units.count
        var j = start
        if units[j] == 0x30, j + 1 < count {
            let prefix = units[j + 1]
            if prefix == 0x78 || prefix == 0x58 {
                var k = j + 2
                while k < count, isHexOrUnderscore(units[k]) { k += 1 }
                if k > j + 2 {
                    j = k
                    if j < count && (units[j] == 0x6E || units[j] == 0x4E) {
                        j += 1
                    }
                    let boundaryOK = j >= count || !isWordBoundaryBlockedAt(j, in: units)
                    return (j, boundaryOK)
                }
            } else if prefix == 0x62 || prefix == 0x42 {
                var k = j + 2
                while k < count, units[k] == 0x30 || units[k] == 0x31 || units[k] == 0x5F { k += 1 }
                if k > j + 2 {
                    j = k
                    if j < count && (units[j] == 0x6E || units[j] == 0x4E) {
                        j += 1
                    }
                    let boundaryOK = j >= count || !isWordBoundaryBlockedAt(j, in: units)
                    return (j, boundaryOK)
                }
            } else if prefix == 0x6F || prefix == 0x4F {
                var k = j + 2
                while k < count, (units[k] >= 0x30 && units[k] <= 0x37) || units[k] == 0x5F { k += 1 }
                if k > j + 2 {
                    j = k
                    if j < count && (units[j] == 0x6E || units[j] == 0x4E) {
                        j += 1
                    }
                    let boundaryOK = j >= count || !isWordBoundaryBlockedAt(j, in: units)
                    return (j, boundaryOK)
                }
            }
        }

        j = start + 1
        while j < count && ((units[j] >= 0x30 && units[j] <= 0x39) || units[j] == 0x5F) {
            j += 1
        }
        if j + 1 < count && units[j] == 0x2E && units[j + 1] >= 0x30 && units[j + 1] <= 0x39 {
            j += 2
            while j < count && ((units[j] >= 0x30 && units[j] <= 0x39) || units[j] == 0x5F) {
                j += 1
            }
        }
        if j < count && (units[j] == 0x65 || units[j] == 0x45) {
            var expPos = j + 1
            if expPos < count && (units[expPos] == 0x2B || units[expPos] == 0x2D) {
                expPos += 1
            }
            if expPos < count && units[expPos] >= 0x30 && units[expPos] <= 0x39 {
                j = expPos + 1
                while j < count && units[j] >= 0x30 && units[j] <= 0x39 {
                    j += 1
                }
            }
        }
        if j < count && (units[j] == 0x6E || units[j] == 0x4E) {
            j += 1
        }
        let boundaryOK = j >= count || !isWordBoundaryBlockedAt(j, in: units)
        return (j, boundaryOK)
    }

    @inline(__always)
    private static func isHexOrUnderscore(_ u: UInt16) -> Bool {
        (u >= 0x30 && u <= 0x39)
            || (u >= 0x41 && u <= 0x46)
            || (u >= 0x61 && u <= 0x66)
            || u == 0x5F
    }

    private static func isWordBoundaryBlockedBefore(_ index: Int, in units: [UInt16]) -> Bool {
        guard index > 0 else { return false }
        let prev = units[index - 1]
        if prev < 0x80 {
            return (prev >= 0x41 && prev <= 0x5A)
                || (prev >= 0x61 && prev <= 0x7A)
                || (prev >= 0x30 && prev <= 0x39)
                || prev == 0x5F
        }
        if UTF16.isTrailSurrogate(prev), index >= 2, UTF16.isLeadSurrogate(units[index - 2]) {
            return wordScalar(at: index - 2, in: units, allowContinuation: true) != nil
        }
        return wordScalar(at: index - 1, in: units, allowContinuation: true) != nil
    }

    private static func isWordBoundaryBlockedAt(_ index: Int, in units: [UInt16]) -> Bool {
        guard index < units.count else { return false }
        let u = units[index]
        if u < 0x80 {
            return (u >= 0x41 && u <= 0x5A)
                || (u >= 0x61 && u <= 0x7A)
                || (u >= 0x30 && u <= 0x39)
                || u == 0x5F
        }
        return wordScalar(at: index, in: units, allowContinuation: true) != nil
    }

    private static func wordScalar(
        at index: Int,
        in units: [UInt16],
        allowContinuation: Bool
    ) -> (scalar: UnicodeScalar, step: Int)? {
        let u = units[index]
        if u < 0x80 {
            if (u >= 0x41 && u <= 0x5A)
                || (u >= 0x61 && u <= 0x7A)
                || u == 0x5F
                || u == 0x24 {
                return UnicodeScalar(u).map { ($0, 1) }
            }
            if allowContinuation && u >= 0x30 && u <= 0x39 {
                return UnicodeScalar(u).map { ($0, 1) }
            }
            return nil
        }

        let scalar: UnicodeScalar
        let step: Int
        if UTF16.isLeadSurrogate(u) {
            guard index + 1 < units.count else { return nil }
            let trail = units[index + 1]
            guard UTF16.isTrailSurrogate(trail),
                  let decoded = UnicodeScalar(0x10000 + ((UInt32(u) - 0xD800) << 10) + (UInt32(trail) - 0xDC00)) else {
                return nil
            }
            scalar = decoded
            step = 2
        } else if UTF16.isTrailSurrogate(u) {
            return nil
        } else if let bmp = UnicodeScalar(u) {
            scalar = bmp
            step = 1
        } else {
            return nil
        }

        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter:
            return (scalar, step)
        case .nonspacingMark, .spacingMark, .enclosingMark, .decimalNumber, .letterNumber, .otherNumber:
            return allowContinuation ? (scalar, step) : nil
        default:
            return nil
        }
    }

    private static func follows(_ startIndex: Int, in units: [UInt16], with character: UInt16) -> Bool {
        var index = startIndex
        while index < units.count {
            let current = units[index]
            if current != 32 && current != 9 { return current == character }
            index += 1
        }
        return false
    }

    private enum Lexing: CaseIterable {
        case slash, swift, hash, python, dash, sql, lua, css, ml, percent, semicolon, apostrophe, bang
    }

    private struct Profile {
        let lexing: Lexing
        let keywords: Set<String>
        let ignoreCase: Bool
        let hasKeys: Bool
        let backtickSupportsEscape: Bool

        init(
            _ lexing: Lexing,
            _ words: String = "",
            ignoreCase: Bool = false,
            hasKeys: Bool = false,
            backtickSupportsEscape: Bool = true
        ) {
            self.lexing = lexing
            self.keywords = Set(words.split(separator: " ").map(String.init))
            self.ignoreCase = ignoreCase
            self.hasKeys = hasKeys
            self.backtickSupportsEscape = backtickSupportsEscape
        }
    }

    private static let commonFlow = "if else for while break continue return switch case default do try catch throw"
    private static let fallback = Profile(
        .slash, commonFlow + " class struct enum interface func fn function import export let var const public private static new"
    )

    private static let profiles: [SourceCodeLanguage: Profile] = {
        let js = Profile(.slash, commonFlow + " let var const function async await yield class extends super this new import export from as of in typeof instanceof delete void with finally debugger")
        let ts = Profile(.slash, commonFlow + " let var const function async await yield class extends super this new import export from as of in typeof instanceof delete void with finally debugger interface type declare enum namespace module readonly keyof infer satisfies implements abstract public private protected static override get set unknown never any boolean number string symbol bigint object")
        let c = Profile(.slash, commonFlow + " auto char const double enum extern float inline int long register restrict short signed sizeof static struct typedef union unsigned void volatile bool _Atomic _Generic include define ifdef endif")
        let cpp = Profile(.slash, commonFlow + " alignas auto bool char class const constexpr consteval decltype double enum explicit float friend inline int long mutable namespace noexcept nullptr operator private protected public requires short signed sizeof static struct template this typedef typename union unsigned using virtual void volatile include")
        let shell = Profile(.hash, "if then elif else fi for while until in do done case esac function select export local readonly set unset return exit break continue source shift")
        let data = Profile(.hash, hasKeys: true)
        return [
            .swift: Profile(.swift, commonFlow + " actor as associatedtype async await class convenience defer deinit distributed enum extension fallthrough fileprivate final func guard import init inout internal is isolated let mutating nonisolated open operator override package private protocol public repeat rethrows self Self some any static struct subscript throws typealias unowned var weak where"),
            .typescript: ts, .tsx: ts,
            .javascript: js, .jsx: js,
            .python: Profile(.python, "and as assert async await break case class continue def del elif else except finally for from global if import in is lambda match nonlocal not or pass raise return try while with yield"),
            .go: Profile(.slash, "break case chan const continue default defer else fallthrough for func go goto if import interface map package range return select struct switch type var", backtickSupportsEscape: false),
            .rust: Profile(.slash, "as async await break const continue crate dyn else enum extern fn for if impl in let loop match mod move mut pub ref return self Self static struct super trait type unsafe use where while"),
            .java: Profile(.slash, commonFlow + " abstract assert boolean byte char class double enum extends final finally float implements import instanceof int interface long native new package private protected public record sealed short static super synchronized this throws transient void volatile"),
            .kotlin: Profile(.slash, commonFlow + " actual as class companion data enum expect fun in infix inline interface internal is lateinit object open out override package private protected public reified sealed suspend typealias val var when where"),
            .c: c, .cpp: cpp,
            .objectiveC: Profile(.slash, commonFlow + " interface implementation protocol property synthesize end selector class nil nonatomic readonly readwrite strong weak copy assign self super typedef struct enum import include"),
            .csharp: Profile(.slash, commonFlow + " abstract async await base bool class decimal delegate event finally foreach get init interface internal is lock namespace new object override private protected public readonly record required sealed set static string struct this using var virtual void yield"),
            .ruby: Profile(.hash, "alias and begin break case class def do else elsif end ensure for if in module next not or redo rescue retry return self super then undef unless until when while yield require"),
            .php: Profile(.slash, commonFlow + " abstract array as class echo extends final finally fn foreach function implements include interface match namespace new private protected public require static trait use yield"),
            .shell: shell,
            .sql: Profile(.sql, "alter and as asc between by case create cross default delete desc distinct drop else end exists from full group having inner insert into is join left limit not null offset on or order outer over primary references right select set table then union unique update values view when where with", ignoreCase: true),
            .dart: Profile(.slash, commonFlow + " abstract as async await class const dynamic export extension final import late library mixin new override required var void yield"),
            .lua: Profile(.lua, "and break do else elseif end for function goto if in local not or repeat return then until while"),
            .r: Profile(.hash, "if else repeat while function for in next break"),
            .scala: Profile(.slash, commonFlow + " abstract case class def enum extension final given implicit import lazy match new object override package private protected trait type using val var with yield"),
            .groovy: Profile(.slash, commonFlow + " as assert class def enum extends final implements import in instanceof interface new package private protected public static synchronized trait"),
            .perl: Profile(.hash, "my local our state sub package use no require if elsif else unless given when for foreach while until continue return next last redo die"),
            .elixir: Profile(.hash, "alias and case catch cond def defmodule defp do else end fn for if import in not or quote raise receive require rescue try unless unquote use when with"),
            .erlang: Profile(.percent, "after andalso begin case catch end fun if of orelse receive try when module export"),
            .haskell: Profile(.dash, "case class data deriving do else if import in instance let module newtype of then type where"),
            .clojure: Profile(.semicolon, "def defn defmacro let fn if do loop recur ns require"),
            .lisp: Profile(.semicolon, "defun defvar defmacro lambda let if cond progn setq quote"),
            .powershell: Profile(.hash, "begin break catch class continue data do dynamicparam else elseif end enum exit filter finally for foreach function if in param process return switch throw trap try until using while workflow", ignoreCase: true),
            .dockerfile: Profile(.hash, "from run cmd label expose env add copy entrypoint volume user workdir arg onbuild stopsignal healthcheck shell", ignoreCase: true),
            .make: shell,
            .cmake: Profile(.hash, "if elseif else endif function endfunction foreach endforeach macro endmacro while endwhile return break continue", ignoreCase: true),
            .starlark: Profile(.python, "and as assert break continue def elif else for if in lambda load not or pass return"),
            .terraform: Profile(.slash, "data dynamic for in locals module output provider resource terraform variable"),
            .nix: Profile(.hash, "assert else if in inherit let or rec then with"),
            .fsharp: Profile(.slash, "abstract and as async class do else end exception for fun function if in inherit interface let match member module mutable namespace new of open override rec return static struct then try type use val when with yield"),
            .visualBasic: Profile(.apostrophe, "as byref byval case class const dim do each else elseif end enum event for function if imports loop module namespace new next nothing private protected public return select shared structure sub then throw try using while", ignoreCase: true),
            .ocaml: Profile(.ml, "and as begin class do done else end exception external for fun function if in include inherit let match method module mutable new object of open rec sig struct then try type val when while with"),
            .julia: Profile(.hash, "abstract baremodule begin break catch const continue do else elseif end export finally for function global if import let local macro module mutable primitive quote return struct try using where while"),
            .zig: Profile(.slash, commonFlow + " align asm callconv comptime defer errdefer error export extern fn inline noalias opaque packed pub resume struct suspend test threadlocal union unreachable usingnamespace var const"),
            .assembly: Profile(.semicolon, "mov push pop add sub mul div lea cmp test call ret jmp je jne jz jnz nop xor and or inc dec section global", ignoreCase: true),
            .fortran: Profile(.bang, "allocate call case complex contains cycle deallocate do else end exit function if implicit integer interface logical module none parameter print program real return select stop subroutine then type use where", ignoreCase: true),
            .solidity: Profile(.slash, commonFlow + " address anonymous calldata constant constructor contract emit error event external function immutable import indexed interface library mapping memory modifier payable pragma private public pure require returns storage struct uint uint256 using view"),
            .graphql: Profile(.hash, "directive enum extend fragment implements input interface mutation on query scalar schema subscription type union"),
            .protobuf: Profile(.slash, "enum extend import map message oneof option optional package repeated required reserved returns rpc service syntax"),
            .json: Profile(.slash, hasKeys: true),
            .yaml: data, .toml: data,
            .css: Profile(.css, "important inherit initial unset revert none auto"),
        ]
    }()

    private static func profile(for language: SourceCodeLanguage) -> Profile {
        profiles[language] ?? fallback
    }

    private static func markupTokens(in units: [UInt16]) -> [Token] {
        let count = units.count
        var tokens: [Token] = []
        tokens.reserveCapacity(min(count / 8, 2_048))
        var i = 0
        var nextCancelCheck = cancelCheckStride

        @inline(__always)
        func shouldAbort(at index: Int) -> Bool {
            if index >= nextCancelCheck {
                nextCancelCheck = index + cancelCheckStride
                if Task.isCancelled { return true }
            }
            return false
        }

        while i < count && tokens.count < tokenLimit {
            if shouldAbort(at: i) { return [] }
            guard units[i] == 0x3C else {
                i += 1
                continue
            }

            if matchesASCII(units, at: i, pattern: [0x3C, 0x21, 0x2D, 0x2D]) {
                let end = scanUntilTriple(from: i + 4, a: 0x2D, b: 0x2D, c: 0x3E, in: units, shouldAbort: shouldAbort)
                if end < 0 { return [] }
                tokens.append(Token(range: NSRange(location: i, length: end - i), kind: .comment))
                i = end
                continue
            }

            if matchesASCII(units, at: i, pattern: [0x3C, 0x21, 0x5B, 0x43, 0x44, 0x41, 0x54, 0x41, 0x5B]) {
                let end = scanUntilTriple(from: i + 9, a: 0x5D, b: 0x5D, c: 0x3E, in: units, shouldAbort: shouldAbort)
                if end < 0 { return [] }
                tokens.append(Token(range: NSRange(location: i, length: end - i), kind: .comment))
                i = end
                continue
            }

            var cursor = i + 1
            if cursor < count && units[cursor] == 0x2F { cursor += 1 }
            if cursor < count && (units[cursor] == 0x21 || units[cursor] == 0x3F) { cursor += 1 }
            guard cursor < count,
                  let (_, firstStep) = markupIdentifierScalar(at: cursor, in: units, allowContinuation: false) else {
                i += 1
                continue
            }
            cursor += firstStep
            while cursor < count {
                if shouldAbort(at: cursor) { return [] }
                guard let (_, step) = markupIdentifierScalar(at: cursor, in: units, allowContinuation: true) else { break }
                cursor += step
            }
            tokens.append(Token(range: NSRange(location: i, length: cursor - i), kind: .tag))

            while cursor < count && tokens.count < tokenLimit {
                if shouldAbort(at: cursor) { return [] }
                let u = units[cursor]
                if u == 0x3E {
                    tokens.append(Token(range: NSRange(location: cursor, length: 1), kind: .tag))
                    cursor += 1
                    break
                }
                if u == 0x2F, cursor + 1 < count, units[cursor + 1] == 0x3E {
                    tokens.append(Token(range: NSRange(location: cursor, length: 2), kind: .tag))
                    cursor += 2
                    break
                }
                if u == 0x3C {
                    break
                }
                if u == 0x22 || u == 0x27 {
                    var strEnd = cursor + 1
                    var closed = false
                    while strEnd < count {
                        if shouldAbort(at: strEnd) { return [] }
                        if units[strEnd] == u {
                            strEnd += 1
                            closed = true
                            break
                        }
                        strEnd += 1
                    }
                    if closed {
                        tokens.append(Token(range: NSRange(location: cursor, length: strEnd - cursor), kind: .string))
                        cursor = strEnd
                    } else {
                        cursor = count
                        break
                    }
                    continue
                }
                if let (_, step) = markupIdentifierScalar(at: cursor, in: units, allowContinuation: false) {
                    let attrStart = cursor
                    cursor += step
                    while cursor < count {
                        if shouldAbort(at: cursor) { return [] }
                        guard let (_, contStep) = markupIdentifierScalar(at: cursor, in: units, allowContinuation: true) else {
                            break
                        }
                        cursor += contStep
                    }
                    tokens.append(Token(range: NSRange(location: attrStart, length: cursor - attrStart), kind: .attribute))
                    continue
                }
                cursor += 1
            }
            i = cursor
        }
        return tokens
    }

    private static func matchesASCII(_ units: [UInt16], at index: Int, pattern: [UInt16]) -> Bool {
        guard index + pattern.count <= units.count else { return false }
        for offset in pattern.indices where units[index + offset] != pattern[offset] {
            return false
        }
        return true
    }

    private static func scanUntilTriple(
        from start: Int,
        a: UInt16,
        b: UInt16,
        c: UInt16,
        in units: [UInt16],
        shouldAbort: (Int) -> Bool
    ) -> Int {
        var j = start
        let count = units.count
        while j < count {
            if shouldAbort(j) { return -1 }
            if units[j] == a && j + 2 < count && units[j + 1] == b && units[j + 2] == c {
                return j + 3
            }
            j += 1
        }
        return count
    }

    private static func markupIdentifierScalar(
        at index: Int,
        in units: [UInt16],
        allowContinuation: Bool
    ) -> (scalar: UnicodeScalar, step: Int)? {
        let u = units[index]
        if u < 0x80 {
            if (u >= 0x41 && u <= 0x5A) || (u >= 0x61 && u <= 0x7A) || u == 0x5F {
                return UnicodeScalar(u).map { ($0, 1) }
            }
            if allowContinuation && ((u >= 0x30 && u <= 0x39) || u == 0x2E || u == 0x3A || u == 0x2D) {
                return (UnicodeScalar(UInt8(u)), 1)
            }
            return nil
        }

        let scalar: UnicodeScalar
        let step: Int
        if UTF16.isLeadSurrogate(u) {
            guard index + 1 < units.count else { return nil }
            let trail = units[index + 1]
            guard UTF16.isTrailSurrogate(trail),
                  let decoded = UnicodeScalar(0x10000 + ((UInt32(u) - 0xD800) << 10) + (UInt32(trail) - 0xDC00)) else {
                return nil
            }
            scalar = decoded
            step = 2
        } else if UTF16.isTrailSurrogate(u) {
            return nil
        } else if let bmp = UnicodeScalar(u) {
            scalar = bmp
            step = 1
        } else {
            return nil
        }

        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter:
            return (scalar, step)
        case .decimalNumber, .letterNumber, .otherNumber:
            return allowContinuation ? (scalar, step) : nil
        default:
            return nil
        }
    }
}
