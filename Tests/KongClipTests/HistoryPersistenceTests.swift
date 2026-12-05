import Foundation
import Testing
@testable import KongClipCore

struct HistoryPersistenceTests {
    @Test func roundTripsItemsAndImages() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let persistence = HistoryPersistence(storageDirectory: root.appendingPathComponent("KongClip"))
        let png = samplePNG()
        let items = [
            ClipItem(kind: .text(plain: "hi", rtfData: Data([1]), htmlData: Data([2])), contentHash: "a", createdAt: Date(timeIntervalSince1970: 100), isPinned: true, sourceBundleID: "com.apple.Notes"),
            ClipItem(kind: .url(urlString: "https://a.b", title: nil), contentHash: "b", createdAt: Date(timeIntervalSince1970: 200.5)),
            ClipItem(kind: .code(snippet: "let x = 1"), contentHash: "c", createdAt: Date(timeIntervalSince1970: 300)),
            ClipItem(kind: .image(filename: "d.png", width: 4, height: 3, byteCount: png.count, format: "PNG"), contentHash: "d", createdAt: Date(timeIntervalSince1970: 400))
        ]
        try persistence.writeImage(png, filename: "d.png")
        try persistence.save(items)

        #expect(try persistence.load() == items)
        #expect(try Data(contentsOf: persistence.imageURL(for: "d.png")) == png)
    }

    @Test func enforcesPermissionsAcrossRewrites() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let persistence = HistoryPersistence(storageDirectory: root.appendingPathComponent("KongClip"))
        try persistence.save([])
        try persistence.writeImage(samplePNG(), filename: "x.png")
        try persistence.save([])

        #expect(try posixPermissions(persistence.storageDirectory) == 0o700)
        #expect(try posixPermissions(persistence.imagesDirectory) == 0o700)
        #expect(try posixPermissions(persistence.historyURL) == 0o600)
        #expect(try posixPermissions(persistence.imageURL(for: "x.png")) == 0o600)
    }

    @Test func tightensLoosePreexistingDirectory() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let dir = root.appendingPathComponent("KongClip")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
        try HistoryPersistence(storageDirectory: dir).save([])
        #expect(try posixPermissions(dir) == 0o700)
    }

    @Test func removesOrphanImages() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let persistence = HistoryPersistence(storageDirectory: root)
        try persistence.writeImage(samplePNG(), filename: "keep.png")
        try persistence.writeImage(samplePNG(), filename: "orphan.png")

        let removed = try persistence.removeOrphanImages(keeping: ["keep.png"])
        #expect(removed == ["orphan.png"])
        #expect(FileManager.default.fileExists(atPath: persistence.imageURL(for: "keep.png").path))
        #expect(!FileManager.default.fileExists(atPath: persistence.imageURL(for: "orphan.png").path))
    }

    @Test func missingHistoryLoadsEmpty() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(try HistoryPersistence(storageDirectory: root).load().isEmpty)
    }
}
