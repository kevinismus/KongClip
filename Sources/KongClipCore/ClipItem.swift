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

    public init(
        id: UUID = UUID(),
        kind: ClipKind,
        contentHash: String,
        createdAt: Date,
        lastUsedAt: Date? = nil,
        isPinned: Bool = false,
        sourceBundleID: String? = nil,
        title: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.contentHash = contentHash
        self.createdAt = createdAt
        self.lastUsedAt = lastUsedAt ?? createdAt
        self.isPinned = isPinned
        self.sourceBundleID = sourceBundleID
        self.title = title
    }
}

extension ClipItem {
    public var imageFilename: String? {
        if case let .image(filename, _, _, _, _) = kind { return filename }
        return nil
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
        }
    }

    public var plainText: String {
        switch kind {
        case let .text(plain, _, _): return plain
        case let .url(urlString, _): return urlString
        case let .code(snippet): return snippet
        case let .image(filename, _, _, _, _): return filename
        }
    }

    public var searchableText: String {
        var parts = [displayTitle, plainText]
        if let subtitle { parts.append(subtitle) }
        if let sourceBundleID { parts.append(sourceBundleID) }
        return parts.joined(separator: "\n")
    }

    public func matches(_ query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        return searchableText.localizedCaseInsensitiveContains(trimmed)
    }

    private static func singleLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private static func isGeneratedImageName(_ filename: String) -> Bool {
        let stem = (filename as NSString).deletingPathExtension
        return stem.count >= 32 && stem.allSatisfy(\.isHexDigit)
    }
}
