import Combine
import Foundation

@MainActor
public final class ClipStore: ObservableObject {
    @Published public private(set) var items: [ClipItem] = [] {
        didSet { invalidateFilterCache() }
    }
    public var sourceAppName: (String) -> String? = { _ in nil } {
        didSet { invalidateFilterCache() }
    }
    public var effectiveFilter: ClipFilter {
        ClipSearchEngine.parseQuery(searchQuery).filterOverride ?? activeFilter
    }

    public func selectFilter(_ filter: ClipFilter) {
        if ClipSearchEngine.parseQuery(searchQuery).filterOverride != nil {
            searchQuery = ClipSearchEngine.queryTokens(searchQuery)
                .filter { ClipSearchEngine.parseQuery($0).filterOverride == nil }
                .joined(separator: " ")
        }
        activeFilter = filter
    }

    @Published public var searchQuery: String = "" {
        didSet {
            if searchQuery != oldValue {
                invalidateFilterCache()
                ensureSelectionVisible()
            }
        }
    }
    @Published public var activeFilter: ClipFilter = .all {
        didSet {
            if activeFilter != oldValue {
                invalidateFilterCache()
                ensureSelectionVisible()
            }
        }
    }
    @Published public var selectedID: UUID?
    @Published public private(set) var undoSnapshot: [ClipItem]?
    @Published public var isCapturePaused = false
    public struct QueueEntry: Equatable {
        public let clipID: UUID
        let order: UInt64
    }

    @Published public private(set) var pasteQueue: [QueueEntry] = []
    @Published public var isQueueCaptureEnabled = false
    public var onImageIngested: ((ClipItem, Data?) -> Void)?
    private var clearedThroughOrder: UInt64 = 0
    private var pendingQueueOrders: Set<UInt64> = []
    private var nextQueueSequence: UInt64 = 0
    public private(set) var ignoredChangeCount: Int?
    public private(set) var clearGeneration: Int = 0
    public private(set) var lastError: Error?
    public private(set) var isOrphanSweepDisabled = false
    public private(set) var isPersistenceDisabled = false
    private var lastPersistSucceeded = true

    public private(set) var maxUnpinnedItems: Int
    /// `0` keeps unpinned items until the history limit removes them.
    public private(set) var retentionDays: Int
    public private(set) var captureImages = true
    public private(set) var ocrImages = true
    public private(set) var screenImagesBeforeSaving = false
    public let persistence: HistoryPersistence?
    public var privacyFilter: PasteboardPrivacyFilter
    public let classifier: ClipClassifier
    /// Mutable state owned exclusively by `persistenceQueue` to serialize durability checks.
    private final class QueueState: @unchecked Sendable {
        var lastSaveSucceeded = true
        var lastSavedFilenames: Set<String> = []
    }

    private let now: () -> Date
    private let persistSynchronously: Bool
    private let persistenceQueue = DispatchQueue(label: "com.kongclip.persistence", qos: .utility)
    private let queueState = QueueState()
    private var pendingImageData: [String: Data] = [:]
    private var persistRevision: UInt64 = 0

    private var cachedFilteredPinned: [ClipItem]?
    private var cachedFilteredRecent: [ClipItem]?

    public init(
        persistence: HistoryPersistence?,
        privacyFilter: PasteboardPrivacyFilter = PasteboardPrivacyFilter(),
        classifier: ClipClassifier = ClipClassifier(),
        maxUnpinnedItems: Int = 100,
        retentionDays: Int = 7,
        persistSynchronously: Bool = true,
        now: @escaping () -> Date = Date.init
    ) {
        self.persistence = persistence
        self.privacyFilter = privacyFilter
        self.classifier = classifier
        self.maxUnpinnedItems = maxUnpinnedItems
        self.retentionDays = retentionDays
        self.persistSynchronously = persistSynchronously
        self.now = now
    }

    public var currentDate: Date { now() }

    public var filteredPinnedItems: [ClipItem] {
        ensureFilterCache()
        return cachedFilteredPinned ?? []
    }

    public var filteredRecentItems: [ClipItem] {
        ensureFilterCache()
        return cachedFilteredRecent ?? []
    }

