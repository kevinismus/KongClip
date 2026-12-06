import Foundation

public enum ClipTransform: String, CaseIterable, Identifiable, Sendable {
    case ocrText
    case cleanURL
    case formatJSON
    case minifyJSON
    case colorHex
    case colorRGB
    case colorHSL
    case colorSwiftUI
    case trimWhitespace
    case singleLine
    case uppercase
    case lowercase
    case titleCase
    case camelCase
    case snakeCase
    case markdownCodeBlock
    case markdownQuote

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .ocrText: "Paste Recognized Text (OCR)"
        case .cleanURL: "Strip URL Tracking Params"
        case .formatJSON: "Format JSON"
        case .minifyJSON: "Minify JSON"
        case .colorHex: "Paste as HEX"
        case .colorRGB: "Paste as RGB"
        case .colorHSL: "Paste as HSL"
        case .colorSwiftUI: "Paste as SwiftUI Color"
        case .trimWhitespace: "Trim & Clean Whitespace"
        case .singleLine: "Join to Single Line"
        case .uppercase: "UPPERCASE"
        case .lowercase: "lowercase"
        case .titleCase: "Title Case"
        case .camelCase: "camelCase"
        case .snakeCase: "snake_case"
        case .markdownCodeBlock: "Wrap in Code Fence"
        case .markdownQuote: "Quote Lines (>)"
        }
    }

    public var symbol: String {
        switch self {
        case .ocrText: "text.viewfinder"
        case .cleanURL: "link.badge.plus"
        case .formatJSON, .minifyJSON: "curlybraces"
        case .colorHex, .colorRGB, .colorHSL, .colorSwiftUI: "paintpalette"
        case .trimWhitespace: "scissors"
        case .singleLine: "text.alignleft"
        case .uppercase, .lowercase, .titleCase, .camelCase, .snakeCase: "textformat"
        case .markdownCodeBlock: "chevron.left.forwardslash.chevron.right"
        case .markdownQuote: "text.quote"
        }
    }

    public static func availableTransforms(for item: ClipItem) -> [ClipTransform] {
        switch item.kind {
        case .image:
            if let ocr = item.ocrText, !ocr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return [.ocrText]
            }
            return []
        case let .files(paths):
            return paths.count > 1 ? [.singleLine] : []
        case let .url(urlString, _):
            var list: [ClipTransform] = []
            if let cleaned = stripTrackingParams(from: urlString), cleaned != urlString {
                list.append(.cleanURL)
            }
            list.append(.markdownQuote)
            return list
        case .text, .code:
            let text = item.plainText
            var list: [ClipTransform] = []
            if ColorSwatch.parse(text) != nil {
                list.append(contentsOf: [.colorHex, .colorRGB, .colorHSL, .colorSwiftUI])
            }
            if isJSON(text) {
                list.append(contentsOf: [.formatJSON, .minifyJSON])
            }
            if let cleaned = stripTrackingParams(from: text), cleaned != text {
                list.append(.cleanURL)
            }
            list.append(contentsOf: [
                .trimWhitespace,
                .singleLine,
                .uppercase,
                .lowercase,
                .titleCase,
                .camelCase,
                .snakeCase,
                .markdownCodeBlock,
                .markdownQuote
            ])
            return list
        }
    }

    public func apply(to item: ClipItem) -> String? {
        switch self {
        case .ocrText:
            guard let ocr = item.ocrText?.trimmingCharacters(in: .whitespacesAndNewlines), !ocr.isEmpty else {
                return nil
            }
            return ocr
        case .cleanURL:
            return Self.stripTrackingParams(from: item.plainText)
        case .formatJSON:
            return Self.reformatJSON(item.plainText, pretty: true)
        case .minifyJSON:
            return Self.reformatJSON(item.plainText, pretty: false)
        case .colorHex:
            return ColorSwatch.parse(item.plainText)?.hexString
        case .colorRGB:
            return ColorSwatch.parse(item.plainText)?.rgbString
        case .colorHSL:
            return ColorSwatch.parse(item.plainText)?.hslString
        case .colorSwiftUI:
            return ColorSwatch.parse(item.plainText)?.swiftUIString
        case .trimWhitespace:
            return Self.trimAndClean(item.plainText)
        case .singleLine:
            return Self.joinSingleLine(item.plainText)
        case .uppercase:
            return item.plainText.uppercased()
        case .lowercase:
            return item.plainText.lowercased()
        case .titleCase:
            return item.plainText.localizedCapitalized
        case .camelCase:
            return Self.toCamelCase(item.plainText)
        case .snakeCase:
            return Self.toSnakeCase(item.plainText)
        case .markdownCodeBlock:
            let trimmed = item.plainText.trimmingCharacters(in: .newlines)
            return "```\n\(trimmed)\n```"
        case .markdownQuote:
            return item.plainText
                .components(separatedBy: .newlines)
                .map { "> \($0)" }
                .joined(separator: "\n")
        }
    }

    private static let trackingParams: Set<String> = [
        "fbclid", "gclid", "dclid", "msclkid", "yclid", "twclid",
        "mc_cid", "mc_eid", "igshid", "si", "ref", "ref_src", "ref_url",
        "spm", "vero_id", "_hsenc", "_hsmi", "mkt_tok", "s", "t"
    ]

    public static func stripTrackingParams(from raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let items = components.queryItems, !items.isEmpty else {
            return nil
        }
        let kept = items.filter { item in
            let lower = item.name.lowercased()
            if lower.hasPrefix("utm_") { return false }
            // Only strip x.com/twitter share params `s` and `t` on x.com/twitter.com hosts.
            if lower == "s" || lower == "t" {
                let host = (components.host ?? "").lowercased()
                if host == "x.com" || host.hasSuffix(".x.com") || host == "twitter.com" || host.hasSuffix(".twitter.com") {
                    return false
                }
                return true
            }
            return !trackingParams.contains(lower)
        }
        components.queryItems = kept.isEmpty ? nil : kept
        return components.string
    }

    public static func isJSON(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (trimmed.hasPrefix("{") && trimmed.hasSuffix("}"))
            || (trimmed.hasPrefix("[") && trimmed.hasSuffix("]")),
              let data = trimmed.data(using: .utf8),
              data.count <= 2 * 1024 * 1024 else { return false }
        return (try? JSONSerialization.jsonObject(with: data, options: [])) != nil
    }

    private static func reformatJSON(_ text: String, pretty: Bool) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = trimmed.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data, options: []) else { return nil }
        var options: JSONSerialization.WritingOptions = [.sortedKeys, .withoutEscapingSlashes]
        if pretty { options.insert(.prettyPrinted) }
        guard let output = try? JSONSerialization.data(withJSONObject: object, options: options) else { return nil }
        return String(data: output, encoding: .utf8)
    }

    private static func trimAndClean(_ text: String) -> String {
        let lines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.replacingOccurrences(of: #"[ \t]+$"#, with: "", options: .regularExpression) }
        var result: [String] = []
        var blankStreak = 0
        for line in lines {
            if line.isEmpty {
                blankStreak += 1
                if blankStreak <= 1, !result.isEmpty { result.append("") }
            } else {
                blankStreak = 0
                result.append(line)
            }
        }
        while result.last == "" { result.removeLast() }
        return result.joined(separator: "\n")
    }

    private static func joinSingleLine(_ text: String) -> String {
        text.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private static func identifierWords(from text: String) -> [String] {
        var words: [String] = []
        var current = ""
        let chars = Array(text)
        for (i, ch) in chars.enumerated() {
            if !ch.isLetter && !ch.isNumber {
                if !current.isEmpty {
                    words.append(current)
                    current = ""
                }
                continue
            }
            if ch.isUppercase, !current.isEmpty {
                let prev = chars[i - 1]
                let nextIsLower = i + 1 < chars.count && chars[i + 1].isLowercase
                if prev.isLowercase || prev.isNumber || (prev.isUppercase && nextIsLower) {
                    words.append(current)
                    current = ""
                }
            }
            current.append(ch)
        }
        if !current.isEmpty { words.append(current) }
        return words
    }

    private static func toCamelCase(_ text: String) -> String {
        let words = identifierWords(from: text)
        guard let first = words.first else { return text }
        let rest = words.dropFirst().map { word -> String in
            let lower = word.lowercased()
            return lower.prefix(1).uppercased() + lower.dropFirst()
        }
        return ([first.lowercased()] + rest).joined()
    }

    private static func toSnakeCase(_ text: String) -> String {
        let words = identifierWords(from: text)
        guard !words.isEmpty else { return text }
        return words.map { $0.lowercased() }.joined(separator: "_")
    }
}
