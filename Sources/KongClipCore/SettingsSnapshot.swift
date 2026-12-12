import Foundation

public enum PopupPlacement: String, Codable, CaseIterable, Sendable {
    case caretOrCursor
    case mouseCursor
    case screenCenter

    public var title: String {
        switch self {
        case .caretOrCursor: "Near Caret or Cursor"
        case .mouseCursor: "At Mouse Cursor"
        case .screenCenter: "Screen Center"
        }
    }
}

public enum ThemePreference: String, Codable, CaseIterable, Sendable {
    case system
    case light
    case dark

    public var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

public struct SettingsSnapshot: Codable, Equatable, Sendable {
    public static let supportedHistoryLimits = [50, 100, 200, 500]
    /// `0` means unpinned items never expire by age.
    public static let supportedRetentionDays = [1, 7, 30, 0]
    public static let defaultIgnoredBundleIDs = PasteboardPrivacyFilter.defaultBlockedBundleIDs.sorted()

    public var shortcut: HotKeyShortcut = .defaultShortcut
    public var popupPlacement: PopupPlacement = .caretOrCursor
    public var autoPaste = true
    public var defaultPastePlainText = false
    public var showImagePreviewPopover = true
    public var maxUnpinnedItems = 100
    public var retentionDays = 7
    public var captureImages = true
    public var ocrImages = true
    public var screenImagesBeforeSaving = false
    public var ignoreConcealedTypes = true
    public var ignoreDetectedSecrets = true
    public var ignoredBundleIDs: [String] = SettingsSnapshot.defaultIgnoredBundleIDs
    public var themeOverride: ThemePreference = .system

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case shortcut, popupPlacement, autoPaste, defaultPastePlainText, showImagePreviewPopover
        case maxUnpinnedItems, retentionDays, captureImages, ocrImages, screenImagesBeforeSaving, ignoreConcealedTypes, ignoreDetectedSecrets, ignoredBundleIDs, themeOverride
    }

    /// Decodes each field independently so a missing or unreadable field falls back to its default
    /// instead of discarding every other setting.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            ((try? container.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
        }
        let defaults = SettingsSnapshot()
        shortcut = value(.shortcut, defaults.shortcut)
        popupPlacement = value(.popupPlacement, defaults.popupPlacement)
        autoPaste = value(.autoPaste, defaults.autoPaste)
        defaultPastePlainText = value(.defaultPastePlainText, defaults.defaultPastePlainText)
        showImagePreviewPopover = value(.showImagePreviewPopover, defaults.showImagePreviewPopover)
        maxUnpinnedItems = value(.maxUnpinnedItems, defaults.maxUnpinnedItems)
        retentionDays = value(.retentionDays, defaults.retentionDays)
        captureImages = value(.captureImages, defaults.captureImages)
        ocrImages = value(.ocrImages, defaults.ocrImages)
        screenImagesBeforeSaving = value(.screenImagesBeforeSaving, defaults.screenImagesBeforeSaving)
        ignoreConcealedTypes = value(.ignoreConcealedTypes, defaults.ignoreConcealedTypes)
        ignoreDetectedSecrets = value(.ignoreDetectedSecrets, defaults.ignoreDetectedSecrets)
        ignoredBundleIDs = value(.ignoredBundleIDs, defaults.ignoredBundleIDs)
        themeOverride = value(.themeOverride, defaults.themeOverride)
        self = sanitized()
    }

    /// Replaces unsupported values with defaults and normalises the ignored-app list.
    public func sanitized() -> SettingsSnapshot {
        var copy = self
        let defaults = SettingsSnapshot()
        if !shortcut.isValid { copy.shortcut = defaults.shortcut }
        if !Self.supportedHistoryLimits.contains(maxUnpinnedItems) { copy.maxUnpinnedItems = defaults.maxUnpinnedItems }
        if !Self.supportedRetentionDays.contains(retentionDays) { copy.retentionDays = defaults.retentionDays }
        var seen = Set<String>()
        copy.ignoredBundleIDs = ignoredBundleIDs
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
        return copy
    }

    public var privacyFilter: PasteboardPrivacyFilter {
        PasteboardPrivacyFilter(
            ignoreConcealedTypes: ignoreConcealedTypes,
            ignoreDetectedSecrets: ignoreDetectedSecrets,
            blockedBundleIDs: Set(ignoredBundleIDs)
        )
    }
}
