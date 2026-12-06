import AppKit
import ApplicationServices
import Carbon.HIToolbox
import KongClipCore
import Combine
import SwiftUI

@MainActor
final class PanelController {
    private struct PreviewKey: Equatable {
        let itemID: UUID
        let filename: String
        let panelFrame: CGRect
        let visibleFrame: CGRect
        let appearance: NSAppearance.Name?
        let hasFullImage: Bool
    }

    private let store: ClipStore
    private let settings: AppSettings
    private let model: PanelViewModel
    private let panel: FloatingPanel
    private let imagePreviewPanel = ImagePreviewPanel()
    private let hostingView: NSHostingView<ClipboardPanelView>
    private var state: PanelState = .hidden
    private var isClosing = false
    private var lastPreviewKey: PreviewKey?
    private var previewLoadTask: Task<Void, Never>?
    private var cancellables: Set<AnyCancellable> = []
    var openSettings: () -> Void = {}

    /// `⌘1`–`⌘9` key codes; the ANSI digit codes are not contiguous.
    private static let quickPasteKeyCodes: [Int] = [
        kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
        kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9
    ]

    init(store: ClipStore, settings: AppSettings) {
        self.store = store
        self.settings = settings
        self.model = PanelViewModel(
            store: store,
            isAccessibilityTrusted: AXIsProcessTrusted(),
            autoPasteEnabled: settings.snapshot.autoPaste,
            shortcutDisplay: settings.snapshot.shortcut.displayString
        )
        let size = CGSize(width: PanelMetrics.width, height: PanelMetrics.maxHeight)
        self.panel = FloatingPanel(contentRect: CGRect(origin: .zero, size: size))
        self.hostingView = NSHostingView(rootView: ClipboardPanelView(model: model))
        hostingView.sizingOptions = []
        panel.contentView = hostingView

        model.onPaste = { [weak self] item, plain in self?.paste(item, plainTextOnly: plain) }
        panel.keyHandler = { [weak self] event in self?.handleKey(event) ?? false }
        panel.onResignKey = { [weak self] in
            guard let self, case .visible = self.state, !self.isClosing else { return }
            self.hide(restoreFocus: false)
        }

        Publishers.Merge4(
            store.$items.map { _ in () }.eraseToAnyPublisher(),
            store.$searchQuery.map { _ in () }.eraseToAnyPublisher(),
            model.$isAccessibilityTrusted.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            model.$autoPasteEnabled.removeDuplicates().map { _ in () }.eraseToAnyPublisher()
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.resizeKeepingTop()
        }
        .store(in: &cancellables)

        Publishers.Merge(
            store.$selectedID.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            store.$items.map { _ in () }.eraseToAnyPublisher()
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.syncImagePreview()
        }
        .store(in: &cancellables)

        NotificationCenter.default.publisher(for: NSWindow.didMoveNotification, object: panel)
            .merge(with: NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification))
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.syncImagePreview() }
            .store(in: &cancellables)

        settings.$snapshot
            .receive(on: RunLoop.main)
            .sink { [weak self] snapshot in self?.apply(snapshot) }
            .store(in: &cancellables)
    }

    private func apply(_ snapshot: SettingsSnapshot) {
        let appearance = snapshot.themeOverride.appearance
        panel.appearance = appearance
        imagePreviewPanel.appearance = appearance
        model.pastePlainByDefault = snapshot.defaultPastePlainText
        model.autoPasteEnabled = snapshot.autoPaste
        model.shortcutDisplay = snapshot.shortcut.displayString
        syncImagePreview()
    }

    var isVisible: Bool {
        if case .visible = state { return true }
        return false
    }

    func toggle() {
        isVisible ? hide(restoreFocus: true) : show()
    }

    func show() {
        let frontmost = NSWorkspace.shared.frontmostApplication
        let previousApp = frontmost?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : frontmost
        store.pruneExpired()
        model.isAccessibilityTrusted = AXIsProcessTrusted()
        model.autoPasteEnabled = settings.snapshot.autoPaste
        store.searchQuery = ""
        store.resetSelection()
        model.openNonce &+= 1

        let size = CGSize(width: PanelMetrics.width, height: model.preferredHeight)
        panel.setFrame(PanelPositioner.frame(for: size, placement: settings.snapshot.popupPlacement), display: true)
        state = .visible(previousApp: previousApp)
        panel.makeKeyAndOrderFront(nil)
        hostingView.layoutSubtreeIfNeeded()
        focusSearchField()
        panel.invalidateShadow()
        syncImagePreview()
    }

    func hide(restoreFocus: Bool) {
        guard case let .visible(previousApp) = state else { return }
        isClosing = true
        state = .hidden
        previewLoadTask?.cancel()
        previewLoadTask = nil
        lastPreviewKey = nil
        imagePreviewPanel.hide()
        panel.orderOut(nil)
        model.dismissToast()
        isClosing = false
        if restoreFocus { previousApp?.activate(options: []) }
    }

    private func paste(_ item: ClipItem, plainTextOnly: Bool) {
        guard case let .visible(previousApp) = state else { return }
        guard let expectedChangeCount = PastePerformer(store: store).write(item, plainTextOnly: plainTextOnly) else {
            if case .image = item.kind, !plainTextOnly {
                model.showToast(
                    PanelViewModel.Toast(message: "Image file is no longer available", showsUndo: false),
                    duration: .seconds(2)
                )
                return
            }
            hide(restoreFocus: true)
            return
        }
        guard settings.snapshot.autoPaste else {
            hide(restoreFocus: true)
            return
        }
        hide(restoreFocus: false)
        PastePerformer.activateAndPaste(into: previousApp, expectedChangeCount: expectedChangeCount)
    }

    /// Applies the "paste plain text by default" preference: Shift always picks the other format.
    private func plainTextOnly(shift: Bool) -> Bool {
        shift != settings.snapshot.defaultPastePlainText
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if settings.snapshot.shortcut.matches(event) {
            hide(restoreFocus: true)
            return true
        }
        let commandOnly = flags.subtracting(.shift) == .command
        if commandOnly, let index = Self.quickPasteKeyCodes.firstIndex(of: Int(event.keyCode)) {
            let visible = store.visibleItems
            if visible.indices.contains(index) {
                paste(visible[index], plainTextOnly: plainTextOnly(shift: flags.contains(.shift)))
            }
            return true
        }

        // Let the search field editor handle IME composition (candidate navigation, Return, Esc).
        if let fieldEditor = panel.firstResponder as? NSTextView, fieldEditor.hasMarkedText() {
            return false
        }

        switch Int(event.keyCode) {
        case kVK_UpArrow:
            store.moveSelection(delta: -1)
        case kVK_DownArrow:
            store.moveSelection(delta: 1)
        case kVK_Return, kVK_ANSI_KeypadEnter:
            guard let item = store.selectedItem else { return true }
            paste(item, plainTextOnly: plainTextOnly(shift: flags.contains(.shift)))
        case kVK_Escape:
            hide(restoreFocus: true)
        case kVK_ANSI_P where flags.contains(.command):
            if let id = store.selectedID { store.togglePin(id: id) }
        case kVK_Delete where flags.contains(.command),
             kVK_ForwardDelete where flags.contains(.command):
            if let id = store.selectedID { store.delete(id: id) }
        case kVK_ForwardDelete where store.searchQuery.isEmpty:
            if let id = store.selectedID { store.delete(id: id) }
        case kVK_ANSI_Comma where flags == .command:
            hide(restoreFocus: false)
            openSettings()
        default:
            return false
        }
        return true
    }

    private func resizeKeepingTop() {
        guard isVisible else { return }
        let height = model.preferredHeight
        var frame = panel.frame
        guard abs(frame.height - height) > 0.5 else { return }
        let top = frame.maxY
        frame.size.height = height
        frame.origin.y = top - height
        if let visible = panel.screen?.visibleFrame, frame.minY < visible.minY + 12 {
            frame.origin.y = visible.minY + 12
        }
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
        syncImagePreview()
    }

    private func syncImagePreview() {
        guard isVisible,
              settings.snapshot.showImagePreviewPopover,
              let item = store.selectedItem,
              case let .image(filename, width, height, _, format) = item.kind,
              let visibleFrame = (panel.screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame else {
            previewLoadTask?.cancel()
            previewLoadTask = nil
            lastPreviewKey = nil
            imagePreviewPanel.hide()
            return
        }

        let cachedFull = model.cachedPreviewImage(for: item)
        let key = PreviewKey(
            itemID: item.id,
            filename: filename,
            panelFrame: panel.frame,
            visibleFrame: visibleFrame,
            appearance: imagePreviewPanel.appearance?.name,
            hasFullImage: cachedFull != nil
        )
        if key == lastPreviewKey, imagePreviewPanel.isVisible { return }
        lastPreviewKey = key

        let displayImage = cachedFull ?? model.cachedThumbnail(for: item)
        imagePreviewPanel.show(
            image: displayImage,
            title: item.displayTitle,
            metadata: "\(width) × \(height) · \(format.uppercased())",
            imagePixelSize: CGSize(width: width, height: height),
            beside: panel.frame,
            in: visibleFrame
        )

        previewLoadTask?.cancel()
        previewLoadTask = nil
        if cachedFull == nil {
            let expectedID = item.id
            previewLoadTask = Task { [weak self] in
                guard let self else { return }
                let loaded = await self.model.loadPreviewImage(for: item)
                guard !Task.isCancelled,
                      self.isVisible,
                      self.store.selectedID == expectedID,
                      loaded != nil else { return }
                self.syncImagePreview()
            }
        }
    }

    private func focusSearchField() {
        guard let field = Self.findSearchField(in: hostingView) else { return }
        panel.makeFirstResponder(field)
    }

    private static func findSearchField(in view: NSView) -> SearchTextField? {
        if let field = view as? SearchTextField { return field }
        for subview in view.subviews {
            if let field = findSearchField(in: subview) { return field }
        }
        return nil
    }
}
