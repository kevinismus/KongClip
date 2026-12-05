import Foundation
import Testing
@testable import KongClipCore

@MainActor
struct ClipStoreTests {
    let clock = Clock()

    func makeStore(persistence: HistoryPersistence? = nil, max: Int = 100) -> ClipStore {
        let clock = self.clock
        return ClipStore(persistence: persistence, maxUnpinnedItems: max, now: { clock.now })
    }

    @discardableResult
    func capture(_ store: ClipStore, _ text: String, changeCount: Int = Int.random(in: 1...Int.max)) -> Bool {
        store.capture(textSnapshot(text), changeCount: changeCount)
    }

    @Test func capturesNewestFirst() {
        let store = makeStore()
        capture(store, "one")
        clock.advance(1)
        capture(store, "two")
        #expect(store.items.map(\.plainText) == ["two", "one"])
    }

    @Test func dedupBumpsRecencyAndKeepsPin() throws {
        let store = makeStore()
        capture(store, "alpha")
        clock.advance(1)
        capture(store, "beta")
        let alpha = try #require(store.items.first { $0.plainText == "alpha" })
        store.togglePin(id: alpha.id)
        clock.advance(1)
        capture(store, "gamma")
        clock.advance(1)
        capture(store, "alpha")

        #expect(store.items.count == 3)
        let bumped = try #require(store.items.first { $0.plainText == "alpha" })
        #expect(bumped.id == alpha.id)
        #expect(bumped.isPinned)
        #expect(bumped.lastUsedAt == clock.now)
        #expect(bumped.createdAt == alpha.createdAt)

        clock.advance(1)
        capture(store, "beta")
        #expect(store.filteredRecentItems.map(\.plainText) == ["beta", "gamma"])
    }

    @Test func capsUnpinnedButNotPinned() {
        let store = makeStore()
        for index in 0..<3 {
            capture(store, "pinned \(index)")
            store.togglePin(id: store.items[0].id)
            clock.advance(1)
        }
        for index in 0..<105 {
            capture(store, "item \(index)")
            clock.advance(1)
        }
        #expect(store.items.filter(\.isPinned).count == 3)
        #expect(store.items.filter { !$0.isPinned }.count == 100)
        #expect(store.filteredRecentItems.first?.plainText == "item 104")
        #expect(!store.items.contains { $0.plainText == "item 4" })
        #expect(store.items.contains { $0.plainText == "item 5" })
    }

    @Test func prunesOldUnpinnedOnCaptureAndLoad() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let persistence = HistoryPersistence(storageDirectory: root)
        let store = makeStore(persistence: persistence)
        capture(store, "old pinned")
        store.togglePin(id: store.items[0].id)
        capture(store, "old unpinned")
        clock.advance(6 * 86_400)
        capture(store, "recent")
        clock.advance(86_400 + 1)
        capture(store, "fresh")
        #expect(Set(store.items.map(\.plainText)) == ["old pinned", "recent", "fresh"])

