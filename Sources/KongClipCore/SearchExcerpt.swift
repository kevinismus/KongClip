import Foundation

/// A bounded window around the match. Offsets always refer to the original string.
public enum SearchExcerpt {
    public static func ranges(in text: String, query: String) -> [Range<String.Index>] {
        guard !query.isEmpty else { return [] }
        if let phrase = text.range(of: query, options: .caseInsensitive) { return [phrase] }
        let tokens = query.split(whereSeparator: \.isWhitespace)
        if tokens.count > 1 {
            return tokens.compactMap { text.range(of: $0, options: .caseInsensitive) }
                .sorted { $0.lowerBound < $1.lowerBound }
        }
        guard (2...32).contains(query.count) else { return [] }
        var cursor = text.startIndex
        let end = text.prefix(1_024).endIndex
        var matches: [Range<String.Index>] = []
        for character in query {
            guard let range = text.range(of: String(character), options: .caseInsensitive, range: cursor..<end) else { return [] }
            matches.append(range)
            cursor = range.upperBound
        }
        return matches
    }

    public static func excerpt(_ text: String, query: String, before: Int, limit: Int) -> String {
        let anchor = ranges(in: text, query: query).first?.lowerBound ?? text.startIndex
        var start = text.index(anchor, offsetBy: -before, limitedBy: text.startIndex) ?? text.startIndex
        if start != text.startIndex, let space = text[start..<anchor].firstIndex(where: \.isWhitespace) {
            start = text.index(after: space)
        }
        // Keep a match visible even when the preceding lines are very short.
        let breaks = text[start..<anchor].indices.filter { text[$0].isNewline }
        if breaks.count > 2 { start = text.index(after: breaks[breaks.count - 3]) }
        let end = text.index(start, offsetBy: limit, limitedBy: text.endIndex) ?? text.endIndex
        return (start == text.startIndex ? "" : "…") + String(text[start..<end]) + (end == text.endIndex ? "" : "…")
    }
}
