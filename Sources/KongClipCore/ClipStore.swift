import Combine
import Foundation

@MainActor
public final class ClipStore: ObservableObject {
    @Published public private(set) var items: [ClipItem] = []
    @Published public var searchQuery: String = "" {
        didSet { ensureSelectionVisible() }
    }
    @Published public var selectedID: UUID?
    @Published public private(set) var undoSnapshot: [ClipItem]?
    @Published public var isCapturePaused = false
    public private(set) var ignoredChangeCount: Int?
    public private(set) var clearGeneration: Int = 0
    public private(set) var lastError: Error?
    public private(set) var isOrphanSweepDisabled = false
    private var lastPersistSucceeded = true

    public private(set) var maxUnpinnedItems: Int
    /// `0` keeps unpinned items until the history limit removes them.
    public private(set) var retentionDays: Int
    public private(set) var captureImages = true
    public let persistence: HistoryPersistence?
    public var privacyFilter: PasteboardPrivacyFilter
    public let classifier: ClipClassifier
    private let now: () -> Date

    public init(
        persistence: HistoryPersistence?,
        privacyFilter: PasteboardPrivacyFilter = PasteboardPrivacyFilter(),
        classifier: ClipClassifier = ClipClassifier(),
        maxUnpinnedItems: Int = 100,
        retentionDays: Int = 7,
        now: @escaping () -> Date = Date.init
    ) {
        self.persistence = persistence
        self.privacyFilter = privacyFilter
        self.classifier = classifier
        self.maxUnpinnedItems = maxUnpinnedItems
        self.retentionDays = retentionDays
        self.now = now
    }

    public var currentDate: Date { now() }

    public var filteredPinnedItems: [ClipItem] {
        items.filter { $0.isPinned && $0.matches(searchQuery) }
    }

    public var filteredRecentItems: [ClipItem] {
        items.filter { !$0.isPinned && $0.matches(searchQuery) }
    }

    public var visibleItems: [ClipItem] { filteredPinnedItems + filteredRecentItems }

    public var selectedItem: ClipItem? {
        guard let selectedID else { return nil }
        return items.first { $0.id == selectedID }
    }

    public var hasUnpinnedItems: Bool { items.contains { !$0.isPinned } }

    public func load() {
        do {
            items = try persistence?.load() ?? []
        } catch {
            lastError = error
            isOrphanSweepDisabled = true
            _ = try? persistence?.quarantineHistory()
            items = []
            resetSelection()
            return
        }
        sortItems()
        prune()
        persist()
        resetSelection()
    }

    public func replaceItems(_ newItems: [ClipItem]) {
        items = newItems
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
        ingest(clip, sourceBundleID: snapshot.sourceBundleID)
        return true
    }

    public func ingest(_ clip: ClassifiedClip, sourceBundleID: String?, capturedAt: Date? = nil) {
        let timestamp = capturedAt ?? now()
        if let index = items.firstIndex(where: { $0.contentHash == clip.contentHash }) {
            if let data = clip.imageData, case let .image(filename, _, _, _, _) = clip.kind {
                do {
                    try persistence?.writeImage(data, filename: filename)
                } catch {
                    lastError = error
                    return
                }
            }
            items[index].kind = clip.kind
            items[index].lastUsedAt = timestamp
            if let sourceBundleID { items[index].sourceBundleID = sourceBundleID }
            if let title = clip.title { items[index].title = title }
        } else {
            if let data = clip.imageData, case let .image(filename, _, _, _, _) = clip.kind {
                do {
                    try persistence?.writeImage(data, filename: filename)
                } catch {
                    lastError = error
                    return
                }
            }
            items.append(ClipItem(
                kind: clip.kind,
                contentHash: clip.contentHash,
                createdAt: timestamp,
                sourceBundleID: sourceBundleID,
                title: clip.title
            ))
        }
        sortItems()
        prune()
        persist()
        ensureSelectionVisible()
    }

    public func markUsed(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].lastUsedAt = now()
        sortItems()
        persist()
    }

    public func togglePin(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].isPinned.toggle()
        if !items[index].isPinned { items[index].lastUsedAt = now() }
        sortItems()
        prune()
        persist()
    }

    public func delete(id: UUID) {
        let order = visibleItems.map(\.id)
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items.remove(at: index)
        persist()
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
        persist()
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
        prune()
        persist()
        resetSelection()
    }

    public func dismissUndo() {
        guard undoSnapshot != nil else { return }
        undoSnapshot = nil
        guard lastPersistSucceeded else { return }
        removeOrphanImages()
    }

    public func applySettings(_ snapshot: SettingsSnapshot) {
        privacyFilter = snapshot.privacyFilter
        captureImages = snapshot.captureImages
        maxUnpinnedItems = snapshot.maxUnpinnedItems
        retentionDays = snapshot.retentionDays
        pruneExpired()
    }

    /// Removes every item, pinned ones included, and deletes all stored images.
    @discardableResult
    public func clearAllIncludingPinned() -> Bool {
        if let persistence {
            do {
                try persistence.save([])
                lastPersistSucceeded = true
            } catch {
                lastError = error
                lastPersistSucceeded = false
                return false
            }
        }
        clearGeneration &+= 1
        undoSnapshot = nil
        items = []
        resetSelection()
        if let persistence {
            do {
                try persistence.removeOrphanImages(keeping: [])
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
        prune()
        guard items.map(\.id) != before else { return }
        persist()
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

    private func ensureSelectionVisible() {
        let visible = visibleItems
        if !visible.contains(where: { $0.id == selectedID }) {
            selectedID = visible.first?.id
        }
    }

    private func sortItems() {
        items.sort { $0.lastUsedAt > $1.lastUsedAt }
    }

    private func prune() {
        let cutoff = retentionDays > 0 ? now().addingTimeInterval(-Double(retentionDays) * 86_400) : nil
        var keptUnpinned = 0
        items = items.filter { item in
            if item.isPinned { return true }
            if let cutoff, item.lastUsedAt < cutoff { return false }
            guard keptUnpinned < maxUnpinnedItems else { return false }
            keptUnpinned += 1
            return true
        }
    }

    private func persist() {
        guard let persistence else { return }
        do {
            try persistence.save(items)
            lastPersistSucceeded = true
        } catch {
            lastError = error
            lastPersistSucceeded = false
            return
        }
        removeOrphanImages()
    }

    private func removeOrphanImages() {
        guard let persistence, !isOrphanSweepDisabled else { return }
        let referenced = Set((items + (undoSnapshot ?? [])).compactMap(\.imageFilename))
        do {
            try persistence.removeOrphanImages(keeping: referenced)
        } catch {
            lastError = error
        }
    }
}
