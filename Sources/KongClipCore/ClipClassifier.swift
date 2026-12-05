import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

public struct ClassifiedClip: Equatable, Sendable {
    public var kind: ClipKind
    public var contentHash: String
    public var imageData: Data?
    public var title: String?

    public init(kind: ClipKind, contentHash: String, imageData: Data? = nil, title: String? = nil) {
        self.kind = kind
        self.contentHash = contentHash
        self.imageData = imageData
        self.title = title
    }
}

public struct ClipClassifier: Sendable {
    public static let codeBundleIDs: Set<String> = [
        "com.apple.dt.Xcode",
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "com.microsoft.VSCode",
        "com.microsoft.VSCodeInsiders",
        "com.todesktop.230313mzl4w4u92",
        "com.vscodium",
        "dev.zed.Zed",
        "com.sublimetext.4",
        "com.panic.Nova",
        "dev.warp.Warp-Stable",
        "com.mitchellh.ghostty",
        "com.github.wez.wezterm",
        "net.kovidgoyal.kitty",
        "io.alacritty"
    ]

    public static let codeBundlePrefixes = ["com.jetbrains."]

    public var maxRawImageBytes: Int
    public var maxStoredImageBytes: Int
    public var maxImagePixelSize: Int
    public var maxTextLength: Int

    public init(
        maxRawImageBytes: Int = 20 * 1024 * 1024,
        maxStoredImageBytes: Int = 20 * 1024 * 1024,
        maxImagePixelSize: Int = 4096,
        maxTextLength: Int = 500_000
    ) {
        self.maxRawImageBytes = maxRawImageBytes
        self.maxStoredImageBytes = maxStoredImageBytes
        self.maxImagePixelSize = maxImagePixelSize
        self.maxTextLength = maxTextLength
    }

    public func classify(_ snapshot: PasteboardSnapshot) -> ClassifiedClip? {
        if let imageData = snapshot.imageData, !imageData.isEmpty {
            let resolvedTitle = snapshot.imageTitle
                ?? (snapshot.sourceBundleID == "com.apple.screencaptureui" ? "Screenshot" : nil)
            return classifyImage(imageData, title: resolvedTitle)
        }
        guard let string = snapshot.string,
              !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              string.count <= maxTextLength else { return nil }

        let hash = Self.sha256Hex(Data(("text\u{0}" + string).utf8))
        if let url = Self.webURL(from: string) {
            return ClassifiedClip(kind: .url(urlString: url, title: snapshot.urlTitle), contentHash: hash)
        }
        if isCode(string, sourceBundleID: snapshot.sourceBundleID) {
            return ClassifiedClip(kind: .code(snippet: string), contentHash: hash)
        }
        return ClassifiedClip(
            kind: .text(plain: string, rtfData: snapshot.rtfData, htmlData: snapshot.htmlData),
            contentHash: hash
        )
    }

    public static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public static func webURL(from string: String) -> String? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(where: \.isWhitespace),
              let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty else { return nil }
        return trimmed
    }

    public func isCode(_ string: String, sourceBundleID: String?) -> Bool {
        if let sourceBundleID,
           Self.codeBundleIDs.contains(sourceBundleID)
            || Self.codeBundlePrefixes.contains(where: sourceBundleID.hasPrefix) {
            return true
        }
        return Self.codeScore(string) >= 2
    }

    static func codeScore(_ string: String) -> Int {
        let keywordPatterns = [
            #"^\s*(func|function|def|fn|class|struct|enum|interface|protocol|extension)\s+\w+\s*[(<{:]"#,
            #"\b(const|let|var|val)\s+\w+\s*(:\s*[\w<>\[\]?]+\s*)?=[^=]"#,
            #"^\s*import\s+[\w.{]+.*$"#,
            #"^\s*#(include|import|define)\b"#,
            #"=>|->|::|\+=|-=|===|!==|&&|\|\|"#,
            #"[;{}]\s*$"#,
            #"[\w.]+\([^()]*\)"#,
            #"</[a-zA-Z][\w-]*>"#,
            #"^(\t| {2,})\S"#
        ]
        return keywordPatterns.reduce(0) { score, pattern in
            string.range(of: "(?m)" + pattern, options: .regularExpression) == nil ? score : score + 1
        }
    }

    private func classifyImage(_ raw: Data, title: String?) -> ClassifiedClip? {
        guard let source = CGImageSourceCreateWithData(raw as CFData, nil),
              CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let pixelWidth = properties[kCGImagePropertyPixelWidth] as? Int,
              let pixelHeight = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }

        let tooLarge = raw.count > maxRawImageBytes || max(pixelWidth, pixelHeight) > maxImagePixelSize
        let image: CGImage?
        if tooLarge {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxImagePixelSize
            ]
            image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        } else {
            image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        }
        guard let image, let png = Self.pngData(from: image), png.count <= maxStoredImageBytes else { return nil }

        let hash = Self.sha256Hex(png)
        let kind = ClipKind.image(
            filename: "\(hash).png",
            width: image.width,
            height: image.height,
            byteCount: png.count,
            format: "PNG"
        )
        return ClassifiedClip(kind: kind, contentHash: hash, imageData: png, title: title)
    }

    public static func pngData(from image: CGImage) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
