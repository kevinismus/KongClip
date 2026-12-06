import Foundation
import ImageIO
import Vision

/// On-device Apple Vision OCR for screenshots and copied images.
/// Runs off the main actor in a single bounded serial worker so both background
/// and manual `⌘O` requests are coalesced and never spike RAM or CPU.
@MainActor
final class OCRService {
    private struct Job {
        let itemID: UUID
        let imageData: Data?
        let imageURL: URL?
        var waiters: [CheckedContinuation<String?, Never>]
    }

    private static let maxPendingJobs = 6
    private nonisolated static let maxRecognizedChars = 16_000

    private let onRecognized: (UUID, String) -> Void
    private var queue: [Job] = []
    private var activeJobID: UUID?
    private var activeWaiters: [CheckedContinuation<String?, Never>] = []
    private var workerTask: Task<Void, Never>?

    init(onRecognized: @escaping (UUID, String) -> Void) {
        self.onRecognized = onRecognized
    }

    func enqueue(itemID: UUID, imageData: Data?, imageURL: URL?) {
        guard imageData != nil || imageURL != nil else { return }
        if activeJobID == itemID || queue.contains(where: { $0.itemID == itemID }) { return }
        while queue.count >= Self.maxPendingJobs {
            let dropped = queue.removeFirst()
            for waiter in dropped.waiters { waiter.resume(returning: nil) }
        }
        queue.append(Job(itemID: itemID, imageData: imageData, imageURL: imageURL, waiters: []))
        drainIfNeeded()
    }

    func recognizeNow(itemID: UUID, imageData: Data?, imageURL: URL?) async -> String? {
        guard imageData != nil || imageURL != nil else { return nil }
        return await withCheckedContinuation { continuation in
            if activeJobID == itemID {
                activeWaiters.append(continuation)
                return
            }
            if let index = queue.firstIndex(where: { $0.itemID == itemID }) {
                var job = queue.remove(at: index)
                job.waiters.append(continuation)
                queue.insert(job, at: 0)
                drainIfNeeded()
                return
            }
            while queue.count >= Self.maxPendingJobs {
                let dropped = queue.removeLast()
                for waiter in dropped.waiters { waiter.resume(returning: nil) }
            }
            queue.insert(Job(itemID: itemID, imageData: imageData, imageURL: imageURL, waiters: [continuation]), at: 0)
            drainIfNeeded()
        }
    }

    func stop() {
        workerTask?.cancel()
        workerTask = nil
        activeJobID = nil
        for waiter in activeWaiters { waiter.resume(returning: nil) }
        activeWaiters.removeAll()
        for job in queue {
            for waiter in job.waiters { waiter.resume(returning: nil) }
        }
        queue.removeAll()
    }

    private func drainIfNeeded() {
        guard workerTask == nil, !queue.isEmpty else { return }
        let job = queue.removeFirst()
        activeJobID = job.itemID
        activeWaiters = job.waiters
        workerTask = Task.detached(priority: job.waiters.isEmpty ? .utility : .userInitiated) { [weak self] in
            let recognized = Task.isCancelled ? nil : Self.performOCR(imageData: job.imageData, imageURL: job.imageURL)
            await MainActor.run { [weak self] in
                guard let self else { return }
                let waiters = self.activeWaiters
                self.activeWaiters.removeAll()
                self.activeJobID = nil
                self.workerTask = nil
                if !Task.isCancelled, let recognized, !recognized.isEmpty {
                    self.onRecognized(job.itemID, recognized)
                    for waiter in waiters { waiter.resume(returning: recognized) }
                } else {
                    for waiter in waiters { waiter.resume(returning: nil) }
                }
                self.drainIfNeeded()
            }
        }
    }

    private nonisolated static func performOCR(imageData: Data?, imageURL: URL?) -> String? {
        let handler: VNImageRequestHandler
        if let imageData {
            handler = VNImageRequestHandler(data: imageData, options: [:])
        } else if let imageURL {
            handler = VNImageRequestHandler(url: imageURL, options: [:])
        } else {
            return nil
        }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true

        do {
            try handler.perform([request])
        } catch {
            return nil
        }

        guard let observations = request.results, !observations.isEmpty else { return nil }
        let lines = observations.compactMap { $0.topCandidates(1).first?.string }
        let joined = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !joined.isEmpty else { return nil }
        return joined.count > maxRecognizedChars ? String(joined.prefix(maxRecognizedChars)) : joined
    }
}
