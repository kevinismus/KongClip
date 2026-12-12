import Foundation

public enum ClipFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case pinned
    case images
    case links
    case code

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: "All"
        case .pinned: "Pinned"
        case .images: "Images"
        case .links: "Links"
        case .code: "Code"
        }
    }

    public func matches(_ item: ClipItem) -> Bool {
        switch self {
        case .all:
            return true
        case .pinned:
            return item.isPinned
        case .images:
            if case .image = item.kind { return true }
            return false
        case .links:
            if case .url = item.kind { return true }
            return false
        case .code:
            if case .code = item.kind { return true }
            return false
        }
    }
}

/// Spotlight-style ranked fuzzy + multi-token search engine with inline `type:` filters.
public enum ClipSearchEngine {
    public struct ParsedQuery: Equatable, Sendable {
        public var filterOverride: ClipFilter?
        public var colorOnly: Bool = false
        public var filesOnly: Bool = false
        public var sourceApp: String?
        public var textQuery: String = ""
    }

    static func queryTokens(_ raw: String) -> [String] {
        raw.matches(of: #/(?i)app:"[^"]+"|\S+/#).map { String($0.output) }
    }

    public static func parseQuery(_ raw: String) -> ParsedQuery {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ParsedQuery() }

        var parsed = ParsedQuery()
        var freeTokens: [String] = []
        for token in queryTokens(trimmed) {
            let lower = token.lowercased()
            switch lower {
            case "type:image", "type:images", "type:img", "is:image":
                parsed.filterOverride = .images
            case "type:url", "type:link", "type:links", "is:link":
                parsed.filterOverride = .links
            case "type:code", "is:code":
                parsed.filterOverride = .code
            case "type:pin", "type:pinned", "is:pinned", "is:pin":
                parsed.filterOverride = .pinned
            case "type:color", "type:colour", "is:color":
                parsed.colorOnly = true
            case "type:file", "type:files", "is:file":
                parsed.filesOnly = true
            case _ where lower.hasPrefix("app:") && lower.count > 4:
                let source = String(token.dropFirst(4)).trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
                if !source.isEmpty { parsed.sourceApp = source }
            default:
                freeTokens.append(token)
            }
        }
        parsed.textQuery = freeTokens.joined(separator: " ")
        return parsed
    }

    public static func filterAndRank(
        items: [ClipItem],
        query rawQuery: String,
        activeFilter: ClipFilter,
        appName: (String) -> String? = { _ in nil }
    ) -> (pinned: [ClipItem], recent: [ClipItem]) {
        let parsed = parseQuery(rawQuery)
        let effectiveFilter = parsed.filterOverride ?? activeFilter
        let freeQuery = parsed.textQuery

        var pinnedScored: [(item: ClipItem, score: Int)] = []
        var recentScored: [(item: ClipItem, score: Int)] = []

        for item in items {
            if effectiveFilter != .all && !effectiveFilter.matches(item) { continue }
            if parsed.colorOnly && ColorSwatch.parse(item.plainText) == nil { continue }
            if parsed.filesOnly {
                if case .files = item.kind {} else { continue }
            }

            let name = parsed.sourceApp == nil && freeQuery.isEmpty ? nil : item.sourceBundleID.flatMap(appName)
            if let source = parsed.sourceApp {
                guard name?.localizedCaseInsensitiveContains(source) == true ||
                      item.sourceBundleID?.localizedCaseInsensitiveContains(source) == true else { continue }
            }

            let score: Int
            if freeQuery.isEmpty {
                score = 0
            } else {
                guard let matchedScore = matchScore(item: item, query: freeQuery, appName: name) else { continue }
                score = matchedScore
            }

            if item.isPinned {
                pinnedScored.append((item, score))
            } else {
                recentScored.append((item, score))
            }
        }

        if !freeQuery.isEmpty {
            pinnedScored.sort { lhs, rhs in
                lhs.score != rhs.score ? lhs.score > rhs.score : lhs.item.lastUsedAt > rhs.item.lastUsedAt
            }
            recentScored.sort { lhs, rhs in
                lhs.score != rhs.score ? lhs.score > rhs.score : lhs.item.lastUsedAt > rhs.item.lastUsedAt
            }
        }

        return (pinnedScored.map(\.item), recentScored.map(\.item))
    }

