import AppKit
import ServiceManagement

let arguments = CommandLine.arguments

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
    if let flagIndex = arguments.firstIndex(of: "--render-preview") {
        guard arguments.indices.contains(flagIndex + 1),
              !arguments[flagIndex + 1].hasPrefix("--") else {
            FileHandle.standardError.write(Data("usage: KongClip --render-preview <output.png> [--dark|--light]\n".utf8))
            exit(64)
        }
        app.setActivationPolicy(.prohibited)
        let output = URL(fileURLWithPath: arguments[flagIndex + 1])
        let appearanceName: NSAppearance.Name?
        if arguments.contains("--dark") {
            appearanceName = .darkAqua
        } else if arguments.contains("--light") {
            appearanceName = .aqua
        } else {
            appearanceName = nil
        }
        do {
            try PreviewRenderer.render(to: output, appearanceName: appearanceName)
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
