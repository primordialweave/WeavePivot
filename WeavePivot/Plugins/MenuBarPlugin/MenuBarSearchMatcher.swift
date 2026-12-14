import CoreFoundation
import Foundation
import Synchronization

/// 100% offline search token builder and matcher for 敛星 (`MB-P1-02`).
/// Supports localized app names, bundle IDs, English word initials (`dd` → `Docker Desktop`),
/// and Chinese Pinyin full/initial acronyms (`wyy` / `wangyi` → `网易云音乐`) via `CFStringTransform`.
public enum MenuBarSearchMatcher {
    private static let tokenCache = Mutex<[String: String]>([:])
    private static let maxCacheEntries = 256

    /// Returns space-separated lowercase search tokens (full Pinyin, Pinyin initials, English word initials)
    /// for `appName`, suitable for fast keystroke filtering inside SwiftUI views without re-running `CFStringTransform`.
    public static func searchTokens(for appName: String) -> String {
        let trimmed = appName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        if let cached = tokenCache.withLock({ $0[trimmed] }) {
            return cached
        }

        var parts: [String] = []
        let lowered = trimmed.lowercased()

        // 1. Word initials from original name (e.g., "Docker Desktop" -> "dd", "Visual Studio Code" -> "vsc").
        let originalInitials = wordInitials(from: lowered)
        if !originalInitials.isEmpty {
            parts.append(originalInitials)
        }

        // 2. CamelCase initials (e.g., "WeavePivot" -> "wp", "OnePassword" -> "op").
        let camelInitials = camelCaseInitials(from: trimmed)
        if !camelInitials.isEmpty && camelInitials != originalInitials {
            parts.append(camelInitials)
        }

        // 3. Offline Pinyin transliteration for non-ASCII / CJK names via CFStringTransform.
        if trimmed.unicodeScalars.contains(where: { !$0.isASCII }) {
            let mutable = NSMutableString(string: trimmed) as CFMutableString
            CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
            CFStringTransform(mutable, nil, kCFStringTransformStripCombiningMarks, false)
            let latin = (mutable as String).lowercased()
            let syllables = latin
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
            if !syllables.isEmpty {
                let fullPinyin = syllables.joined()
                let pinyinInitials = syllables.compactMap(\.first).map(String.init).joined()
                if !fullPinyin.isEmpty {
                    parts.append(fullPinyin)
                }
                if !pinyinInitials.isEmpty && pinyinInitials != fullPinyin {
                    parts.append(pinyinInitials)
                }
            }
        }

        let joined = parts.joined(separator: " ")
        tokenCache.withLock { cache in
            if cache.count >= maxCacheEntries {
                cache.removeAll(keepingCapacity: true)
            }
            cache[trimmed] = joined
        }
        return joined
    }

    /// Returns `true` when `query` matches `appName`, `bundleID`, or precomputed/derived offline tokens.
    public static func matches(
        query: String,
        appName: String,
        bundleID: String,
        precomputedTokens: String? = nil
    ) -> Bool {
        let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalizedQuery.isEmpty else { return true }
        if appName.lowercased().contains(normalizedQuery) { return true }
        if bundleID.lowercased().contains(normalizedQuery) { return true }

        let tokens = precomputedTokens ?? searchTokens(for: appName)
        if !tokens.isEmpty && tokens.contains(normalizedQuery) {
            return true
        }
        // Compact query (stripping spaces) against compact tokens for queries like "wang yi".
        let compactQuery = normalizedQuery.replacingOccurrences(of: " ", with: "")
        if compactQuery != normalizedQuery, !tokens.isEmpty, tokens.contains(compactQuery) {
            return true
        }
        return false
    }

    private static func wordInitials(from lowered: String) -> String {
        let words = lowered
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        guard words.count >= 2 else { return "" }
        return words.compactMap(\.first).map(String.init).joined()
    }

    private static func camelCaseInitials(from original: String) -> String {
        var initials: [Character] = []
        var previousWasLowerOrDigit = false
        var atWordStart = true
        for ch in original {
            if !ch.isLetter && !ch.isNumber {
                atWordStart = true
                previousWasLowerOrDigit = false
                continue
            }
            if atWordStart || (ch.isUppercase && previousWasLowerOrDigit) {
                initials.append(contentsOf: ch.lowercased())
            }
            atWordStart = false
            previousWasLowerOrDigit = ch.isLowercase || ch.isNumber
        }
        return initials.count >= 2 ? String(initials) : ""
    }
}
