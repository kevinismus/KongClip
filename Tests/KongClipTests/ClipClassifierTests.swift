import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import KongClipCore

struct ClipClassifierTests {
    let classifier = ClipClassifier()

    @Test func plainText() throws {
        let clip = try #require(classifier.classify(textSnapshot("Weekly sync action items and blockers")))
        #expect(clip.kind == .text(plain: "Weekly sync action items and blockers", rtfData: nil, htmlData: nil))
        #expect(clip.contentHash.count == 64)
        #expect(clip.imageData == nil)
    }

    @Test func richTextKeepsRTFAndHTML() throws {
        let rtf = Data("{\\rtf1 Bold}".utf8)
        let html = Data("<b>Bold</b> move".utf8)
        let snapshot = PasteboardSnapshot(types: ["public.rtf", "public.html"], string: "Bold move", rtfData: rtf, htmlData: html)
        let clip = try #require(classifier.classify(snapshot))
        #expect(clip.kind == .text(plain: "Bold move", rtfData: rtf, htmlData: html))
    }

    @Test(arguments: ["https://developer.apple.com/design", "http://example.com/a?b=1", "  https://example.com  "])
    func urls(_ string: String) throws {
        let clip = try #require(classifier.classify(PasteboardSnapshot(types: [], string: string, urlTitle: "Title")))
        guard case let .url(urlString, title) = clip.kind else {
            Issue.record("expected url, got \(clip.kind)")
            return
        }
        #expect(urlString == string.trimmingCharacters(in: .whitespaces))
        #expect(title == "Title")
    }

    @Test(arguments: ["ftp://example.com", "https://example.com and more", "example.com", "https://"])
    func nonURLsAreNotURLs(_ string: String) throws {
        let clip = try #require(classifier.classify(textSnapshot(string)))
        if case .url = clip.kind { Issue.record("\(string) classified as url") }
    }

    @Test(arguments: [
        "const clip = await navigator.clipboard.readText();",
        "func greet() -> String {\n    return \"hi\"\n}",
        "def add(a, b):\n    return a + b",
        "#include <stdio.h>\nint main() { return 0; }"
    ])
    func codeByHeuristics(_ snippet: String) throws {
        let clip = try #require(classifier.classify(textSnapshot(snippet, source: "com.apple.Safari")))
        #expect(clip.kind == .code(snippet: snippet))
    }

    @Test func richProseKeepsFormatting() throws {
        let html = Data("<p>Please let me know.</p>".utf8)
        let snapshot = PasteboardSnapshot(types: ["public.html"], string: "Please let me know.\nAna <ana@example.com>", htmlData: html)
        let clip = try #require(classifier.classify(snapshot))
        #expect(clip.kind == .text(plain: "Please let me know.\nAna <ana@example.com>", rtfData: nil, htmlData: html))
    }

    @Test func codeBySourceApp() throws {
        let clip = try #require(classifier.classify(textSnapshot("make build", source: "com.apple.Terminal")))
        #expect(clip.kind == .code(snippet: "make build"))
        let jetbrains = try #require(classifier.classify(textSnapshot("hello", source: "com.jetbrains.intellij")))
        #expect(jetbrains.kind == .code(snippet: "hello"))
    }

    @Test(arguments: [
        "Project milestones and owner assignments for the May release",
        "Dashboard color palette and spacing rules — #f7f5f8 surface, #dddddd border",
        "Call me later; I'm busy.",
        "Please let me know.\nAna <ana@example.com>",
        "Return the class notes to the public library by Friday.",
        "From the team: let us import the deck and return it -> thanks",
        "Agenda:\n  1. Intro\n  2. Budget (draft)"
    ])
    func proseIsNotCode(_ text: String) throws {
        let clip = try #require(classifier.classify(textSnapshot(text)))
        #expect(clip.kind == .text(plain: text, rtfData: nil, htmlData: nil))
    }