        clock.advance(7 * 86_400 + 1)
        let reloaded = makeStore(persistence: persistence)
        reloaded.load()
        #expect(reloaded.items.map(\.plainText) == ["old pinned"])
        #expect(try persistence.load().map(\.plainText) == ["old pinned"])
    }

    @Test func searchFiltersBothSections() throws {
        let store = makeStore()
        capture(store, "Design review notes")
        store.togglePin(id: store.items[0].id)
        clock.advance(1)
        store.capture(PasteboardSnapshot(types: [], string: "https://developer.apple.com/design", urlTitle: "HIG"), changeCount: 9)
        clock.advance(1)
        store.capture(textSnapshot("const design = 1;", source: "com.apple.dt.Xcode"), changeCount: 10)
        clock.advance(1)
        capture(store, "Weekly sync")

        store.searchQuery = "DESIGN"
        #expect(store.filteredPinnedItems.map(\.plainText) == ["Design review notes"])
        #expect(store.filteredRecentItems.count == 2)

        store.searchQuery = "xcode"
        #expect(store.filteredRecentItems.map(\.plainText) == ["const design = 1;"])
        #expect(store.selectedID == store.filteredRecentItems.first?.id)

        store.searchQuery = "hig"
        #expect(store.filteredRecentItems.map(\.plainText) == ["https://developer.apple.com/design"])

        store.searchQuery = "nothing matches"
        #expect(store.visibleItems.isEmpty)
        #expect(store.selectedID == nil)

        store.searchQuery = ""
        #expect(store.visibleItems.count == 4)
    }

    @Test func clearAllAndUndoRestores() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let persistence = HistoryPersistence(storageDirectory: root)
        let store = makeStore(persistence: persistence)
        capture(store, "keep me")
        store.togglePin(id: store.items[0].id)
        clock.advance(1)
        store.capture(PasteboardSnapshot(types: ["public.png"], imageData: samplePNG()), changeCount: 77)
        clock.advance(1)
        capture(store, "gone soon")
        let before = store.items
        let imageFile = try #require(store.items.compactMap(\.imageFilename).first)

        #expect(store.clearUnpinned())
        #expect(store.items.map(\.plainText) == ["keep me"])
        #expect(store.undoSnapshot?.count == 2)
        #expect(FileManager.default.fileExists(atPath: persistence.imageURL(for: imageFile).path))
        #expect(try persistence.load().count == 1)

        store.undoClear()
        #expect(store.items == before)
        #expect(store.undoSnapshot == nil)
        #expect(try persistence.load() == before)

        store.clearUnpinned()
        store.dismissUndo()
        #expect(!FileManager.default.fileExists(atPath: persistence.imageURL(for: imageFile).path))
        #expect(!store.clearUnpinned())
    }

    @Test func deleteRemovesImageFileAndMovesSelection() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let persistence = HistoryPersistence(storageDirectory: root)
        let store = makeStore(persistence: persistence)
        capture(store, "text")
        clock.advance(1)
        store.capture(PasteboardSnapshot(types: ["public.png"], imageData: samplePNG()), changeCount: 5)
        store.resetSelection()
        let image = try #require(store.selectedItem)
        let file = try #require(image.imageFilename)

        store.delete(id: image.id)
        #expect(store.items.map(\.plainText) == ["text"])
        #expect(store.selectedItem?.plainText == "text")
        #expect(!FileManager.default.fileExists(atPath: persistence.imageURL(for: file).path))
    }

    @Test func selfWriteSuppressionAndPause() {
        let store = makeStore()
        store.markSelfWrite(changeCount: 42)
        #expect(!store.capture(textSnapshot("mine"), changeCount: 42))
        #expect(store.items.isEmpty)
        #expect(store.capture(textSnapshot("theirs"), changeCount: 43))

        store.isCapturePaused = true
        #expect(!store.capture(textSnapshot("paused"), changeCount: 44))
        #expect(store.items.count == 1)
    }

    @Test func unpinningStaleItemKeepsItAtTopOfRecent() throws {
        let store = makeStore()
        capture(store, "old favourite")
        let id = store.items[0].id
        store.togglePin(id: id)
        clock.advance(8 * 86_400)
        capture(store, "new")
        clock.advance(1)
        store.togglePin(id: id)
        #expect(store.filteredRecentItems.map(\.plainText) == ["old favourite", "new"])
        #expect(store.items.first { $0.id == id }?.lastUsedAt == clock.now)
    }

    @Test func corruptHistoryIsQuarantinedNotOverwritten() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let persistence = HistoryPersistence(storageDirectory: root)
        try persistence.writeImage(samplePNG(), filename: "precious.png")
        try Data("not json".utf8).write(to: persistence.historyURL)

        let store = makeStore(persistence: persistence)
        store.load()
        #expect(store.items.isEmpty)
        #expect(store.isOrphanSweepDisabled)
        #expect(!FileManager.default.fileExists(atPath: persistence.historyURL.path))
        let saved = try FileManager.default.contentsOfDirectory(atPath: root.path)
        #expect(saved.contains { $0.hasPrefix("history.corrupt-") })

        capture(store, "after recovery")
        #expect(FileManager.default.fileExists(atPath: persistence.imageURL(for: "precious.png").path))
    }

    @Test func privacyFilterAppliesOnCapture() {
        let store = makeStore()
        #expect(!store.capture(textSnapshot("secret", source: "com.bitwarden.desktop"), changeCount: 1))
        #expect(!store.capture(PasteboardSnapshot(types: ["org.nspasteboard.ConcealedType"], string: "pw"), changeCount: 2))
        #expect(store.items.isEmpty)
    }

    @Test func selectionWrapsAndTogglesPinKeepsSelection() throws {
        let store = makeStore()
        for text in ["a", "b", "c"] {
            capture(store, text)
            clock.advance(1)
        }
        store.resetSelection()
        #expect(store.selectedItem?.plainText == "c")
        store.moveSelection(delta: 1)
        #expect(store.selectedItem?.plainText == "b")
        store.moveSelection(delta: -2)
        #expect(store.selectedItem?.plainText == "a")
        store.moveSelection(delta: 1)
        #expect(store.selectedItem?.plainText == "c")

        let id = try #require(store.selectedID)
        store.togglePin(id: id)
        #expect(store.filteredPinnedItems.map(\.id) == [id])
        #expect(store.selectedID == id)
    }

    @Test func dedupUpdatesRichPayloadWhilePreservingIdentityAndPin() throws {
        let store = makeStore()
        capture(store, "Hello")
        let first = try #require(store.items.first)
        store.togglePin(id: first.id)
        clock.advance(5)

        let rtf = Data("{\\rtf1\\ansi \\b Hello}".utf8)
        let richSnapshot = PasteboardSnapshot(
            types: ["public.utf8-plain-text", "public.rtf"],
            string: "Hello",
            rtfData: rtf,
            sourceBundleID: "com.apple.Notes"
        )
        #expect(store.capture(richSnapshot, changeCount: 99))
        #expect(store.items.count == 1)
        let updated = try #require(store.items.first)
        #expect(updated.id == first.id)
        #expect(updated.isPinned)
        #expect(updated.sourceBundleID == "com.apple.Notes")
        if case let .text(plain, storedRTF, _) = updated.kind {
            #expect(plain == "Hello")
            #expect(storedRTF == rtf)
        } else {
            Issue.record("Expected rich text payload to replace plain text")
        }
    }

    @Test func repeatedClearRecopyAndUndoDoesNotDuplicate() {
        let store = makeStore()
        capture(store, "alpha")
        #expect(store.clearUnpinned())
        clock.advance(1)
        capture(store, "alpha")
        #expect(store.clearUnpinned())
        store.undoClear()
        #expect(store.items.count == 1)
        #expect(store.items.first?.plainText == "alpha")
        #expect(store.items.first?.lastUsedAt == clock.now)
    }

    @Test func pruneExpiredRemovesStaleUnpinnedWhilePaused() {
        let store = makeStore()
        capture(store, "stay pinned")
        store.togglePin(id: store.items[0].id)
        clock.advance(1)
        capture(store, "expire me")
        store.isCapturePaused = true

        clock.advance(8 * 86_400)
        store.pruneExpired()
        #expect(store.items.map(\.plainText) == ["stay pinned"])
    }

    @Test func failedSaveDoesNotDeleteReferencedImages() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let persistence = HistoryPersistence(storageDirectory: root)
        let store = makeStore(persistence: persistence)
        store.capture(PasteboardSnapshot(types: ["public.png"], imageData: samplePNG()), changeCount: 11)
        let imageItem = try #require(store.items.first)
        let filename = try #require(imageItem.imageFilename)

        try FileManager.default.removeItem(at: persistence.historyURL)
        try FileManager.default.createDirectory(at: persistence.historyURL, withIntermediateDirectories: false)
        store.delete(id: imageItem.id)
        #expect(store.lastError != nil)
        #expect(FileManager.default.fileExists(atPath: persistence.imageURL(for: filename).path))
    }

    @Test func asyncPersistenceWritesImagesAndHistoryOffMainAndFlushes() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let persistence = HistoryPersistence(storageDirectory: root)
        let clock = self.clock
        let store = ClipStore(persistence: persistence, persistSynchronously: false, now: { clock.now })

        let png = samplePNG(width: 6, height: 4)
        #expect(store.capture(PasteboardSnapshot(types: ["public.png"], imageData: png), changeCount: 1))
        clock.advance(1)
        #expect(store.capture(textSnapshot("async item"), changeCount: 2))

        store.flushPersistence()
        let loaded = try persistence.load()
        #expect(loaded.count == 2)
        let imageFilename = try #require(loaded.compactMap(\.imageFilename).first)
        #expect(FileManager.default.fileExists(atPath: persistence.imageURL(for: imageFilename).path))
    }

    @Test func staleAsyncImageCompletionDoesNotDemoteNewerTimestamp() throws {
        let store = makeStore()
        let png = samplePNG(width: 4, height: 3)
        let clip = try #require(store.classifier.classify(PasteboardSnapshot(types: ["public.png"], imageData: png)))

        let earlier = clock.now
        clock.advance(10)
        let later = clock.now

        store.ingest(clip, sourceBundleID: "com.apple.Preview", capturedAt: later)
        store.ingest(clip, sourceBundleID: "com.apple.Safari", capturedAt: earlier)

        #expect(store.items.count == 1)
        #expect(store.items[0].lastUsedAt == later)
        #expect(store.items[0].sourceBundleID == "com.apple.Preview")
    }

    @Test func nonDecodingIOErrorOnLoadDoesNotQuarantineOrOverwrite() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let persistence = HistoryPersistence(storageDirectory: root)
        try FileManager.default.createDirectory(at: persistence.historyURL, withIntermediateDirectories: true)

        let store = makeStore(persistence: persistence)
        store.load()
        #expect(store.lastError != nil)
        #expect(store.isPersistenceDisabled)
        #expect(store.isOrphanSweepDisabled)
        #expect(persistence.quarantinedHistoryURLs().isEmpty)
        #expect(FileManager.default.fileExists(atPath: persistence.historyURL.path))
    }

    @Test func clearAllIncludingPinnedDeletesQuarantinedHistory() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let persistence = HistoryPersistence(storageDirectory: root)
        try Data("not valid json".utf8).write(to: persistence.historyURL)

        let store = makeStore(persistence: persistence)
        store.load()
        #expect(persistence.storageUsage().quarantinedCount == 1)

        #expect(store.clearAllIncludingPinned())
        #expect(persistence.storageUsage().quarantinedCount == 0)
        #expect(!store.isOrphanSweepDisabled)
        #expect(!store.isPersistenceDisabled)
    }

    @Test func searchMatchesAcrossNewlinesAndInvalidatesCache() {
        let store = makeStore()
        let longLead = String(repeating: "x", count: 300)
        capture(store, "\(longLead) hello\nworld")
        store.capture(PasteboardSnapshot(types: ["public.png"], imageData: samplePNG()), changeCount: 99)

        store.searchQuery = "hello world"
        #expect(store.visibleItems.count == 1)

        store.searchQuery = "Copied"
        #expect(store.visibleItems.count == 1)
        #expect(store.visibleItems[0].imageFilename != nil)

        clock.advance(1)
        capture(store, "hello world again")
        store.searchQuery = "hello world"
        #expect(store.visibleItems.count == 2)
    }

    @Test func quarantineProtectionPersistsAcrossRestarts() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let persistence = HistoryPersistence(storageDirectory: root)
        try persistence.prepareDirectories()
        try persistence.writeImage(samplePNG(), filename: "quarantined.png")
        try Data("corrupt".utf8).write(to: root.appendingPathComponent("history.corrupt-123.json"))
        try persistence.save([])

        let restarted = makeStore(persistence: persistence)
        restarted.load()
        #expect(restarted.isOrphanSweepDisabled)
        restarted.capture(PasteboardSnapshot(types: ["public.png"], imageData: samplePNG(width: 5, height: 5)), changeCount: 3)
        let added = try #require(restarted.items.first)
        restarted.delete(id: added.id)
        #expect(FileManager.default.fileExists(atPath: persistence.imageURL(for: "quarantined.png").path))
    }

    @Test func asyncFailedClearSaveDoesNotSweepReferencedImageOnDismissUndo() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let persistence = HistoryPersistence(storageDirectory: root)
        let clock = self.clock
        let store = ClipStore(persistence: persistence, persistSynchronously: false, now: { clock.now })
        store.capture(PasteboardSnapshot(types: ["public.png"], imageData: samplePNG()), changeCount: 1)
        store.flushPersistence()
        let filename = try #require(store.items.first?.imageFilename)

        // Break history.json writes so clearUnpinned()'s save fails.
        try FileManager.default.removeItem(at: persistence.historyURL)
        try FileManager.default.createDirectory(at: persistence.historyURL, withIntermediateDirectories: false)

        #expect(store.clearUnpinned())
        store.dismissUndo()
        store.flushPersistence()
        #expect(FileManager.default.fileExists(atPath: persistence.imageURL(for: filename).path))
    }

    @Test func asyncFailedImageWriteRetainsPendingBytesAndDoesNotCommitBrokenHistory() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let persistence = HistoryPersistence(storageDirectory: root)
        try persistence.prepareDirectories()
        let png = samplePNG(width: 7, height: 5)
        let clip = try #require(ClipClassifier().classify(PasteboardSnapshot(types: ["public.png"], imageData: png)))
        let filename = try #require(ClipItem(kind: clip.kind, contentHash: clip.contentHash, createdAt: clock.now).imageFilename)

        // Block writing that image path by putting a directory there.
        try FileManager.default.createDirectory(at: persistence.imageURL(for: filename), withIntermediateDirectories: false)

        let clock = self.clock
        let store = ClipStore(persistence: persistence, persistSynchronously: false, now: { clock.now })
        store.ingest(clip, sourceBundleID: nil)
        clock.advance(1)
        store.capture(textSnapshot("later text"), changeCount: 2)
        store.flushPersistence()

        // Pending bytes stay retained and history.json was not written with a dangling image reference.
        #expect(store.pendingImageBytes(for: filename) != nil)
        #expect(!FileManager.default.fileExists(atPath: persistence.historyURL.path))

        // Once the path clears, the next save retries the image and commits both cleanly.
        try FileManager.default.removeItem(at: persistence.imageURL(for: filename))
        clock.advance(1)
        store.capture(textSnapshot("retry trigger"), changeCount: 3)
        store.flushPersistence()
        #expect(FileManager.default.fileExists(atPath: persistence.imageURL(for: filename).path))
        #expect(try persistence.load().count == 3)
    }
}
