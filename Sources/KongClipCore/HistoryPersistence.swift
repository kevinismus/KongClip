import Darwin
import Foundation

public struct StorageUsage: Equatable, Sendable {
    public var totalBytes: Int64
    public var imageCount: Int
    public var quarantinedCount: Int
    public var directoryURL: URL

    public init(totalBytes: Int64, imageCount: Int, quarantinedCount: Int = 0, directoryURL: URL) {
        self.totalBytes = totalBytes
        self.imageCount = imageCount
        self.quarantinedCount = quarantinedCount
        self.directoryURL = directoryURL
    }
}

public struct HistoryPersistence: Sendable {
    public static let directoryPermissions: Int = 0o700
    public static let filePermissions: Int = 0o600

    public let storageDirectory: URL

    public static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("KongClip", isDirectory: true)
    }

    public init(storageDirectory: URL = HistoryPersistence.defaultDirectory) {
        self.storageDirectory = storageDirectory
    }

    public var imagesDirectory: URL { storageDirectory.appendingPathComponent("images", isDirectory: true) }
    public var historyURL: URL { storageDirectory.appendingPathComponent("history.json") }

    public func imageURL(for filename: String) -> URL {
        imagesDirectory.appendingPathComponent((filename as NSString).lastPathComponent)
    }

    public func prepareDirectories() throws {
        for directory in [storageDirectory, imagesDirectory] {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: Self.directoryPermissions]
            )
            try FileManager.default.setAttributes([.posixPermissions: Self.directoryPermissions], ofItemAtPath: directory.path)
        }
    }

    public func load() throws -> [ClipItem] {
        guard FileManager.default.fileExists(atPath: historyURL.path) else { return [] }
        let data = try Data(contentsOf: historyURL)
        return try Self.decoder.decode([ClipItem].self, from: data)
    }

    public func save(_ items: [ClipItem]) throws {
        try prepareDirectories()
        try writeProtected(try Self.encoder.encode(items), to: historyURL)
    }

    @discardableResult
    public func quarantineHistory() throws -> URL? {
        guard FileManager.default.fileExists(atPath: historyURL.path) else { return nil }
        let stamp = Int(Date().timeIntervalSince1970)
        var destination = storageDirectory.appendingPathComponent("history.corrupt-\(stamp).json")
        if FileManager.default.fileExists(atPath: destination.path) {
            destination = storageDirectory.appendingPathComponent("history.corrupt-\(stamp)-\(UUID().uuidString.prefix(8)).json")
        }
        try FileManager.default.moveItem(at: historyURL, to: destination)
        return destination
    }

    public func quarantinedHistoryURLs() -> [URL] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: storageDirectory.path) else { return [] }
        return names
            .filter { $0.hasPrefix("history.corrupt-") && $0.hasSuffix(".json") }
            .map { storageDirectory.appendingPathComponent($0) }
    }

    public func removeQuarantinedHistories() throws {
        for url in quarantinedHistoryURLs() {
            try FileManager.default.removeItem(at: url)
        }
    }

    public func writeImage(_ data: Data, filename: String) throws {
        try prepareDirectories()
        try writeProtected(data, to: imageURL(for: filename))
    }

    public func removeImage(filename: String) throws {
        let url = imageURL(for: filename)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    @discardableResult
    public func removeOrphanImages(keeping referenced: Set<String>) throws -> [String] {
        guard FileManager.default.fileExists(atPath: imagesDirectory.path) else { return [] }
        let names = try FileManager.default.contentsOfDirectory(atPath: imagesDirectory.path)
        let orphans = names.filter { !referenced.contains($0) }
        for name in orphans {
            try FileManager.default.removeItem(at: imagesDirectory.appendingPathComponent(name))
        }
        return orphans
    }

    public func storageUsage() -> StorageUsage {
        let fileManager = FileManager.default
        var totalBytes: Int64 = 0
        let keys: [URLResourceKey] = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        if let enumerator = fileManager.enumerator(at: storageDirectory, includingPropertiesForKeys: keys) {
            for case let url as URL in enumerator {
                guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
                totalBytes += Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
            }
        }
        let imageNames = (try? fileManager.contentsOfDirectory(atPath: imagesDirectory.path)) ?? []
        let imageCount = imageNames.filter { !$0.hasPrefix(".") }.count
        let quarantinedCount = quarantinedHistoryURLs().count
        return StorageUsage(
            totalBytes: totalBytes,
            imageCount: imageCount,
            quarantinedCount: quarantinedCount,
            directoryURL: storageDirectory
        )
    }

    private func writeProtected(_ data: Data, to url: URL) throws {
        let directory = url.deletingLastPathComponent()
        let tempURL = directory.appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString).tmp")
        let fd = Darwin.open(tempURL.path, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW, mode_t(Self.filePermissions))
        guard fd >= 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        var writeFailed = false
        var isClosed = false
        defer {
            if !isClosed {
                _ = Darwin.close(fd)
            }
            if writeFailed {
                _ = Darwin.unlink(tempURL.path)
            }
        }
        do {
            try data.withUnsafeBytes { rawBuffer in
                guard let base = rawBuffer.baseAddress else { return }
                var remaining = rawBuffer.count
                var offset = 0
                while remaining > 0 {
                    let written = Darwin.write(fd, base.advanced(by: offset), remaining)
                    if written < 0 {
                        if errno == EINTR { continue }
                        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
                    }
                    offset += written
                    remaining -= written
                }
            }
            if Darwin.fchmod(fd, mode_t(Self.filePermissions)) != 0 {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            }
            isClosed = true
            if Darwin.close(fd) != 0 {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            }
            if Darwin.rename(tempURL.path, url.path) != 0 {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            }
        } catch {
            writeFailed = true
            throw error
        }
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }
}