    @Test func pngImage() throws {
        let png = samplePNG(width: 4, height: 3)
        let clip = try #require(classifier.classify(PasteboardSnapshot(types: ["public.png"], string: "ignored", imageData: png)))
        guard case let .image(filename, width, height, byteCount, format) = clip.kind else {
            Issue.record("expected image")
            return
        }
        #expect(width == 4 && height == 3)
        #expect(format == "PNG")
        #expect(filename == "\(clip.contentHash).png")
        #expect(byteCount == clip.imageData?.count)
        #expect(clip.imageData?.starts(with: [0x89, 0x50, 0x4E, 0x47]) == true)
    }

    @Test func oversizedImageIsDownscaled() throws {
        let small = ClipClassifier(maxRawImageBytes: 10, maxImagePixelSize: 2)
        let clip = try #require(small.classify(PasteboardSnapshot(types: ["public.png"], imageData: samplePNG(width: 8, height: 4))))
        guard case let .image(_, width, height, _, _) = clip.kind else {
            Issue.record("expected image")
            return
        }
        #expect(max(width, height) <= 2)
    }

    @Test func emptyAndInvalidInputsAreSkipped() {
        #expect(classifier.classify(textSnapshot("   \n ")) == nil)
        #expect(classifier.classify(PasteboardSnapshot(types: [])) == nil)
        #expect(classifier.classify(PasteboardSnapshot(types: ["public.png"], imageData: Data([1, 2, 3]))) == nil)
    }

    @Test func sameTextHashesTheSame() throws {
        let a = try #require(classifier.classify(textSnapshot("same")))
        let b = try #require(classifier.classify(textSnapshot("same", source: "com.apple.Notes")))
        #expect(a.contentHash == b.contentHash)
    }

    @Test func screenshotAndImageFileTitles() throws {
        let png = samplePNG(width: 10, height: 6)
        let screenshot = try #require(classifier.classify(PasteboardSnapshot(
            types: ["public.png"],
            imageData: png,
            sourceBundleID: "com.apple.screencaptureui"
        )))
        #expect(screenshot.title == "Screenshot")

        let fileImage = try #require(classifier.classify(PasteboardSnapshot(
            types: ["public.file-url", "public.png"],
            imageData: png,
            imageTitle: "Screenshot 2026-12-05.png"
        )))
        #expect(fileImage.title == "Screenshot 2026-12-05.png")

        let item = ClipItem(kind: fileImage.kind, contentHash: fileImage.contentHash, createdAt: Date(), title: fileImage.title)
        #expect(item.displayTitle == "Screenshot 2026-12-05.png")
    }

    @Test func rotatedSmallJPEGPreservesOrientation() throws {
        let png = samplePNG(width: 6, height: 4)
        let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
        let cgImage = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let jpeg = NSMutableData()
        let dest = try #require(CGImageDestinationCreateWithData(jpeg, UTType.jpeg.identifier as CFString, 1, nil))
        // EXIF orientation 6 = 90° clockwise rotation, which swaps width and height.
        CGImageDestinationAddImage(dest, cgImage, [kCGImagePropertyOrientation: 6] as CFDictionary)
        #expect(CGImageDestinationFinalize(dest))

        let clip = try #require(classifier.classify(PasteboardSnapshot(types: ["public.jpeg"], imageData: jpeg as Data)))
        guard case let .image(_, width, height, _, _) = clip.kind else {
            Issue.record("expected image")
            return
        }
        #expect(width == 4 && height == 6)
    }

    @Test func invalidImageFallsBackToText() throws {
        let snapshot = PasteboardSnapshot(types: ["public.png", "public.utf8-plain-text"], string: "fallback text", imageData: Data([1, 2, 3]))
        let clip = try #require(classifier.classify(snapshot))
        #expect(clip.kind == .text(plain: "fallback text", rtfData: nil, htmlData: nil))
    }

    @Test func oversizedRichDataIsStrippedKeepingPlainText() throws {
        let strict = ClipClassifier(maxRichDataBytes: 10)
        let snapshot = PasteboardSnapshot(
            types: ["public.rtf", "public.html"],
            string: "Keep plain",
            rtfData: Data(repeating: 65, count: 20),
            htmlData: Data("<b>ok</b>".utf8)
        )
        let clip = try #require(strict.classify(snapshot))
        #expect(clip.kind == .text(plain: "Keep plain", rtfData: nil, htmlData: Data("<b>ok</b>".utf8)))
    }
}
