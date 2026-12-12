import Foundation
import Testing
@testable import KongClipCore

@MainActor
struct AppSettingsTests {
    let clock = Clock()

    func makeDefaults() -> UserDefaults { InMemoryDefaults() }

    @Test func defaults() {
        let settings = AppSettings(defaults: makeDefaults())
        let s = settings.snapshot
        #expect(s.shortcut == .defaultShortcut)
        #expect(s.popupPlacement == .caretOrCursor)
        #expect(s.autoPaste)
        #expect(!s.defaultPastePlainText)
        #expect(s.showImagePreviewPopover)
        #expect(s.maxUnpinnedItems == 100)
        #expect(s.retentionDays == 7)
        #expect(s.captureImages)
        #expect(!s.screenImagesBeforeSaving)
        #expect(s.ignoreConcealedTypes)
        #expect(s.ignoredBundleIDs == PasteboardPrivacyFilter.defaultBlockedBundleIDs.sorted())
        #expect(s.themeOverride == .system)
    }

    @Test func persistsRoundTrip() {
        let defaults = makeDefaults()
        let settings = AppSettings(defaults: defaults)
        settings.snapshot.shortcut = HotKeyShortcut(keyCode: 49, carbonModifiers: HotKeyShortcut.optionMask)
        settings.snapshot.popupPlacement = .screenCenter
        settings.snapshot.autoPaste = false
        settings.snapshot.defaultPastePlainText = true
        settings.snapshot.screenImagesBeforeSaving = true
        settings.snapshot.maxUnpinnedItems = 500
        settings.snapshot.retentionDays = 0
        settings.snapshot.ignoredBundleIDs = ["com.example.app"]
        settings.snapshot.themeOverride = .dark
        #expect(defaults.data(forKey: AppSettings.defaultsKey) != nil)

        let reloaded = AppSettings(defaults: defaults)
        #expect(reloaded.snapshot == settings.snapshot)
        #expect(reloaded.snapshot.retentionDays == 0)
        #expect(reloaded.snapshot.shortcut.displayString == "⌥Space")
    }

    @Test func corruptDataFallsBackToDefaults() {
        let defaults = makeDefaults()
        defaults.set(Data("not json".utf8), forKey: AppSettings.defaultsKey)
        #expect(AppSettings(defaults: defaults).snapshot == SettingsSnapshot())
    }

    @Test func missingAndInvalidFieldsFallBackIndividually() {
        let defaults = makeDefaults()
        let json = #"{"autoPaste": false, "maxUnpinnedItems": 77, "retentionDays": "x", "themeOverride": "dark"}"#
        defaults.set(Data(json.utf8), forKey: AppSettings.defaultsKey)
        let s = AppSettings(defaults: defaults).snapshot
        #expect(!s.autoPaste)
        #expect(s.themeOverride == .dark)
        #expect(s.maxUnpinnedItems == 100)
        #expect(s.retentionDays == 7)
        #expect(s.shortcut == .defaultShortcut)
    }

    @Test func rejectsUnsupportedValuesOnAssignment() {
        let settings = AppSettings(defaults: makeDefaults())
        settings.snapshot.maxUnpinnedItems = 3
        settings.snapshot.shortcut = HotKeyShortcut(keyCode: 12, carbonModifiers: HotKeyShortcut.commandMask)
        settings.snapshot.ignoredBundleIDs = [" com.a ", "com.a", ""]
        #expect(settings.snapshot.maxUnpinnedItems == 100)
        #expect(settings.snapshot.shortcut == .defaultShortcut)
        #expect(settings.snapshot.ignoredBundleIDs == ["com.a"])
    }

    func capture(_ store: ClipStore, _ text: String, source: String? = nil) {
        store.capture(textSnapshot(text, source: source), changeCount: Int.random(in: 1...Int.max))
    }

    @Test func applySettingsTightensHistoryLimit() {
        let store = ClipStore(persistence: nil, maxUnpinnedItems: 500, now: { [clock] in clock.now })
        for i in 0..<60 {
            capture(store, "item \(i)")
            clock.advance(1)
        }
        var snapshot = SettingsSnapshot()
        snapshot.maxUnpinnedItems = 50
        store.applySettings(snapshot)
        #expect(store.maxUnpinnedItems == 50)
        #expect(store.items.count == 50)
        #expect(store.items.first?.plainText == "item 59")
    }

    @Test func applySettingsRetention() {
        let store = ClipStore(persistence: nil, now: { [clock] in clock.now })
        var snapshot = SettingsSnapshot()
        snapshot.retentionDays = 0
        store.applySettings(snapshot)
        capture(store, "old")
        clock.advance(400 * 86_400)
        store.pruneExpired()
        #expect(store.items.map(\.plainText) == ["old"])

        snapshot.retentionDays = 1
        store.applySettings(snapshot)
        #expect(store.retentionDays == 1)
        #expect(store.items.isEmpty)
    }

    @Test func applySettingsUpdatesPrivacyFilterAndCapture() {
        let store = ClipStore(persistence: nil, now: { [clock] in clock.now })
        var snapshot = SettingsSnapshot()
        snapshot.ignoredBundleIDs = ["com.example.blocked"]
        snapshot.ignoreConcealedTypes = false
        snapshot.captureImages = false
        store.applySettings(snapshot)
        #expect(!store.captureImages)
        capture(store, "secret", source: "com.example.blocked")
        capture(store, "from 1Password", source: "com.1password.1password")
        store.capture(
            PasteboardSnapshot(types: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"], string: "concealed"),
            changeCount: 42
        )
        #expect(Set(store.items.map(\.plainText)) == ["from 1Password", "concealed"])
    }

    @Test func clearAllIncludingPinnedRemovesEverything() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let persistence = HistoryPersistence(storageDirectory: dir)
        let store = ClipStore(persistence: persistence, now: { [clock] in clock.now })
        capture(store, "keep me")
        store.togglePin(id: store.items[0].id)
        store.capture(PasteboardSnapshot(types: ["public.png"], imageData: samplePNG()), changeCount: 7)
        capture(store, "recent")
        store.clearUnpinned()
        #expect(store.undoSnapshot != nil)
        let generation = store.clearGeneration

        store.clearAllIncludingPinned()

        #expect(store.items.isEmpty)
        #expect(store.undoSnapshot == nil)
        #expect(store.selectedID == nil)
        #expect(store.clearGeneration != generation)
        #expect(try persistence.load().isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: persistence.imagesDirectory.path).isEmpty)
    }

    @Test func storageUsageCountsFiles() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let persistence = HistoryPersistence(storageDirectory: dir)
        #expect(persistence.storageUsage().totalBytes == 0)
        #expect(persistence.storageUsage().imageCount == 0)

        let store = ClipStore(persistence: persistence, now: { [clock] in clock.now })
        capture(store, "text")
        store.capture(PasteboardSnapshot(types: ["public.png"], imageData: samplePNG()), changeCount: 9)
        store.capture(PasteboardSnapshot(types: ["public.png"], imageData: samplePNG(width: 5, height: 5)), changeCount: 10)

        let usage = persistence.storageUsage()
        #expect(usage.imageCount == 2)
        #expect(usage.totalBytes > 0)
        #expect(usage.directoryURL == dir)
    }
}
