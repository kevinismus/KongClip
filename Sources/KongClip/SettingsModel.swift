import AppKit
import ApplicationServices
import Combine
import KongClipCore
import ServiceManagement

enum SettingsTab: String, CaseIterable, Identifiable {
    case general, history, privacy, shortcuts

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .history: "History"
        case .privacy: "Privacy"
        case .shortcuts: "Shortcuts"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .history: "clock.arrow.circlepath"
        case .privacy: "hand.raised"
        case .shortcuts: "command"
        }
    }
}

enum LoginItemStatus: Equatable {
    case enabled
    case disabled
    case requiresApproval
}

/// System services the Settings window talks to, injectable so previews never touch the real system.
@MainActor
struct SettingsServices {
    var registerShortcut: (HotKeyShortcut) -> Bool
    var suspendHotKey: () -> Void
    var resumeHotKey: () -> Bool
    var activeShortcut: () -> HotKeyShortcut?
    var isAccessibilityTrusted: () -> Bool
    var loginItemStatus: () -> LoginItemStatus
    var setLaunchAtLogin: (Bool) throws -> Void
    var storageUsage: @Sendable () -> StorageUsage?

    static func live(hotKeyManager: HotKeyManager, persistence: HistoryPersistence?) -> SettingsServices {
        SettingsServices(
            registerShortcut: { hotKeyManager.register(shortcut: $0) },
            suspendHotKey: { hotKeyManager.suspend() },
            resumeHotKey: { hotKeyManager.resume() },
            activeShortcut: { hotKeyManager.activeShortcut },
            isAccessibilityTrusted: { AXIsProcessTrusted() },
            loginItemStatus: {
                switch SMAppService.mainApp.status {
                case .enabled: .enabled
                case .requiresApproval: .requiresApproval
                default: .disabled
                }
            },
            setLaunchAtLogin: { enabled in
                if enabled {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            },
            storageUsage: { persistence?.storageUsage() }
        )
    }
}

struct IgnoredAppInfo: Identifiable {
    var id: String { bundleID }
    let bundleID: String
    let name: String
    let icon: NSImage?
}

@MainActor
final class SettingsModel: ObservableObject {
    let settings: AppSettings
    let store: ClipStore
    private let services: SettingsServices

    @Published var selectedTab: SettingsTab = .general
    @Published private(set) var isAccessibilityTrusted = false
    @Published private(set) var loginStatus: LoginItemStatus = .disabled
    @Published var loginError: String?
    @Published var clearError: String?
    @Published private(set) var storageUsage: StorageUsage?
    @Published var shortcutError: String?
    @Published private(set) var activeShortcut: HotKeyShortcut?
    @Published private(set) var isRecording = false
    @Published private(set) var pendingModifiers: UInt32 = 0
    @Published var bundleIDDraft = ""
    @Published var bundleIDError: String?

    private var isWindowVisible = false
    private var storageRefreshTask: Task<Void, Never>?
    private var keyMonitor: Any?
    private var appInfoCache: [String: IgnoredAppInfo] = [:]
    private var cancellables: Set<AnyCancellable> = []

    init(settings: AppSettings, store: ClipStore, services: SettingsServices) {
        self.settings = settings
        self.store = store
        self.services = services
        self.activeShortcut = services.activeShortcut()
        settings.objectWillChange
            .merge(with: store.objectWillChange)
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        store.$items
            .dropFirst()
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, self.isWindowVisible else { return }
                self.refreshStorage()
            }
            .store(in: &cancellables)
    }

    var hasActiveShortcut: Bool { activeShortcut != nil }

    func setWindowVisible(_ visible: Bool) {
        isWindowVisible = visible
        if visible {
            activeShortcut = services.activeShortcut()
            refreshSystemStatus()
            refreshStorage()
        } else {
            storageRefreshTask?.cancel()
            storageRefreshTask = nil
        }
    }

    var snapshot: SettingsSnapshot {
        get { settings.snapshot }
        set { settings.snapshot = newValue }
    }

    // MARK: System status

    func refreshSystemStatus() {
        let trusted = services.isAccessibilityTrusted()
        if trusted != isAccessibilityTrusted { isAccessibilityTrusted = trusted }
        let status = services.loginItemStatus()
        if status != loginStatus { loginStatus = status }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try services.setLaunchAtLogin(enabled)
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        refreshSystemStatus()
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    func openAccessibilitySettings() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(options),
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Shortcut recording

    var recorderLabel: String {
        guard isRecording else {
            return activeShortcut?.displayString ?? "Unavailable"
        }
        let glyphs = HotKeyShortcut(keyCode: 0, carbonModifiers: pendingModifiers).modifierGlyphs
        return glyphs.isEmpty ? "Type Shortcut" : glyphs
    }

    func startRecording() {
        guard !isRecording else { return }
        shortcutError = nil
        pendingModifiers = 0
        isRecording = true
        services.suspendHotKey()
        activeShortcut = services.activeShortcut()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            guard let self else { return event }
            return self.handleRecording(event)
        }
    }

