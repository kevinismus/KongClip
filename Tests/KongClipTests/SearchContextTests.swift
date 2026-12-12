import Foundation
import KongClipCore
import Testing

@Suite struct SearchContextTests {
    @Test @MainActor func appFiltersUseNamesAndBundleIDsWithoutMatchingClipContents() {
        let store = ClipStore(persistence: nil)
        store.sourceAppName = { $0 == "com.example.editor" ? "Visual Studio Code" : nil }
        store.capture(textSnapshot("let invoice = 42", source: "com.example.editor"), changeCount: 1)
        store.capture(textSnapshot("Visual Studio Code invoice", source: "com.apple.Safari"), changeCount: 2)
        store.searchQuery = #"app:"Visual Studio Code" invoice"#
        #expect(store.visibleItems.map(\.plainText) == ["let invoice = 42"])
        store.searchQuery = "APP:safari invoice"
        #expect(store.visibleItems.map(\.plainText) == ["Visual Studio Code invoice"])
        store.searchQuery = "app:editor missing"
        #expect(store.visibleItems.isEmpty)
        store.searchQuery = "studio"
        #expect(store.visibleItems.count == 2)
    }

    @Test @MainActor func switchingTabsRemovesOnlyConflictingInlineFilter() {
        let store = ClipStore(persistence: nil)
        store.searchQuery = #"app:"Visual Studio Code" type:url release"#
        #expect(store.effectiveFilter == .links)
        store.selectFilter(.code)
        #expect(store.searchQuery == #"app:"Visual Studio Code" release"#)
        #expect(store.effectiveFilter == .code)
    }

    @Test func internalImageHashesAreNotSearchable() {
        let image = ClipItem(kind: .image(filename: String(repeating: "abcdefff", count: 8) + ".png",
                                          width: 100, height: 80, byteCount: 12, format: "PNG"),
                             contentHash: "image", createdAt: Date(), ocrText: "Receipt for lunch")
        #expect(!image.matches("feed"))
        #expect(image.matches("receipt"))
    }

    @Test func excerptsFindDeepUnicodeMatchesAndPreserveOriginalCase() {
        let text = String(repeating: "🍎\n", count: 5_000) + "École invoice 2026"
        for length in [90, 4_000] {
            let excerpt = SearchExcerpt.excerpt(text, query: "école", before: 48, limit: length)
            #expect(excerpt.contains("École invoice"))
            #expect(excerpt.filter(\.isNewline).count <= 2)
            #expect(SearchExcerpt.ranges(in: excerpt, query: "école").map { String(excerpt[$0]) } == ["École"])
        }
    }

    @Test func highlightsFollowFuzzyAndMultiTokenResults() {
        let text = "KongClip release\nnotes"
        let fuzzy = SearchExcerpt.ranges(in: text, query: "kclip")
        #expect(fuzzy.map { String(text[$0]) }.joined() == "KClip")
        let tokens = SearchExcerpt.ranges(in: text, query: "release notes")
        #expect(tokens.map { String(text[$0]) } == ["release", "notes"])
        #expect(SearchExcerpt.ranges(in: text, query: "").isEmpty)
    }
}
