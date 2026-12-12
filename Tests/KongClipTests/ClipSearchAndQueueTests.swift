import Foundation
import KongClipCore
import Testing

@Suite struct ClipSearchAndQueueTests {
    @Test @MainActor func fuzzyMultiTokenAndOCRSearchRanksBestMatches() {
        let now = Date()
        let store = ClipStore(persistence: nil, now: { now })
        let screenshot = ClipItem(
            kind: .image(filename: "shot.png", width: 1200, height: 800, byteCount: 50_000, format: "PNG"),
            contentHash: "img1",
            createdAt: now.addingTimeInterval(-30),
            ocrText: "Error 504 Gateway Timeout on checkout-api"
        )
        let urlItem = ClipItem(
            kind: .url(urlString: "https://github.com/kevinismus/KongClip/pull/7", title: "KongClip PR 7"),
            contentHash: "url1",
            createdAt: now.addingTimeInterval(-20)
        )
        let exactText = ClipItem(
            kind: .text(plain: "KongClip", rtfData: nil, htmlData: nil),
            contentHash: "txt1",
            createdAt: now.addingTimeInterval(-40)
        )
        let colorItem = ClipItem(
            kind: .text(plain: "#FF6600", rtfData: nil, htmlData: nil),
            contentHash: "col1",
            createdAt: now.addingTimeInterval(-10)
        )
        store.replaceItems([screenshot, urlItem, exactText, colorItem])

        // Search inside screenshot OCR text
        store.searchQuery = "gateway timeout"
        #expect(store.visibleItems.map(\.id) == [screenshot.id])

        // Multi-token across URL
        store.searchQuery = "github pull"
        #expect(store.visibleItems.map(\.id) == [urlItem.id])

        // Fuzzy subsequence ("kclip" matches KongClip, exact ranks above URL)
        store.searchQuery = "kclip"
        #expect(store.visibleItems.first?.id == exactText.id)
        #expect(store.visibleItems.contains { $0.id == urlItem.id })

        // Inline type filters
        store.searchQuery = "type:color"
        #expect(store.visibleItems.map(\.id) == [colorItem.id])

        store.searchQuery = "type:image checkout"
        #expect(store.visibleItems.map(\.id) == [screenshot.id])

        // Active pill filter
        store.searchQuery = ""
        store.activeFilter = .links
        #expect(store.visibleItems.map(\.id) == [urlItem.id])
    }

    @MainActor private func pasteText(_ store: ClipStore) -> String? {
        var text: String?
        store.pasteNext { item in
            text = item.plainText
            return true
        }
        return text
    }

    @Test @MainActor func failedWriteKeepsTheSameFieldForRetry() {
        let store = ClipStore(persistence: nil)
        store.isQueueCaptureEnabled = true
        store.capture(textSnapshot("First"), changeCount: 1)
        store.capture(textSnapshot("Second"), changeCount: 2)
        let before = store.pasteQueue
        let success = store.pasteNext { item in
            #expect(item.plainText == "First")
            return false
        }
        #expect(!success)
        #expect(store.pasteQueue == before)
        #expect(pasteText(store) == "First")
        #expect(pasteText(store) == "Second")
    }

    @Test @MainActor func recordingKeepsRepeatedFieldsInOrder() {
        let store = ClipStore(persistence: nil)
        store.isQueueCaptureEnabled = true
        let fields = ["Singapore", "Kevin", "Singapore"]
        for (index, value) in fields.enumerated() {
            store.capture(textSnapshot(value), changeCount: index + 1)
        }
        #expect(store.items.count == 2)
        #expect(store.pasteQueue.count == 3)
        for field in fields {
            #expect(pasteText(store) == field)
        }
        #expect(store.pasteQueue.isEmpty)
    }

    @Test @MainActor func delayedImageCannotBeOvertakenByText() {
        let store = ClipStore(persistence: nil)
        store.isQueueCaptureEnabled = true
        let order = store.nextQueueOrder()
        store.beginPendingCopy(order: order)
        store.capture(textSnapshot("Second"), changeCount: 2)
        #expect(pasteText(store) == nil)
        #expect(store.pasteQueue.count == 1)
        store.finishPendingCopy(order: order)
        #expect(pasteText(store) == "Second")
    }

    @Test @MainActor func resetRejectsLateQueueWorkWithoutLosingHistory() {
        let store = ClipStore(persistence: nil)
        store.isQueueCaptureEnabled = true
        let order = store.nextQueueOrder()
        store.clearPasteQueue()
        store.isQueueCaptureEnabled = true
        let clip = ClassifiedClip(kind: .code(snippet: "late"), contentHash: "late")
        store.ingest(clip, sourceBundleID: nil, enqueueInPasteQueue: true, queueOrder: order)
        #expect(store.items.count == 1)
        #expect(store.pasteQueue.isEmpty)
    }

