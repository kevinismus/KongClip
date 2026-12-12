import Foundation
import KongClipCore
import Testing

@Suite struct SecretDetectorTests {
    @Test(arguments: [
        "-----BEGIN OPENSSH PRIVATE KEY-----\nabc123\n-----END OPENSSH PRIVATE KEY-----",
        "-----BEGIN RSA PRIVATE KEY-----\nMIIEpAIBAAKCAQEA",
        "AKIAIOSFODNN7EXAMPLE",
        "ghp_1234567890abcdefghijklmnopqrstuvwxyz",
        "github_pat_11AAAAAA0123456789_abcdefghijklmnop",
        "sk-ant-api03-abcdefghijklmnopqrstuvwx123456",
        "sk-proj-abcdefghijklmnopqrstuvwxyz1234567890",
        "sk_live_51N1234567890abcdefghij",
        "xoxb-123456789012-123456789012-abcdefghijklmnop",
        "AIzaSyD-1234567890abcdefghijklmnopqrstuv",
        "npm_1234567890abcdefghijklmnopqrstuvwxyz",
        "hf_abcdefghijklmnopqrstuvwxyz123456",
        "postgres://admin:S3cr3tP4ssw0rd!@db.internal:5432/prod"
    ])
    func detectsRealSecrets(_ secret: String) {
        #expect(SecretDetector.containsSecret(secret))
    }

    @Test(arguments: [
        "Design review notes for Q4 launch",
        "https://github.com/kevinismus/KongClip",
        "func greet(name: String) -> String { return name }",
        "postgres://postgres:password@localhost:5432/dev",
        "sk-short",
        "AKIA1234",
        "#007AFF",
        "const token = process.env.API_TOKEN;"
    ])
    func ignoresOrdinaryTextAndPlaceholders(_ safe: String) {
        #expect(!SecretDetector.containsSecret(safe))
    }

    @Test func privacyFilterRespectsSecretDetectionToggle() {
        let snapshot = PasteboardSnapshot(
            types: ["public.utf8-plain-text"],
            string: "ghp_1234567890abcdefghijklmnopqrstuvwxyz"
        )
        #expect(!PasteboardPrivacyFilter(ignoreDetectedSecrets: true).allows(snapshot))
        #expect(PasteboardPrivacyFilter(ignoreDetectedSecrets: false).allows(snapshot))
    }

    @Test func detectsSecretBeyond64KBAndAfterPlaceholderDBURL() {
        let padded = String(repeating: "a", count: 70_000) + "\nAKIAIOSFODNN7EXAMPLE"
        #expect(SecretDetector.containsSecret(padded))

        let twoURLs = """
        DEV_URL=postgres://postgres:password@localhost:5432/dev
        PROD_URL=postgres://admin:S3cr3tPr0dPass!@prod.db.internal:5432/app
        """
        #expect(SecretDetector.containsSecret(twoURLs))
    }

    @Test @MainActor func screeningRejectsSecretsAndFailuresBeforeWriting() throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let persistence = HistoryPersistence(storageDirectory: directory)
        let store = ClipStore(persistence: persistence, persistSynchronously: false)
        var settings = SettingsSnapshot()
        settings.screenImagesBeforeSaving = true
        store.applySettings(settings)
        store.isQueueCaptureEnabled = true
        let snapshot = PasteboardSnapshot(types: ["public.png"], imageData: samplePNG())
        var clip = try #require(store.classifier.classify(snapshot))
        guard case .image(let filename, _, _, _, _) = clip.kind else {
            Issue.record("Expected an image")
            return
        }
        #expect(!store.capture(snapshot, changeCount: 1))
        let secret = String(repeating: "x", count: 16_001) + " AKIAIOSFODNN7EXAMPLE"
        for result: String? in [secret, nil] {
            clip.screenImage { _ in result }
            store.ingest(clip, sourceBundleID: nil)
            store.flushPersistence()
            #expect(store.items.isEmpty)
            #expect(store.pasteQueue.isEmpty)
            #expect(store.pendingImageBytes(for: filename) == nil)
            #expect(!FileManager.default.fileExists(atPath: persistence.historyURL.path))
            #expect(!FileManager.default.fileExists(atPath: persistence.imageURL(for: filename).path))
        }
    }

    @Test @MainActor func cleanImageReusesScanAndRespectsIndexing() throws {
        for indexing in [true, false] {
            let store = ClipStore(persistence: nil)
            var settings = SettingsSnapshot()
            settings.screenImagesBeforeSaving = true
            settings.ocrImages = indexing
            store.applySettings(settings)
            store.onImageIngested = { _, _ in Issue.record("Unexpected second OCR pass") }
            let snapshot = PasteboardSnapshot(types: ["public.png"], imageData: samplePNG())
            var clip = try #require(store.classifier.classify(snapshot))
            clip.screenImage { _ in "" }
            store.ingest(clip, sourceBundleID: nil)
            #expect(store.items.count == 1)
            #expect(store.items.first?.ocrText == nil)
            clip.screenImage { _ in "Invoice" }
            store.ingest(clip, sourceBundleID: nil)
            #expect(store.items.count == 1)
            #expect(store.items.first?.ocrText == (indexing ? "Invoice" : nil))
        }
    }

    @Test @MainActor func ocrUpdateRefusesSecretTextWhenPolicyEnabled() {
        let store = ClipStore(persistence: nil)
        let img = ClipItem(
            kind: .image(filename: "shot.png", width: 800, height: 600, byteCount: 1000, format: "PNG"),
            contentHash: "i",
            createdAt: Date()
        )
        store.replaceItems([img])
        let stored = store.updateOCRText("Exported key: ghp_1234567890abcdefghijklmnopqrstuvwxyz", for: img.id)
        #expect(!stored)
        #expect(store.items.first?.ocrText == nil)
    }
}