    public var visibleItems: [ClipItem] {
        ensureFilterCache()
        return (cachedFilteredPinned ?? []) + (cachedFilteredRecent ?? [])
    }

    public var selectedItem: ClipItem? {
        guard let selectedID else { return nil }
        return items.first { $0.id == selectedID }
    }

    public var hasUnpinnedItems: Bool { items.contains { !$0.isPinned } }

    public func pendingImageBytes(for filename: String) -> Data? {
        pendingImageData[filename]
    }

    public func load() {
        if let persistence, !persistence.quarantinedHistoryURLs().isEmpty {
            isOrphanSweepDisabled = true
        }
        do {
            items = try persistence?.load() ?? []
            lastError = nil
        } catch is DecodingError {
            lastError = NSError(domain: "KongClip", code: 1, userInfo: [NSLocalizedDescriptionKey: "Corrupt clipboard history was quarantined."])
            isOrphanSweepDisabled = true
            do {
                _ = try persistence?.quarantineHistory()
            } catch {
                lastError = error
                isPersistenceDisabled = true
            }
            items = []
            resetSelection()
            return
        } catch {
            // Preserve unreadable files rather than overwriting them with an empty snapshot.
            lastError = error
            isOrphanSweepDisabled = true
            isPersistenceDisabled = true
            items = []
            resetSelection()
            return
        }
        let initialFilenames = Set(items.compactMap(\.imageFilename))
        if !persistSynchronously {
            let state = queueState
            persistenceQueue.async {
                state.lastSavedFilenames = initialFilenames
                state.lastSaveSucceeded = true
            }
        }
        let before = items
        sortItems()
        let removedImages = prune()
        if items != before {
            persist(sweepOrphans: removedImages)
        }
        resetSelection()
    }

    public func replaceItems(_ newItems: [ClipItem]) {
        items = newItems
        cleanPasteQueue()
        sortItems()
        resetSelection()
    }

    public func markSelfWrite(changeCount: Int) {
        ignoredChangeCount = changeCount
    }

    public func shouldCapture(changeCount: Int) -> Bool {
        !isCapturePaused && changeCount != ignoredChangeCount
    }

    @discardableResult
    public func capture(_ snapshot: PasteboardSnapshot, changeCount: Int) -> Bool {
        guard shouldCapture(changeCount: changeCount),
              privacyFilter.allows(snapshot),
              let clip = classifier.classify(snapshot) else { return false }
        if case .image = clip.kind, screenImagesBeforeSaving { return false }
        ingest(clip, sourceBundleID: snapshot.sourceBundleID)
        return true
    }

    public func beginPendingCopy(order: UInt64) {
        pendingQueueOrders.insert(order)
    }

    public func finishPendingCopy(order: UInt64) {
        pendingQueueOrders.remove(order)
    }

    public var isWaitingForEarlierCopy: Bool {
        guard let first = pendingQueueOrders.min() else { return false }
        return first < (pasteQueue.first?.order ?? .max)
    }

    public func nextQueueOrder() -> UInt64 {
        nextQueueSequence &+= 1
        return nextQueueSequence
    }