    public static func matchScore(item: ClipItem, query: String, appName: String? = nil) -> Int? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return 0 }

        var fields: [(text: String, weight: Int)] = [(item.displayTitle, 40)]
        switch item.kind {
        case .image: break // The backing filename is a content hash.
        default: fields.append((item.plainText, 20))
        }
        if let appName { fields.append((appName, 12)) }
        if let title = item.title, !title.isEmpty {
            fields.append((title, 35))
        }
        if let subtitle = item.subtitle, !subtitle.isEmpty {
            fields.append((subtitle, 15))
        }
        if let ocr = item.ocrText, !ocr.isEmpty {
            fields.append((ocr, 25))
        }
        if let bundle = item.sourceBundleID, !bundle.isEmpty {
            fields.append((bundle, 10))
        }

        var best: Int?
        for field in fields {
            if let s = scoreText(field.text, query: q) {
                let weighted = s + field.weight
                if best == nil || weighted > best! {
                    best = weighted
                }
            }
        }
        if let best { return best }

        // Multi-token AND across combined searchable text (e.g. "gh pr" or "apple design").
        let tokens = q.split(whereSeparator: \.isWhitespace).map(String.init)
        if tokens.count > 1 {
            let combined = fields.map(\.text).joined(separator: "\n").lowercased()
            var tokenScore = 0
            for token in tokens {
                if combined.contains(token) {
                    tokenScore += 220
                } else if let fuzzy = fuzzySubsequenceScore(in: combined, query: token) {
                    tokenScore += fuzzy / 2
                } else {
                    return nil
                }
            }
            return tokenScore
        }

        return nil
    }

    private static func scoreText(_ text: String, query: String) -> Int? {
        guard !text.isEmpty else { return nil }
        let prefixLen = min(text.count, 4_096)
        let prefixLower = (text.count > prefixLen ? String(text.prefix(prefixLen)) : text).lowercased()

        if text.count <= prefixLen, prefixLower == query { return 1_200 }
        if prefixLower.hasPrefix(query) { return 1_000 }

        if let range = prefixLower.range(of: query) {
            let isBoundary: Bool
            if range.lowerBound == prefixLower.startIndex {
                isBoundary = true
            } else {
                let prev = prefixLower[prefixLower.index(before: range.lowerBound)]
                isBoundary = !prev.isLetter && !prev.isNumber
            }
            return isBoundary ? 750 : 520
        }

        // Full-text exact substring match beyond the 4,096-character scoring prefix.
        if text.count > prefixLen, text.localizedCaseInsensitiveContains(query) {
            return 500
        }

        // Collapse whitespace when query contains spaces (matches across line breaks).
        if query.contains(" ") {
            let collapsed = text.lowercased().components(separatedBy: .whitespacesAndNewlines)
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            if collapsed.contains(query) { return 480 }
        }

        // Fuzzy subsequence match for short single-token queries (like "kclip" -> "KongClip").
        if !query.contains(" "), query.count >= 2, query.count <= 32 {
            return fuzzySubsequenceScore(in: prefixLower, query: query)
        }

        return nil
    }

    private static func fuzzySubsequenceScore(in haystack: String, query: String) -> Int? {
        // Bound scan length so long texts stay sub-millisecond.
        let bounded = haystack.count > 1_024 ? String(haystack.prefix(1_024)) : haystack
        let qChars = Array(query)
        let hChars = Array(bounded)
        var qi = 0
        var score = 140
        var consecutive = 0
        var prevMatchIndex = -2
        var firstMatchIndex = -1

        for (hi, ch) in hChars.enumerated() {
            if ch == qChars[qi] {
                if firstMatchIndex == -1 { firstMatchIndex = hi }
                if hi == prevMatchIndex + 1 {
                    consecutive += 1
                    score += 24 + consecutive * 6
                } else {
                    consecutive = 0
                }
                if hi == 0 || (!hChars[hi - 1].isLetter && !hChars[hi - 1].isNumber) {
                    score += 28
                }
                prevMatchIndex = hi
                qi += 1
                if qi == qChars.count {
                    let span = hi - firstMatchIndex + 1
                    let compactness = max(0, 60 - (span - qChars.count) * 2)
                    return score + compactness
                }
            }
        }
        return nil
    }
}
