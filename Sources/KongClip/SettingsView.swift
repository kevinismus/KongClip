import KongClipCore
import SwiftUI

enum SettingsMetrics {
    static let width: CGFloat = 500
    static let height: CGFloat = 660
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(spacing: 0) {
            SettingsTabBar(selection: $model.selectedTab)
            Rectangle().fill(Palette.hairline).frame(height: 1)
            Group {
                switch model.selectedTab {
                case .general: GeneralSettingsPane(model: model)
                case .history: HistorySettingsPane(model: model)
                case .privacy: PrivacySettingsPane(model: model)
                case .shortcuts: ShortcutsSettingsPane(model: model)
                }
            }
            .formStyle(.grouped)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: SettingsMetrics.width, height: SettingsMetrics.height)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

/// Preference-style tab strip: icon over label, selection shown with a neutral fill and accent icon.
struct SettingsTabBar: View {
    @Binding var selection: SettingsTab

    var body: some View {
        HStack(spacing: 2) {
            ForEach(SettingsTab.allCases) { tab in
                let isSelected = tab == selection
                Button {
                    selection = tab
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 17, weight: .regular))
                            .frame(height: 20)
                            .foregroundStyle(isSelected ? Color.accentColor : Palette.inkSecondary)
                        Text(tab.title)
                            .font(.system(size: 11, weight: isSelected ? .medium : .regular))
                            .foregroundStyle(isSelected ? Palette.ink : Palette.inkSecondary)
                    }
                    .frame(width: 76, height: 46)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isSelected ? Palette.tabSelectedFill : .clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - General

struct GeneralSettingsPane: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    HotKeyRecorderView(model: model)
                } label: {
                    Text("Global Shortcut")
                    Text("Opens clipboard history from any app.")
                }
                Picker("Popup Placement", selection: $model.snapshot.popupPlacement) {
                    ForEach(PopupPlacement.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }

            Section("Pasting") {
                Toggle(isOn: $model.snapshot.autoPaste) {
                    Text("Auto-paste on Enter")
                    Text("Off: Enter copies the item and you paste it yourself.")
                }
                Toggle(isOn: $model.snapshot.defaultPastePlainText) {
                    Text("Paste plain text by default")
                    Text("Shift-Enter then pastes with original formatting.")
                }
                Toggle("Show side preview for screenshots", isOn: $model.snapshot.showImagePreviewPopover)
            }

            Section("Appearance") {
                Picker("Theme", selection: $model.snapshot.themeOverride) {
                    ForEach(ThemePreference.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            Section("System") {
                Toggle(isOn: Binding(
                    get: { model.loginStatus != .disabled },
                    set: { model.setLaunchAtLogin($0) }
                )) {
                    Text("Launch at Login")
                    if model.loginStatus == .requiresApproval {
                        Text("Waiting for approval in System Settings.")
                    } else if let error = model.loginError {
                        Text(error)
                    }
                }
                if model.loginStatus == .requiresApproval {
                    LabeledContent("Login Items") {
                        Button("Open Settings", action: model.openLoginItemsSettings)
                    }
                }
                LabeledContent {
                    HStack(spacing: 8) {
                        StatusBadge(
                            isOn: model.isAccessibilityTrusted,
                            onText: "Granted",
                            offText: "Not Granted"
                        )
                        if !model.isAccessibilityTrusted {
                            Button("Open Settings", action: model.openAccessibilitySettings)
                        }
                    }
                } label: {
                    Text("Accessibility")
                    Text("Needed to paste into other apps automatically.")
                }
            }
        }
    }
}

struct StatusBadge: View {
    let isOn: Bool
    let onText: String
    let offText: String

    var body: some View {
        Label(isOn ? onText : offText, systemImage: isOn ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
            .labelStyle(.titleAndIcon)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(isOn ? Color(nsColor: .systemGreen) : Color(nsColor: .systemOrange))
    }
}

// MARK: - History

struct HistorySettingsPane: View {
    @ObservedObject var model: SettingsModel
    @State private var confirmClearAll = false

    var body: some View {
        Form {
            Section {
                Picker("History Limit", selection: $model.snapshot.maxUnpinnedItems) {
                    ForEach(SettingsSnapshot.supportedHistoryLimits, id: \.self) { Text("\($0) items").tag($0) }
                }
                Picker("Auto-Expire", selection: $model.snapshot.retentionDays) {
                    ForEach(SettingsSnapshot.supportedRetentionDays, id: \.self) { Text(Self.retentionTitle($0)).tag($0) }
                }
                Toggle("Save screenshots & images", isOn: $model.snapshot.captureImages)
                Toggle(isOn: $model.snapshot.ocrImages) {
                    Text("Index screenshot text for search")
                    Text("Uses on-device OCR. You can still extract text with ⌘O when this is off.")
                }
                .disabled(!model.snapshot.captureImages)
            } footer: {
                Text("Pinned items are never removed automatically.")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.inkSecondary)
            }

            Section("Storage") {
                LabeledContent("Items", value: itemSummary)
                LabeledContent("Disk Usage", value: diskSummary)
                LabeledContent("Location") {
                    Button("Reveal in Finder", action: model.revealStorageInFinder)
                        .disabled(model.store.persistence == nil)
                }
            }

            Section {
                HStack {
                    Button("Clear Unpinned", action: model.clearUnpinned)
                        .disabled(!model.store.hasUnpinnedItems)
                    Spacer()
                    Button("Clear All History…", role: .destructive) { confirmClearAll = true }
                        .disabled(
                            model.store.items.isEmpty
                                && (model.storageUsage?.imageCount ?? 0) == 0
                                && (model.storageUsage?.quarantinedCount ?? 0) == 0
                        )
                }
                if let error = model.clearError {
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundStyle(Color(nsColor: .systemRed))
                }
            }
        }
        .alert("Clear all clipboard history?", isPresented: $confirmClearAll) {
            Button("Clear All", role: .destructive, action: model.clearEverything)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes every item, including pinned items and saved images. It can’t be undone.")
        }
        .onAppear(perform: model.refreshStorage)
    }

    private var itemSummary: String {
        let total = model.store.items.count
        let pinned = model.store.items.filter(\.isPinned).count
        return "\(total) total · \(pinned) pinned"
    }

    private var diskSummary: String {
        guard let usage = model.storageUsage else { return "—" }
        let size = ByteCountFormatter.string(fromByteCount: usage.totalBytes, countStyle: .file)
        let images = usage.imageCount == 1 ? "1 image" : "\(usage.imageCount) images"
        return "\(size) · \(images)"
    }

    static func retentionTitle(_ days: Int) -> String {
        switch days {
        case 0: "Never"
        case 1: "24 Hours"
        default: "\(days) Days"
        }
    }
}

// MARK: - Privacy

struct PrivacySettingsPane: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $model.snapshot.ignoreConcealedTypes) {
                    Text("Ignore password managers & concealed items")
                    Text("Skips copies marked concealed, transient or auto-generated.")
                }
                Toggle(isOn: $model.snapshot.ignoreDetectedSecrets) {
                    Text("Skip detected API keys & private keys")
                    Text("Filters copied text and recognised text. Images need a separate scan.")
                }
                Toggle(isOn: $model.snapshot.screenImagesBeforeSaving) {
                    Text("Scan images before saving")
                    Text("Uses on-device OCR even when text indexing is off. Skips images if a key is detected or the scan fails. OCR can miss secrets.")
                }
                .disabled(!model.snapshot.captureImages)
            }