    public func ingest(
        _ clip: ClassifiedClip,
        sourceBundleID: String?,
        capturedAt: Date? = nil,
        enqueueInPasteQueue: Bool? = nil,
        queueOrder: UInt64? = nil
    ) {
        if case .image = clip.kind, screenImagesBeforeSaving, clip.screenedText == nil { return }
        let timestamp = capturedAt ?? now()
        if let data = clip.imageData, case let .image(filename, _, _, _, _) = clip.kind {
            if persistSynchronously {
                do {
                    try persistence?.writeImage(data, filename: filename)
                } catch {
                    lastError = error
                    return
                }
            } else {
                pendingImageData[filename] = data
            }
        }

        let ingestedID: UUID
        if let index = items.firstIndex(where: { $0.contentHash == clip.contentHash }) {
            let existingTimestamp = items[index].lastUsedAt
            let isAtLeastAsNew = timestamp >= existingTimestamp
            items[index].lastUsedAt = max(existingTimestamp, timestamp)
            if isAtLeastAsNew {
                items[index].kind = clip.kind
                if let sourceBundleID { items[index].sourceBundleID = sourceBundleID }
                if let title = clip.title { items[index].title = title }
            } else if items[index].title == nil, let title = clip.title {
                items[index].title = title
            }
            ingestedID = items[index].id
        } else {
            let newItem = ClipItem(
                kind: clip.kind,
                contentHash: clip.contentHash,
                createdAt: timestamp,
                sourceBundleID: sourceBundleID,
                title: clip.title
            )
            items.append(newItem)
            ingestedID = newItem.id
        }
        if ocrImages, let text = clip.screenedText, !text.isEmpty,
           let index = items.firstIndex(where: { $0.id == ingestedID }) {
            items[index].ocrText = text
        }
        if enqueueInPasteQueue ?? isQueueCaptureEnabled {
            enqueueForPaste(id: ingestedID, order: queueOrder)
        }
        sortItems()
        let removedImages = prune()
        persist(sweepOrphans: removedImages)
        ensureSelectionVisible()
        if ocrImages, clip.screenedText == nil,
           let ingestedItem = items.first(where: { $0.id == ingestedID }),
           case .image = ingestedItem.kind,
           !ingestedItem.hasOCRText {
            onImageIngested?(ingestedItem, clip.imageData)
        }
    }

    @discardableResult
    public func updateOCRText(_ rawText: String, for id: UUID) -> Bool {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if privacyFilter.ignoreDetectedSecrets, SecretDetector.containsSecret(trimmed) {
            return false
        }
        guard let index = items.firstIndex(where: { $0.id == id }) else { return false }
        if items[index].ocrText != trimmed {
            items[index].ocrText = trimmed
            persist(sweepOrphans: false)
        }
        return true
    }

    private func enqueueForPaste(id: UUID, order: UInt64? = nil) {
        let order = order ?? nextQueueOrder()
        // Classification can finish after a reset, even during a new recording.
        guard order > clearedThroughOrder else { return }
        let entry = QueueEntry(clipID: id, order: order)
        let index = pasteQueue.lastIndex { $0.order < order }.map { $0 + 1 } ?? 0
        pasteQueue.insert(entry, at: index)
    }

    private func removeFromPasteQueue(id: UUID) {
        pasteQueue.removeAll { $0.clipID == id }
    }

    public func toggleInPasteQueue(id: UUID) {
        guard items.contains(where: { $0.id == id }) else { return }
        if pasteQueuePosition(of: id) != nil {
            removeFromPasteQueue(id: id)
        } else {
            enqueueForPaste(id: id)
        }
    }

    public func pasteQueuePosition(of id: UUID) -> Int? {
        pasteQueue.firstIndex { $0.clipID == id }.map { $0 + 1 }
    }

    @discardableResult
    public func pasteNext(using write: (ClipItem) -> Bool) -> Bool {
        guard !isWaitingForEarlierCopy, let entry = pasteQueue.first,
              let item = items.first(where: { $0.id == entry.clipID }),
              write(item) else { return false }
        if pasteQueue.first == entry { pasteQueue.removeFirst() }
        return true
    }

    public func clearPasteQueue() {
        clearedThroughOrder = nextQueueSequence
        pendingQueueOrders.removeAll()
        pasteQueue.removeAll()
        isQueueCaptureEnabled = false
    }

    private func cleanPasteQueue() {
        guard !pasteQueue.isEmpty else { return }
        let liveIDs = Set(items.map(\.id))
        pasteQueue.removeAll { !liveIDs.contains($0.clipID) }
    }

