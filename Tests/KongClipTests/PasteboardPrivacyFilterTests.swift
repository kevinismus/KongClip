import Testing
@testable import KongClipCore

struct PasteboardPrivacyFilterTests {
    let filter = PasteboardPrivacyFilter(extraIgnoredBundleIDs: ["com.example.secret"])

    @Test(arguments: Array(PasteboardPrivacyFilter.sensitiveTypes))
    func rejectsSensitiveMarkerTypes(_ type: String) {
        let snapshot = PasteboardSnapshot(types: ["public.utf8-plain-text", type], string: "hunter2")
        #expect(!filter.allows(snapshot))
    }

    @Test(arguments: Array(PasteboardPrivacyFilter.ignoredBundleIDs) + ["com.example.secret"])
    func rejectsPasswordManagerSources(_ bundleID: String) {
        #expect(!filter.allows(textSnapshot("hunter2", source: bundleID)))
    }

    @Test func acceptsOrdinaryClips() {
        #expect(filter.allows(textSnapshot("Hello", source: "com.apple.Safari")))
        #expect(filter.allows(textSnapshot("Hello", source: nil)))
        #expect(filter.allows(PasteboardSnapshot(types: ["public.png"], imageData: samplePNG())))
    }
}
