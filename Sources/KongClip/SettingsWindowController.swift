import AppKit
import Combine
import KongClipCore
import SwiftUI

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let model: SettingsModel
    private var window: NSWindow?
    private var lastOrigin: CGPoint?
    private var statusTimer: Timer?
    private var cancellables: Set<AnyCancellable> = []

    init(model: SettingsModel) {
        self.model = model
        super.init()
        model.settings.$snapshot
            .map(\.themeOverride)
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] theme in self?.window?.appearance = theme.appearance }
            .store(in: &cancellables)
    }

    func show(tab: SettingsTab? = nil) {
        if let tab { model.selectedTab = tab }
        let window = self.window ?? makeWindow()
        self.window = window
        model.setWindowVisible(true)
        startStatusPolling()
        bringToFront(window)
        // Re-assert activation after NSMenu / non-activating panel teardown finishes on the next turn.
        DispatchQueue.main.async { [weak self, weak window] in
            guard let self, let window, self.window === window else { return }
            self.bringToFront(window)
        }
    }

    private func bringToFront(_ window: NSWindow) {
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApp.activate(ignoringOtherApps: true)
        window.orderFrontRegardless()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let size = CGSize(width: SettingsMetrics.width, height: SettingsMetrics.height)
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "KongClip Settings"
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace]
        window.appearance = model.settings.snapshot.themeOverride.appearance
        let hosting = NSHostingController(rootView: SettingsView(model: model))
        hosting.sizingOptions = []
        window.contentViewController = hosting
        window.setContentSize(size)
        window.delegate = self
        if let lastOrigin {
            let candidateFrame = window.frameRect(forContentRect: CGRect(origin: lastOrigin, size: size))
            if NSScreen.screens.contains(where: { $0.visibleFrame.contains(candidateFrame) }) {
                window.setFrameOrigin(lastOrigin)
            } else {
                window.center()
            }
        } else {
            window.center()
        }
        return window
    }

    /// Polls Accessibility and Login Item status while the window is open, so granting
    /// access in System Settings shows up without reopening the window.
    private func startStatusPolling() {
        guard statusTimer == nil else { return }
        let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.refreshSystemStatus() }
        }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        statusTimer = timer
    }

    func windowDidResignKey(_ notification: Notification) {
        // Never leave the global hotkey suspended or keys swallowed after the user switches away mid-recording.
        model.stopRecording()
    }

    func windowWillClose(_ notification: Notification) {
        if let closing = notification.object as? NSWindow, closing === window {
            lastOrigin = closing.frame.origin
            closing.delegate = nil
            window = nil
        }
        statusTimer?.invalidate()
        statusTimer = nil
        model.stopRecording()
        model.setWindowVisible(false)
    }
}
