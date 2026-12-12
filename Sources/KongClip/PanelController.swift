import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Combine
import KongClipCore
import SwiftUI

@MainActor
final class PanelController {
    private struct PreviewKey: Equatable {
        let itemID: UUID
        let query: String
        let isQuickLookForced: Bool
        let filename: String?
        let ocrText: String?
        let panelFrame: CGRect
        let visibleFrame: CGRect
        let appearance: NSAppearance.Name?
        let hasFullImage: Bool
    }

    private let store: ClipStore
    private let settings: AppSettings
    private let ocrService: OCRService?
    private let model: PanelViewModel
    private let panel: FloatingPanel
    private let imagePreviewPanel = ImagePreviewPanel()
    private let hostingView: NSHostingView<ClipboardPanelView>
    private var state: PanelState = .hidden
    private var isClosing = false
    private var isQuickLookOpen = false
    private var isPresentingMenu = false
    private var pointerRowID: UUID?
    private var hoveredID: UUID?
    private var hoverTask: Task<Void, Never>?
    private var previewItem: ClipItem? {
        if let hoveredID, let hovered = store.visibleItems.first(where: { $0.id == hoveredID }) {
            return hovered
        }
        return store.selectedItem
    }
    private var lastPreviewKey: PreviewKey?
    private var previewLoadTask: Task<Void, Never>?
    private var onDemandOCRTask: Task<Void, Never>?
    private var cancellables: Set<AnyCancellable> = []
    var openSettings: () -> Void = {}

    /// `⌘1`–`⌘9` key codes; the ANSI digit codes are not contiguous.
    private static let quickPasteKeyCodes: [Int] = [
        kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
        kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9
    ]

    init(store: ClipStore, settings: AppSettings, ocrService: OCRService? = nil) {
        self.store = store
        self.settings = settings
        self.ocrService = ocrService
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

        model.onRowHover = { [weak self] id, entered in
            guard let self, self.isVisible else { return }
            if entered {
                self.pointerRowID = id
                self.hoverTask?.cancel()
                if self.hoveredID == nil {
                    self.hoveredID = id
                    self.syncPreview()
                } else if self.hoveredID != id {
                    // Crossing a neighbouring row on the way to the pane shouldn't switch clips.
                    self.hoverTask = Task { [weak self] in
                        do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                        guard let self, self.pointerRowID == id else { return }
                        self.hoveredID = id
                        self.syncPreview()
                    }
                }
            } else if self.pointerRowID == id {
                self.pointerRowID = nil
                self.scheduleHoverExit()
            }
        }
        imagePreviewPanel.onPointerExit = { [weak self] in
            self?.scheduleHoverExit()
        }
        model.onPaste = { [weak self] item, plain in self?.paste(item, plainTextOnly: plain) }
        model.onTransformPaste = { [weak self] item, transform in self?.pasteTransformed(item, transform: transform) }
        model.onOpenExternal = { [weak self] item in self?.openExternal(item) }
        model.onPasteOCR = { [weak self] item in self?.pasteOCR(item) }
        model.onPasteNextQueue = { [weak self] in self?.pasteNextFromQueue() }

        panel.keyHandler = { [weak self] event in self?.handleKey(event) ?? false }
        panel.onResignKey = { [weak self] in
            guard let self, case .visible = self.state, !self.isClosing, !self.isPresentingMenu else { return }
            self.hide(restoreFocus: false)
        }

        Publishers.MergeMany([
            store.$items.map { _ in () }.eraseToAnyPublisher(),
            store.$searchQuery.map { _ in () }.eraseToAnyPublisher(),
            store.$activeFilter.map { _ in () }.eraseToAnyPublisher(),
            model.$isAccessibilityTrusted.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            model.$autoPasteEnabled.removeDuplicates().map { _ in () }.eraseToAnyPublisher()
        ])
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.resizeKeepingTop()
        }
        .store(in: &cancellables)