    func stopRecording(resume: Bool = true) {
        guard isRecording else { return }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        isRecording = false
        pendingModifiers = 0
        if resume {
            let resumed = services.resumeHotKey()
            activeShortcut = services.activeShortcut()
            if !resumed {
                shortcutError = "Couldn't re-register \(snapshot.shortcut.displayString). Choose another shortcut."
            } else if let active = activeShortcut, active != snapshot.shortcut {
                shortcutError = "\(snapshot.shortcut.displayString) is unavailable; using \(active.displayString) for this session."
            } else if activeShortcut == nil {
                shortcutError = "\(snapshot.shortcut.displayString) could not be registered."
            }
        } else {
            activeShortcut = services.activeShortcut()
        }
    }

    private func handleRecording(_ event: NSEvent) -> NSEvent? {
        if event.type == .flagsChanged {
            pendingModifiers = HotKeyShortcut.carbonModifiers(from: event.modifierFlags)
            return nil
        }
        let shortcut = HotKeyShortcut(event: event)
        if Int(event.keyCode) == 53, shortcut.carbonModifiers == 0 {
            stopRecording()
            return nil
        }
        stopRecording(resume: false)
        apply(shortcut)
        return nil
    }

    func resetShortcut() {
        stopRecording(resume: false)
        apply(.defaultShortcut)
    }

    private func apply(_ shortcut: HotKeyShortcut) {
        if let problem = shortcut.validationError {
            let resumed = services.resumeHotKey()
            activeShortcut = services.activeShortcut()
            shortcutError = resumed ? problem : "\(problem) Previous shortcut could not be restored."
            return
        }
        guard services.registerShortcut(shortcut) else {
            let resumed = services.resumeHotKey()
            activeShortcut = services.activeShortcut()
            shortcutError = resumed
                ? "\(shortcut.displayString) is in use by macOS or another app."
                : "\(shortcut.displayString) is in use, and the previous shortcut could not be restored."
            return
        }
        shortcutError = nil
        snapshot.shortcut = shortcut
        activeShortcut = services.activeShortcut()
    }

    // MARK: Storage

    func refreshStorage() {
        storageRefreshTask?.cancel()
        let measure = services.storageUsage
        storageRefreshTask = Task.detached(priority: .utility) { [weak self] in
            let usage = measure()
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self, !Task.isCancelled else { return }
                self.storageUsage = usage
            }
        }
    }

    func revealStorageInFinder() {
        guard let persistence = store.persistence else { return }
        try? persistence.prepareDirectories()
        NSWorkspace.shared.open(persistence.storageDirectory)
    }

    func clearUnpinned() {
        store.clearUnpinned()
        store.dismissUndo()
        refreshStorage()
    }

    func clearEverything() {
        if store.clearAllIncludingPinned() {
            clearError = nil
        } else {
            clearError = store.lastError?.localizedDescription ?? "Couldn't clear all stored history."
        }
        refreshStorage()
    }

    // MARK: Ignored apps

    var ignoredApps: [IgnoredAppInfo] {
        snapshot.ignoredBundleIDs.map(appInfo(for:))
    }

    private func appInfo(for bundleID: String) -> IgnoredAppInfo {
        if let cached = appInfoCache[bundleID] { return cached }
        let info: IgnoredAppInfo
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let name = (FileManager.default.displayName(atPath: url.path) as NSString).deletingPathExtension
            info = IgnoredAppInfo(bundleID: bundleID, name: name, icon: NSWorkspace.shared.icon(forFile: url.path))
        } else {
            info = IgnoredAppInfo(bundleID: bundleID, name: bundleID, icon: nil)
        }
        appInfoCache[bundleID] = info
        return info
    }

    func addIgnoredApp() {
        let panel = NSOpenPanel()
        panel.title = "Choose Apps to Ignore"
        panel.prompt = "Ignore"
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let bundleID = Bundle(url: url)?.bundleIdentifier { addIgnoredBundleID(bundleID) }
        }
    }

    func addDraftBundleID() {
        let candidate = bundleIDDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isPlausibleBundleID(candidate) else {
            bundleIDError = "Enter a bundle ID such as com.example.App."
            return
        }
        addIgnoredBundleID(candidate)
        bundleIDDraft = ""
        bundleIDError = nil
    }

    private func addIgnoredBundleID(_ bundleID: String) {
        guard !snapshot.ignoredBundleIDs.contains(bundleID) else { return }
        snapshot.ignoredBundleIDs.append(bundleID)
    }

    func removeIgnoredApp(_ bundleID: String) {
        snapshot.ignoredBundleIDs.removeAll { $0 == bundleID }
    }

    func resetIgnoredApps() {
        snapshot.ignoredBundleIDs = SettingsSnapshot.defaultIgnoredBundleIDs
    }

    static func isPlausibleBundleID(_ value: String) -> Bool {
        value.range(of: #"^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$"#, options: .regularExpression) != nil
    }

    var appVersion: String {
        guard let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else {
            return "Development Build"
        }
        return "Version \(version)"
    }
}
