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
