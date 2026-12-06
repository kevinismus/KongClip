import Foundation

public struct ClipItem: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var kind: ClipKind
    public var contentHash: String
    public var createdAt: Date
    public var lastUsedAt: Date
    public var isPinned: Bool
    public var sourceBundleID: String?
    public var title: String?
    public var ocrText: String?

    public init(
        id: UUID = UUID(),
        kind: ClipKind,
        contentHash: String,
        createdAt: Date,
        lastUsedAt: Date? = nil,
        isPinned: Bool = false,
        sourceBundleID: String? = nil,
        title: String? = nil,
        ocrText: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.contentHash = contentHash
        self.createdAt = createdAt
        self.lastUsedAt = lastUsedAt ?? createdAt
        self.isPinned = isPinned
        self.sourceBundleID = sourceBundleID
        self.title = title
        self.ocrText = ocrText
    }

    private enum CodingKeys: String, CodingKey {
        case id, kind, contentHash, createdAt, lastUsedAt, isPinned, sourceBundleID, title, ocrText
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        kind = try container.decode(ClipKind.self, forKey: .kind)
        contentHash = try container.decode(String.self, forKey: .contentHash)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        lastUsedAt = try container.decode(Date.self, forKey: .lastUsedAt)
        isPinned = try container.decode(Bool.self, forKey: .isPinned)
        sourceBundleID = try container.decodeIfPresent(String.self, forKey: .sourceBundleID)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        ocrText = try container.decodeIfPresent(String.self, forKey: .ocrText)
    }
}

extension ClipItem {
    public var imageFilename: String? {
        if case let .image(filename, _, _, _, _) = kind { return filename }
        return nil
    }

    public var hasOCRText: Bool {
        guard let ocrText else { return false }
        return !ocrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var displayTitle: String {
        switch kind {
        case let .text(plain, _, _):
            return Self.singleLine(plain)
        case let .url(urlString, _):
            return urlString
        case let .code(snippet):
            return Self.singleLine(snippet)
        case let .image(filename, _, _, _, _):
            if let title, !title.isEmpty { return title }
            return Self.isGeneratedImageName(filename) ? "Copied Image" : filename
        case let .files(paths):
            guard let first = paths.first else { return "Copied Files" }
            let name = (first as NSString).lastPathComponent
            if paths.count == 1 { return name }
            return "\(name) +\(paths.count - 1) more"
        }
    }

    public var subtitle: String? {
        switch kind {
        case .text, .code:
            return nil
        case let .url(urlString, title):
            if let title, !title.isEmpty { return title }
            return URL(string: urlString)?.host()
        case let .image(_, width, height, _, format):
            return "\(width) × \(height) · \(format.uppercased()) Image"
        case let .files(paths):
            guard let first = paths.first else { return nil }
            let dir = ((first as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath
            return paths.count == 1 ? dir : "\(paths.count) files · \(dir)"
        }
    }

    public var plainText: String {
        switch kind {
        case let .text(plain, _, _): return plain
        case let .url(urlString, _): return urlString
        case let .code(snippet): return snippet
        case let .image(filename, _, _, _, _): return filename
        case let .files(paths): return paths.joined(separator: "\n")
        }
    }

    public var metadataSummary: String {
        switch kind {
        case let .text(plain, _, _), let .code(plain):
            let chars = plain.count
            let lines = plain.reduce(into: 1) { if $1 == "\n" { $0 += 1 } }
            let words = plain.split(whereSeparator: \.isWhitespace).count
            if lines > 1 {
                return "\(lines) lines · \(words) words · \(chars) chars"
            }
            return "\(words) \(words == 1 ? "word" : "words") · \(chars) chars"
        case let .url(urlString, _):
            return URL(string: urlString)?.host() ?? "URL"
        case let .image(_, width, height, byteCount, format):
            let kb = max(1, byteCount / 1024)
            let sizeStr = kb >= 1024 ? String(format: "%.1f MB", Double(kb) / 1024.0) : "\(kb) KB"
            return "\(width) × \(height) · \(format.uppercased()) · \(sizeStr)"
        case let .files(paths):
            return "\(paths.count) \(paths.count == 1 ? "file" : "files")"
        }
    }

    public var searchableText: String {
        var parts = [displayTitle, plainText]
        if let subtitle { parts.append(subtitle) }
        if let ocrText, !ocrText.isEmpty { parts.append(ocrText) }
        if let sourceBundleID { parts.append(sourceBundleID) }
        return parts.joined(separator: "\n")
    }

    public func matches(_ query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        return matchesTrimmed(trimmed)
    }

    public func matchesTrimmed(_ trimmed: String) -> Bool {
        ClipSearchEngine.matchScore(item: self, query: trimmed) != nil
    }

    private static func singleLine(_ text: String, maxChars: Int = 240) -> String {
        var result = ""
        result.reserveCapacity(min(text.count, maxChars))
        var pendingSpace = false
        for char in text {
            if char.isNewline || char == " " || char == "\t" {
                if !result.isEmpty { pendingSpace = true }
                continue
            }
            if pendingSpace {
                if result.count >= maxChars { break }
                result.append(" ")
                pendingSpace = false
            }
            if result.count >= maxChars { break }
            result.append(char)
        }
        return result
    }

    private static func isGeneratedImageName(_ filename: String) -> Bool {
        let stem = (filename as NSString).deletingPathExtension
        return stem.count >= 32 && stem.allSatisfy(\.isHexDigit)
    }
}