            Section {
                ForEach(model.ignoredApps) { app in
                    HStack(spacing: 10) {
                        Group {
                            if let icon = app.icon {
                                Image(nsImage: icon).resizable()
                            } else {
                                Image(systemName: "app.dashed")
                                    .resizable()
                                    .foregroundStyle(Palette.inkFaint)
                                    .padding(2)
                            }
                        }
                        .frame(width: 22, height: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(app.name)
                                .font(.system(size: 12.5))
                                .lineLimit(1)
                            if app.name != app.bundleID {
                                Text(app.bundleID)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(Palette.inkSecondary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 8)
                        Button {
                            model.removeIgnoredApp(app.bundleID)
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(Palette.inkFaint)
                        }
                        .buttonStyle(.plain)
                        .help("Stop ignoring \(app.name)")
                        .accessibilityLabel("Remove \(app.name)")
                    }
                }
                if model.ignoredApps.isEmpty {
                    Text("No apps are ignored.")
                        .foregroundStyle(Palette.inkSecondary)
                }
                HStack(spacing: 8) {
                    TextField("Bundle ID", text: $model.bundleIDDraft, prompt: Text("com.example.App"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .focusEffectDisabled()
                        .onSubmit(model.addDraftBundleID)
                    Button("Add", action: model.addDraftBundleID)
                        .disabled(model.bundleIDDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if let error = model.bundleIDError {
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundStyle(Color(nsColor: .systemRed))
                }
            } header: {
                Text("Ignored Applications")
            } footer: {
                VStack(spacing: 18) {
                    HStack {
                        Button("Add App…", action: model.addIgnoredApp)
                        Spacer()
                        Button("Reset Defaults", action: model.resetIgnoredApps)
                            .disabled(model.snapshot.ignoredBundleIDs == SettingsSnapshot.defaultIgnoredBundleIDs)
                    }
                    Text("100% local · 0700/0600 permissions · zero telemetry")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(maxWidth: .infinity)
                }
            }

        }
    }
}

// MARK: - Shortcuts

struct ShortcutsSettingsPane: View {
    @ObservedObject var model: SettingsModel

    private var rows: [(String, String)] {
        let plainDefault = model.snapshot.defaultPastePlainText
        return [
            ("Open or close KongClip", model.snapshot.shortcut.displayString),
            ("Move selection", "↑  ↓"),
            ("Switch filter tab", "Tab  /  ⇧Tab"),
            (plainDefault ? "Paste as plain text" : "Paste", "↩"),
            (plainDefault ? "Paste with formatting" : "Paste as plain text", "⇧↩"),
            ("Quick Preview (text, code, colors, images)", "Space  /  ⌘Y"),
            ("Transform & Paste menu", "⌘T"),
            ("Extract & paste image text (OCR)", "⌘O"),
            ("Open URL or reveal file", "⌘↩"),
            ("Add or remove from Paste Queue", "⌘E"),
            ("Paste next item from Paste Queue", "⇧⌘V"),
            ("Paste item 1–9", "⌘1 – ⌘9"),
            ("Pin or unpin", "⌘P"),
            ("Delete item", "⌘⌫"),
            ("Open Settings", "⌘,"),
            ("Close", "Esc")
        ]
    }

    var body: some View {
        Form {
            Section("Keyboard") {
                ForEach(rows, id: \.0) { row in
                    LabeledContent(row.0) { KeyCap(text: row.1) }
                }
            }
            Section("About") {
                LabeledContent("KongClip", value: model.appVersion)
                LabeledContent("License", value: "MIT · Open Source")
            }
        }
    }
}

struct KeyCap: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11.5, weight: .medium, design: .rounded))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 7)
            .frame(height: 20)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Palette.keycapFill))
    }
}