    @Test @MainActor func toggleRemovesAllOccurrencesAndExpiryCleansQueue() throws {
        let clock = Clock()
        let store = ClipStore(persistence: nil, retentionDays: 1, now: { clock.now })
        store.isQueueCaptureEnabled = true
        store.capture(textSnapshot("A"), changeCount: 1)
        store.capture(textSnapshot("A"), changeCount: 2)
        let id = try #require(store.items.first?.id)
        #expect(store.pasteQueue.count == 2)
        store.toggleInPasteQueue(id: id)
        #expect(store.pasteQueue.isEmpty)
        store.toggleInPasteQueue(id: id)
        #expect(store.pasteQueuePosition(of: id) == 1)
        clock.advance(86_401)
        store.pruneExpired()
        #expect(store.pasteQueue.isEmpty)
    }

    @Test @MainActor func pasteQueueOperatesInFIFOOrderAndCleansDeletedItems() {
        let store = ClipStore(persistence: nil)
        store.isQueueCaptureEnabled = true

        store.capture(PasteboardSnapshot(types: ["public.utf8-plain-text"], string: "First"), changeCount: 1)
        store.capture(PasteboardSnapshot(types: ["public.utf8-plain-text"], string: "Second"), changeCount: 2)
        store.capture(PasteboardSnapshot(types: ["public.utf8-plain-text"], string: "Third"), changeCount: 3)

        #expect(store.pasteQueue.count == 3)
        let second = store.items.first { $0.plainText == "Second" }!
        #expect(store.pasteQueuePosition(of: second.id) == 2)

        store.delete(id: second.id)
        #expect(store.pasteQueue.count == 2)

        #expect(pasteText(store) == "First")
        #expect(pasteText(store) == "Third")
        #expect(pasteText(store) == nil)
    }

    @Test func classifiesCopiedFilesAndDecodesLegacyClipItemWithoutOCR() throws {
        let classifier = ClipClassifier()
        let snap = PasteboardSnapshot(
            types: ["public.file-url"],
            filePaths: ["/Users/demo/report.pdf", "/Users/demo/budget.xlsx"]
        )
        let clip = classifier.classify(snap)
        #expect(clip != nil)
        if case let .files(paths) = clip?.kind {
            #expect(paths.count == 2)
        } else {
            Issue.record("Expected .files clip kind")
        }

        // Legacy v1 JSON without `ocrText` must decode cleanly.
        let legacyJSON = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "kind": { "text": { "plain": "hello", "rtfData": null, "htmlData": null } },
          "contentHash": "abc",
          "createdAt": 1700000000,
          "lastUsedAt": 1700000000,
          "isPinned": false
        }
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let decoded = try decoder.decode(ClipItem.self, from: Data(legacyJSON.utf8))
        #expect(decoded.plainText == "hello")
        #expect(decoded.ocrText == nil)

        // File paths with trailing spaces must be preserved exactly.
        let spacePathSnap = PasteboardSnapshot(types: ["public.file-url"], filePaths: ["/tmp/notes "])
        if case let .files(paths)? = classifier.classify(spacePathSnap)?.kind {
            #expect(paths == ["/tmp/notes "])
        } else {
            Issue.record("Expected exact path preservation")
        }
    }

    @Test @MainActor func searchMatchesBeyond4096CharsAndQueueRespectsCaptureOrder() {
        let store = ClipStore(persistence: nil)
        let longText = String(repeating: "x", count: 5_000) + " needle_at_tail"
        let longItem = ClipItem(kind: .text(plain: longText, rtfData: nil, htmlData: nil), contentHash: "long1", createdAt: Date())
        store.replaceItems([longItem])
        store.searchQuery = "needle_at_tail"
        #expect(store.visibleItems.map(\.id) == [longItem.id])

        // Out-of-order async ingestion preserves copy-time sequence numbers.
        let queueStore = ClipStore(persistence: nil)
        let firstSeq = queueStore.nextQueueOrder()
        let secondSeq = queueStore.nextQueueOrder()
        let secondClip = ClassifiedClip(kind: .text(plain: "Second", rtfData: nil, htmlData: nil), contentHash: "s2")
        let firstClip = ClassifiedClip(kind: .text(plain: "First", rtfData: nil, htmlData: nil), contentHash: "s1")
        queueStore.ingest(secondClip, sourceBundleID: nil, enqueueInPasteQueue: true, queueOrder: secondSeq)
        queueStore.ingest(firstClip, sourceBundleID: nil, enqueueInPasteQueue: true, queueOrder: firstSeq)
        #expect(pasteText(queueStore) == "First")
        #expect(pasteText(queueStore) == "Second")
    }
}
