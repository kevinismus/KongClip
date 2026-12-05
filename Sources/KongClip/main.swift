import AppKit
import ServiceManagement

let arguments = CommandLine.arguments

func appearanceName(from arguments: [String]) -> NSAppearance.Name? {
    if arguments.contains("--dark") { return .darkAqua }
    if arguments.contains("--light") { return .aqua }
    return nil
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    if arguments.contains("--enable-login-item") {
        app.setActivationPolicy(.prohibited)
        do {
            if SMAppService.mainApp.status != .enabled {
                try SMAppService.mainApp.register()
            }
            print("SMAppService.status=\(SMAppService.mainApp.status.rawValue)")
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("login item registration failed: \(error)\n".utf8))
            exit(1)
        }
    }
    if let flagIndex = arguments.firstIndex(of: "--render-settings") {
        guard arguments.indices.contains(flagIndex + 1),
              !arguments[flagIndex + 1].hasPrefix("--") else {
            FileHandle.standardError.write(Data("usage: KongClip --render-settings <output.png> [--dark|--light] [--tab general|history|privacy|shortcuts]\n".utf8))
            exit(64)
        }
        var tab = SettingsTab.general
        if let tabIndex = arguments.firstIndex(of: "--tab") {
            guard arguments.indices.contains(tabIndex + 1),
                  let parsed = SettingsTab(rawValue: arguments[tabIndex + 1]) else {
                FileHandle.standardError.write(Data("unknown --tab; use general, history, privacy or shortcuts\n".utf8))
                exit(64)
            }
            tab = parsed
        }
        app.setActivationPolicy(.prohibited)
        let output = URL(fileURLWithPath: arguments[flagIndex + 1])
        do {
            try PreviewRenderer.renderSettings(to: output, appearanceName: appearanceName(from: arguments), tab: tab)
            print("Wrote \(output.path)")
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("render failed: \(error)\n".utf8))
            exit(1)
        }
    }
    if let flagIndex = arguments.firstIndex(of: "--render-preview") {
        guard arguments.indices.contains(flagIndex + 1),
              !arguments[flagIndex + 1].hasPrefix("--") else {
            FileHandle.standardError.write(Data("usage: KongClip --render-preview <output.png> [--dark|--light]\n".utf8))
            exit(64)
        }
        app.setActivationPolicy(.prohibited)
        let output = URL(fileURLWithPath: arguments[flagIndex + 1])
        do {
            try PreviewRenderer.render(to: output, appearanceName: appearanceName(from: arguments))
            print("Wrote \(output.path)")
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("render failed: \(error)\n".utf8))
            exit(1)
        }
    }

    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
