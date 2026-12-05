import KongClipCore
import SwiftUI

/// Click-to-record field for the global shortcut. Esc cancels; Reset restores ⌃⌥V.
struct HotKeyRecorderView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 6) {
                Button {
                    model.isRecording ? model.stopRecording() : model.startRecording()
                } label: {
                    HStack(spacing: 5) {
                        if model.isRecording {
                            Image(systemName: "record.circle")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        Text(model.recorderLabel)
                            .font(.system(size: 12, weight: .medium, design: model.isRecording ? .default : .rounded))
                            .monospacedDigit()
                    }
                    .foregroundStyle(model.isRecording ? Color.accentColor : Palette.ink)
                    .frame(minWidth: 96)
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(model.isRecording ? Color.accentColor.opacity(0.14) : Palette.keycapFill)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Palette.neutralBorder, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(model.isRecording ? "Press a new shortcut, or Esc to cancel" : "Click to record a new shortcut")
                .accessibilityLabel("Global shortcut")
                .accessibilityValue(model.activeShortcut?.displayString ?? "Unavailable")

                Button("Reset", action: model.resetShortcut)
                    .controlSize(.small)
                    .disabled(
                        model.activeShortcut == .defaultShortcut
                            && model.snapshot.shortcut == .defaultShortcut
                            && !model.isRecording
                            && model.shortcutError == nil
                    )
            }
            if let error = model.shortcutError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(nsColor: .systemRed))
                    .labelStyle(.titleAndIcon)
            } else if model.isRecording {
                Text("Press Esc to cancel")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.inkSecondary)
            }
        }
        .onDisappear { model.stopRecording() }
    }
}