        Publishers.MergeMany([
            store.$searchQuery.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            store.$activeFilter.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            store.$selectedID.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            store.$items.map { _ in () }.eraseToAnyPublisher()
        ])
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.syncPreview()
        }
        .store(in: &cancellables)

        NotificationCenter.default.publisher(for: NSWindow.didMoveNotification, object: panel)
            .merge(with: NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification))
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.syncPreview() }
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
        syncPreview()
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
        store.activeFilter = .all
        isQuickLookOpen = false
        store.resetSelection()
        model.openNonce &+= 1

        let size = CGSize(width: PanelMetrics.width, height: model.preferredHeight)
        panel.setFrame(PanelPositioner.frame(for: size, placement: settings.snapshot.popupPlacement), display: true)
        state = .visible(previousApp: previousApp)
        panel.makeKeyAndOrderFront(nil)
        hostingView.layoutSubtreeIfNeeded()
        focusSearchField()
        panel.invalidateShadow()
        syncPreview()
    }

    func hide(restoreFocus: Bool) {
        guard case let .visible(previousApp) = state else { return }
        isClosing = true
        state = .hidden
        hoverTask?.cancel()
        pointerRowID = nil
        hoveredID = nil
        isQuickLookOpen = false
        previewLoadTask?.cancel()
        previewLoadTask = nil
        onDemandOCRTask?.cancel()
        onDemandOCRTask = nil
        lastPreviewKey = nil
        imagePreviewPanel.hide()
        panel.orderOut(nil)
        model.dismissToast()
        isClosing = false
        if restoreFocus { previousApp?.activate(options: []) }
    }

    func pasteNextFromQueue() {
        if store.isWaitingForEarlierCopy {
            if !isVisible { show() }
            model.showToast(PanelViewModel.Toast(message: "Earlier copy still processing. Try again shortly.", showsUndo: false), duration: .seconds(2))
            return
        }
        guard !store.pasteQueue.isEmpty else {
            model.showToast(PanelViewModel.Toast(message: "Paste queue is empty", showsUndo: false), duration: .seconds(2))
            return
        }
        store.pasteNext { item in
            paste(item, plainTextOnly: settings.snapshot.defaultPastePlainText, fromQueue: true)
        }
    }

    @discardableResult
    private func paste(_ item: ClipItem, plainTextOnly: Bool, fromQueue: Bool = false) -> Bool {
        let target: NSRunningApplication?
        switch state {
        case .visible(let previousApp):
            target = previousApp
        case .hidden:
            guard fromQueue else { return false }
            let frontmost = NSWorkspace.shared.frontmostApplication
            target = frontmost?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : frontmost
        }
        guard let change = PastePerformer(store: store).write(item, plainTextOnly: plainTextOnly) else {
            let message: String
            switch item.kind {
            case .files where !plainTextOnly: message = "Couldn’t copy all files. Check their locations."
            case .image where !plainTextOnly: message = "Couldn’t copy the image."
            default: message = "Couldn’t copy this item. Try again."
            }
            if fromQueue {
                if !isVisible { show() }
                if !store.visibleItems.contains(where: { $0.id == item.id }) {
                    store.searchQuery = ""
                    store.activeFilter = .all
                }
                store.selectedID = item.id
            }
            let feedback = fromQueue ? "Copy failed. Retry or press ⌘E to remove." : message
            model.showToast(PanelViewModel.Toast(message: feedback, showsUndo: false), duration: .seconds(3))
            return false
        }
        let autoPaste = settings.snapshot.autoPaste
        hide(restoreFocus: !autoPaste)
        if autoPaste {
            PastePerformer.activateAndPaste(into: target, expectedChangeCount: change)
        }
        return true
    }

    private func pasteTransformed(_ item: ClipItem, transform: ClipTransform) {
        guard case let .visible(previousApp) = state else { return }
        guard let output = transform.apply(to: item), !output.isEmpty else {
            model.showToast(PanelViewModel.Toast(message: "Transform not available for this item", showsUndo: false), duration: .seconds(2))
            return
        }
        guard let expectedChangeCount = PastePerformer(store: store).writeTransformed(output, itemID: item.id) else {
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

    private func pasteOCR(_ item: ClipItem) {
        guard case .image = item.kind else { return }
        if item.hasOCRText {
            pasteTransformed(item, transform: .ocrText)
            return
        }
        guard let ocrService else {
            model.showToast(PanelViewModel.Toast(message: "No text recognized in image", showsUndo: false), duration: .seconds(2))
            return
        }
        model.showToast(PanelViewModel.Toast(message: "Recognizing text…", showsUndo: false), duration: .seconds(4))
        let imageData = item.imageFilename.flatMap { store.pendingImageBytes(for: $0) }
        let imageURL = store.imageURL(for: item)
        let itemID = item.id
        onDemandOCRTask?.cancel()
        onDemandOCRTask = Task { [weak self] in
            guard let self else { return }
            let recognized = await ocrService.recognizeNow(itemID: itemID, imageData: imageData, imageURL: imageURL)
            guard !Task.isCancelled else { return }
            guard let recognized, !recognized.isEmpty else {
                self.model.showToast(PanelViewModel.Toast(message: "No text found in image", showsUndo: false), duration: .seconds(2))
                return
            }
            if !self.store.updateOCRText(recognized, for: itemID) {
                self.model.showToast(PanelViewModel.Toast(message: "Skipped OCR text (detected secret)", showsUndo: false), duration: .seconds(2))
                return
            }
            if self.isVisible, let updated = self.store.items.first(where: { $0.id == itemID }) {
                self.pasteTransformed(updated, transform: .ocrText)
            }
        }
    }

    private func openExternal(_ item: ClipItem) {
        switch item.kind {
        case let .url(urlString, _):
            guard let url = URL(string: urlString) else { return }
            hide(restoreFocus: false)
            NSWorkspace.shared.open(url)
        case let .files(paths):
            let urls = paths.map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
            guard !urls.isEmpty else {
                model.showToast(PanelViewModel.Toast(message: "File no longer exists on disk", showsUndo: false), duration: .seconds(2))
                return
            }
            hide(restoreFocus: false)
            NSWorkspace.shared.activateFileViewerSelecting(urls)
        default:
            break
        }
    }

    private func showTransformMenu(for item: ClipItem) {
        let transforms = ClipTransform.availableTransforms(for: item)
        guard !transforms.isEmpty else {
            model.showToast(PanelViewModel.Toast(message: "No transforms for this item", showsUndo: false), duration: .seconds(2))
            return
        }
        let menu = NSMenu()
        let runner = TransformMenuTarget { [weak self] transform in
            self?.pasteTransformed(item, transform: transform)
        }
        for transform in transforms {
            let menuItem = NSMenuItem(title: transform.title, action: #selector(TransformMenuTarget.run(_:)), keyEquivalent: "")
            menuItem.target = runner
            menuItem.representedObject = transform
            if let image = NSImage(systemSymbolName: transform.symbol, accessibilityDescription: nil) {
                image.isTemplate = true
                menuItem.image = image
            }
            menu.addItem(menuItem)
        }
        isPresentingMenu = true
        let anchor = NSPoint(x: panel.frame.width - 140, y: panel.frame.height / 2)
        _ = withExtendedLifetime(runner) {
            menu.popUp(positioning: nil, at: anchor, in: hostingView)
        }
        isPresentingMenu = false
        if isVisible {
            panel.makeKeyAndOrderFront(nil)
            focusSearchField()
        }
    }

    private func cycleFilter(reverse: Bool) {
        let all = ClipFilter.allCases
        guard let idx = all.firstIndex(of: store.effectiveFilter) else { return }
        let nextIdx = reverse ? (idx - 1 + all.count) % all.count : (idx + 1) % all.count
        store.selectFilter(all[nextIdx])
    }

    /// Applies the "paste plain text by default" preference: Shift always picks the other format.
    private func plainTextOnly(shift: Bool) -> Bool {
        shift != settings.snapshot.defaultPastePlainText
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        if hoveredID != nil {
            hoverTask?.cancel()
            pointerRowID = nil
            hoveredID = nil
            syncPreview()
        }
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
        case kVK_Tab:
            cycleFilter(reverse: flags.contains(.shift))
        case kVK_Space where flags.isEmpty && store.searchQuery.isEmpty:
            isQuickLookOpen.toggle()
            syncPreview()
        case kVK_ANSI_Y where flags == .command:
            isQuickLookOpen.toggle()
            syncPreview()
        case kVK_ANSI_T where flags == .command:
            if let item = store.selectedItem { showTransformMenu(for: item) }
        case kVK_ANSI_O where flags == .command:
            if let item = store.selectedItem { pasteOCR(item) }
        case kVK_ANSI_E where flags == .command:
            if let item = store.selectedItem {
                store.toggleInPasteQueue(id: item.id)
                let msg = store.pasteQueuePosition(of: item.id).map { "Added to Paste Queue (#\($0))" } ?? "Removed from Paste Queue"
                model.showToast(PanelViewModel.Toast(message: msg, showsUndo: false), duration: .milliseconds(1600))
            }
        case kVK_ANSI_V where flags == [.command, .shift]:
            pasteNextFromQueue()
        case kVK_Return, kVK_ANSI_KeypadEnter:
            guard let item = store.selectedItem else { return true }
            if flags == .command {
                openExternal(item)
            } else {
                paste(item, plainTextOnly: plainTextOnly(shift: flags.contains(.shift)))
            }
        case kVK_Escape:
            if isQuickLookOpen {
                isQuickLookOpen = false
                syncPreview()
            } else {
                hide(restoreFocus: true)
            }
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
        syncPreview()
    }

    private func scheduleHoverExit() {
        guard hoveredID != nil, pointerRowID == nil else { return }
        hoverTask?.cancel()
        hoverTask = Task { [weak self] in
            // A row exit arrives before the pointer enters the separate preview window.
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(220)) } catch { return }
                guard let self, self.isVisible, self.hoveredID != nil else { return }
                if self.imagePreviewPanel.isVisible {
                    let pointer = NSEvent.mouseLocation
                    let preview = self.imagePreviewPanel.frame
                    if preview.contains(pointer) { return }
                    if PanelGeometry.previewGap(panel: self.panel.frame, preview: preview).contains(pointer) { continue }
                }
                self.hoveredID = nil
                self.syncPreview()
                return
            }
        }
    }

    private func syncPreview() {
        guard isVisible,
              let item = previewItem,
              let visibleFrame = (panel.screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame else {
            hidePreviewPanel()
            return
        }

        let query = ClipSearchEngine.parseQuery(store.searchQuery).textQuery
        let showOnHover = hoveredID == item.id
        if case let .image(filename, width, height, _, format) = item.kind {
            guard settings.snapshot.showImagePreviewPopover || isQuickLookOpen else {
                hidePreviewPanel()
                return
            }
            let cachedFull = model.cachedPreviewImage(for: item)
            let key = PreviewKey(
                itemID: item.id,
                query: query,
                isQuickLookForced: isQuickLookOpen,
                filename: filename,
                ocrText: item.ocrText,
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
                ocrText: item.ocrText,
                query: query,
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
                          self.previewItem?.id == expectedID,
                          loaded != nil else { return }
                    self.syncPreview()
                }
            }
            return
        }

        guard isQuickLookOpen || showOnHover else {
            hidePreviewPanel()
            return
        }
        previewLoadTask?.cancel()
        previewLoadTask = nil
        let key = PreviewKey(
            itemID: item.id,
            query: query,
            isQuickLookForced: true,
            filename: nil,
            ocrText: nil,
            panelFrame: panel.frame,
            visibleFrame: visibleFrame,
            appearance: imagePreviewPanel.appearance?.name,
            hasFullImage: false
        )
        if key == lastPreviewKey, imagePreviewPanel.isVisible { return }
        lastPreviewKey = key
        imagePreviewPanel.showItem(
            item,
            sourceAppName: model.sourceAppName(for: item.sourceBundleID),
            sourceAppIcon: model.sourceAppIcon(for: item.sourceBundleID),
            timeLabel: model.timeLabel(for: item),
            query: query,
            beside: panel.frame,
            in: visibleFrame
        )
    }

    private func hidePreviewPanel() {
        previewLoadTask?.cancel()
        previewLoadTask = nil
        lastPreviewKey = nil
        imagePreviewPanel.hide()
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

@MainActor
private final class TransformMenuTarget: NSObject {
    private let handler: (ClipTransform) -> Void

    init(handler: @escaping (ClipTransform) -> Void) {
        self.handler = handler
    }

    @objc func run(_ sender: NSMenuItem) {
        guard let transform = sender.representedObject as? ClipTransform else { return }
        handler(transform)
    }
}
