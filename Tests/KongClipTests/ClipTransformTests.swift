import Foundation
import KongClipCore
import Testing

@Suite struct ClipTransformTests {
    private func textItem(_ text: String) -> ClipItem {
        ClipItem(kind: .text(plain: text, rtfData: nil, htmlData: nil), contentHash: "h", createdAt: Date())
    }

    @Test func stripsTrackingParamsWhilePreservingMeaningfulQuery() {
        let dirty = "https://example.com/article?id=42&utm_source=twitter&utm_medium=social&fbclid=abc123&page=2#top"
        let item = ClipItem(kind: .url(urlString: dirty, title: nil), contentHash: "u", createdAt: Date())
        let cleaned = ClipTransform.cleanURL.apply(to: item)
        #expect(cleaned == "https://example.com/article?id=42&page=2#top")
        #expect(ClipTransform.availableTransforms(for: item).contains(.cleanURL))
    }

    @Test func stripsXShareParamsOnlyOnXHosts() {
        let xURL = "https://x.com/user/status/12345?s=20&t=abcdef"
        #expect(ClipTransform.stripTrackingParams(from: xURL) == "https://x.com/user/status/12345")

        let searchURL = "https://example.com/search?s=swift&t=2"
        #expect(ClipTransform.stripTrackingParams(from: searchURL) == searchURL)
    }

    @Test func formatsAndMinifiesJSON() {
        let raw = "{\"b\":1,\"a\":[2,3]}"
        let item = textItem(raw)
        let available = ClipTransform.availableTransforms(for: item)
        #expect(available.contains(.formatJSON))
        #expect(available.contains(.minifyJSON))

        let formatted = ClipTransform.formatJSON.apply(to: item)
        #expect(formatted?.contains("\n") == true)
        let minified = ClipTransform.minifyJSON.apply(to: textItem(formatted ?? ""))
        #expect(minified == "{\"a\":[2,3],\"b\":1}")
    }

    @Test func textWhitespaceAndCaseTransforms() {
        let messy = "  hello world   \n\n\n  second line  \n"
        #expect(ClipTransform.trimWhitespace.apply(to: textItem(messy)) == "  hello world\n\n  second line")
        #expect(ClipTransform.singleLine.apply(to: textItem("line one\n  line two\tline three")) == "line one line two line three")
        #expect(ClipTransform.camelCase.apply(to: textItem("hello_world_test")) == "helloWorldTest")
        #expect(ClipTransform.snakeCase.apply(to: textItem("helloWorldHTTPServer")) == "hello_world_http_server")
        #expect(ClipTransform.uppercase.apply(to: textItem("KongClip")) == "KONGCLIP")
        #expect(ClipTransform.lowercase.apply(to: textItem("KongClip")) == "kongclip")
        #expect(ClipTransform.markdownQuote.apply(to: textItem("a\nb")) == "> a\n> b")
        #expect(ClipTransform.markdownCodeBlock.apply(to: textItem("let x = 1")) == "```\nlet x = 1\n```")
    }

    @Test func colorSwatchParsesRGBHSLAndConvertsFormats() {
        let hex = ColorSwatch.parse("#007AFF")
        #expect(hex != nil)
        #expect(hex?.rgbString == "rgb(0, 122, 255)")
        #expect(hex?.hslString == "hsl(211, 100%, 50%)")

        let rgb = ColorSwatch.parse("rgb(0, 122, 255)")
        #expect(rgb?.hexString == "#007AFF")

        let hsl = ColorSwatch.parse("hsl(211, 100%, 50%)")
        #expect(hsl != nil)
        #expect(abs((hsl?.b ?? 0) - 1.0) < 0.02)

        let item = textItem("#007AFF")
        #expect(ClipTransform.colorRGB.apply(to: item) == "rgb(0, 122, 255)")
        #expect(ClipTransform.colorSwiftUI.apply(to: item) == "Color(red: 0.000, green: 0.478, blue: 1.000)")

        // Non-finite HSL/RGB inputs must be rejected without crashing.
        #expect(ColorSwatch.parse("hsl(nan, 50%, 50%)") == nil)
        #expect(ColorSwatch.parse("hsl(inf, 50%, 50%)") == nil)
        #expect(ColorSwatch.parse("hsl(-infinity, 50%, 50%)") == nil)
        #expect(ColorSwatch.parse("rgb(nan, 0, 0)") == nil)
    }

    @Test func ocrTransformReturnsRecognizedTextForImages() {
        let imageWithOCR = ClipItem(
            kind: .image(filename: "shot.png", width: 800, height: 600, byteCount: 1000, format: "PNG"),
            contentHash: "i",
            createdAt: Date(),
            ocrText: "Invoice #4092"
        )
        #expect(ClipTransform.availableTransforms(for: imageWithOCR) == [.ocrText])
        #expect(ClipTransform.ocrText.apply(to: imageWithOCR) == "Invoice #4092")

        let imageWithoutOCR = ClipItem(
            kind: .image(filename: "blank.png", width: 800, height: 600, byteCount: 1000, format: "PNG"),
            contentHash: "i2",
            createdAt: Date()
        )
        #expect(ClipTransform.availableTransforms(for: imageWithoutOCR).isEmpty)
    }
}