    public func markUsed(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].lastUsedAt = now()
        sortItems()
        persist(sweepOrphans: false)
    }

    public func togglePin(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].isPinned.toggle()
        if !items[index].isPinned { items[index].lastUsedAt = now() }
        sortItems()
        let removedImages = prune()
        persist(sweepOrphans: removedImages)
    }

    public func delete(id: UUID) {
        let order = visibleItems.map(\.id)
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let removed = items.remove(at: index)
        removeFromPasteQueue(id: id)
        if let filename = removed.imageFilename {
            pendingImageData.removeValue(forKey: filename)
        }
        persist(sweepOrphans: removed.imageFilename != nil)
        if selectedID == id {
            let position = order.firstIndex(of: id) ?? 0
            let remaining = visibleItems
            selectedID = remaining.isEmpty ? nil : remaining[min(position, remaining.count - 1)].id
        }
    }

    @discardableResult
    public func clearUnpinned() -> Bool {
        clearGeneration &+= 1
        let unpinned = items.filter { !$0.isPinned }
        guard !unpinned.isEmpty else { return false }
        undoSnapshot = (undoSnapshot ?? []) + unpinned
        items.removeAll { !$0.isPinned }
        cleanPasteQueue()
        persist(sweepOrphans: false)
        resetSelection()
        return true
    }

    public func undoClear() {
        guard let snapshot = undoSnapshot else { return }
        undoSnapshot = nil
        var seen = Set(items.map(\.contentHash))
        let ordered = snapshot.sorted { $0.lastUsedAt > $1.lastUsedAt }
        for item in ordered where seen.insert(item.contentHash).inserted {
            items.append(item)
        }
        sortItems()
        let removedImages = prune()
        persist(sweepOrphans: removedImages)
        resetSelection()
    }

    public func dismissUndo() {
        guard let snapshot = undoSnapshot else { return }
        let hadImages = snapshot.contains { $0.imageFilename != nil }
        undoSnapshot = nil
        guard hadImages else { return }
        if persistSynchronously {
            guard lastPersistSucceeded else { return }
        }
        removeOrphanImages()
    }

    public func applySettings(_ snapshot: SettingsSnapshot) {
        privacyFilter = snapshot.privacyFilter
        captureImages = snapshot.captureImages
        ocrImages = snapshot.ocrImages
        screenImagesBeforeSaving = snapshot.screenImagesBeforeSaving
        maxUnpinnedItems = snapshot.maxUnpinnedItems
        retentionDays = snapshot.retentionDays
        pruneExpired()
    }

    /// Removes every item, pinned ones included, and deletes all stored images and quarantined backups.
    @discardableResult
    public func clearAllIncludingPinned() -> Bool {
        flushPersistence()
        if let persistence {
            do {
                try persistence.save([])
                lastPersistSucceeded = true
                if !persistSynchronously {
                    queueState.lastSaveSucceeded = true
                    queueState.lastSavedFilenames = []
                }
            } catch {
                lastError = error
                lastPersistSucceeded = false
                return false
            }
        }
        clearGeneration &+= 1
        undoSnapshot = nil
        clearPasteQueue()
        pendingImageData.removeAll()
        items = []
        resetSelection()
        if let persistence {
            do {
                try persistence.removeOrphanImages(keeping: [])
                try persistence.removeQuarantinedHistories()
                isOrphanSweepDisabled = false
                isPersistenceDisabled = false
                lastError = nil
            } catch {
                lastError = error
                return false
            }
        }
        return true
    }

    public func pruneExpired() {
        let before = items.map(\.id)
        let removedImages = prune()
        guard items.map(\.id) != before else { return }
        persist(sweepOrphans: removedImages)
        ensureSelectionVisible()
    }

    public func moveSelection(delta: Int) {
        let visible = visibleItems
        guard !visible.isEmpty else {
            selectedID = nil
            return
        }
        guard let current = visible.firstIndex(where: { $0.id == selectedID }) else {
            selectedID = visible[delta >= 0 ? 0 : visible.count - 1].id
            return
        }
        let count = visible.count
        selectedID = visible[((current + delta) % count + count) % count].id
    }

    public func resetSelection() {
        selectedID = visibleItems.first?.id
    }

    public func imageURL(for item: ClipItem) -> URL? {
        guard let filename = item.imageFilename else { return nil }
        return persistence?.imageURL(for: filename)
    }

    /// Blocks until all queued background writes finish. Call on app termination.
    public func flushPersistence() {
        guard !persistSynchronously else { return }
        persistenceQueue.sync {}
    }

    private func invalidateFilterCache() {
        cachedFilteredPinned = nil
        cachedFilteredRecent = nil
    }

    private func ensureFilterCache() {
        guard cachedFilteredPinned == nil || cachedFilteredRecent == nil else { return }
        let ranked = ClipSearchEngine.filterAndRank(
            items: items,
            query: searchQuery,
            activeFilter: activeFilter,
            appName: sourceAppName
        )
        cachedFilteredPinned = ranked.pinned
        cachedFilteredRecent = ranked.recent
    }

    private func ensureSelectionVisible() {
        let visible = visibleItems
        if !visible.contains(where: { $0.id == selectedID }) {
            selectedID = visible.first?.id
        }
    }

    private func sortItems() {
        items.sort { $0.lastUsedAt > $1.lastUsedAt }
    }

    @discardableResult
    private func prune() -> Bool {
        let cutoff = retentionDays > 0 ? now().addingTimeInterval(-Double(retentionDays) * 86_400) : nil
        var keptUnpinned = 0
        var removedImages = false
        items = items.filter { item in
            if item.isPinned { return true }
            if let cutoff, item.lastUsedAt < cutoff {
                if let filename = item.imageFilename {
                    removedImages = true
                    pendingImageData.removeValue(forKey: filename)
                }
                return false
            }
            guard keptUnpinned < maxUnpinnedItems else {
                if let filename = item.imageFilename {
                    removedImages = true
                    pendingImageData.removeValue(forKey: filename)
                }
                return false
            }
            keptUnpinned += 1
            return true
        }
        cleanPasteQueue()
        return removedImages
    }

    private func persist(sweepOrphans: Bool) {
        guard let persistence, !isPersistenceDisabled else { return }
        if persistSynchronously {
            do {
                try persistence.save(items)
                lastPersistSucceeded = true
            } catch {
                lastError = error
                lastPersistSucceeded = false
                return
            }
            if sweepOrphans {
                removeOrphanImages()
            }
            return
        }

        persistRevision &+= 1
        let revision = persistRevision
        let snapshotItems = items
        let snapshotFilenames = Set(snapshotItems.compactMap(\.imageFilename))
        // Retry any pending image bytes referenced by this snapshot before saving history.json.
        let requiredPending: [(filename: String, data: Data)] = snapshotFilenames.compactMap { name in
            pendingImageData[name].map { (name, $0) }
        }
        let shouldSweep = sweepOrphans && !isOrphanSweepDisabled
        let referenced: Set<String> = shouldSweep
            ? Set((snapshotItems + (undoSnapshot ?? [])).compactMap(\.imageFilename))
            : []
        let state = queueState

        persistenceQueue.async { [weak self] in
            var writeError: Error?
            var writtenImages: [String] = []
            for image in requiredPending {
                do {
                    try persistence.writeImage(image.data, filename: image.filename)
                    writtenImages.append(image.filename)
                } catch {
                    writeError = error
                    break
                }
            }

            var saved = false
            if writeError == nil {
                do {
                    try persistence.save(snapshotItems)
                    saved = true
                    state.lastSaveSucceeded = true
                    state.lastSavedFilenames = snapshotFilenames
                } catch {
                    writeError = error
                    state.lastSaveSucceeded = false
                }
            } else {
                state.lastSaveSucceeded = false
            }

            if saved, shouldSweep {
                let keep = referenced.union(state.lastSavedFilenames)
                do {
                    try persistence.removeOrphanImages(keeping: keep)
                } catch {
                    writeError = error
                }
            }

            let durableImages = writtenImages
            Task { @MainActor [weak self] in
                guard let self else { return }
                // Only drop cached pending bytes after the image is durable on disk.
                for name in durableImages {
                    self.pendingImageData.removeValue(forKey: name)
                }
                guard revision == self.persistRevision else { return }
                self.lastPersistSucceeded = saved
                if let writeError { self.lastError = writeError }
            }
        }
    }

    private func removeOrphanImages() {
        guard let persistence, !isOrphanSweepDisabled else { return }
        let referenced = Set((items + (undoSnapshot ?? [])).compactMap(\.imageFilename))
        if persistSynchronously {
            do {
                try persistence.removeOrphanImages(keeping: referenced)
            } catch {
                lastError = error
            }
            return
        }
        let state = queueState
        persistenceQueue.async { [weak self] in
            guard state.lastSaveSucceeded else { return }
            let keep = referenced.union(state.lastSavedFilenames)
            do {
                try persistence.removeOrphanImages(keeping: keep)
            } catch {
                Task { @MainActor [weak self] in self?.lastError = error }
            }
        }
    }
}
