# Contributing to KongClip

Thank you for your interest in improving KongClip.

## Requirements

- macOS 14 (Sonoma) or newer
- Xcode 16+ / Swift 6 toolchain

## Local Development

```bash
# Run the full unit test suite
swift test

# Build a release app bundle in dist/KongClip.app
./scripts/build-app.sh

# Build, install to /Applications/KongClip.app, and launch
./scripts/install.sh

# Package universal (arm64 + x86_64) DMG, ZIP, and SHA256SUMS.txt
./scripts/release.sh
```

To force ad-hoc signing locally (ignoring Keychain certificates):

```bash
KONGCLIP_SIGN_IDENTITY=- ./scripts/build-app.sh
```

To render UI preview PNGs without touching your live clipboard or history:

```bash
./dist/KongClip.app/Contents/MacOS/KongClip --render-preview dist/preview-dark.png --dark
./dist/KongClip.app/Contents/MacOS/KongClip --render-settings dist/settings-dark.png --dark
```

## Architecture

- `Sources/KongClipCore/` — Pure, testable domain logic (`ClipStore`, `ClipClassifier`, `PasteboardPrivacyFilter`, `HistoryPersistence`, `PanelGeometry`, `AppSettings`, `HotKeyShortcut`, `ColorSwatch`).
- `Sources/KongClip/` — Native AppKit & SwiftUI macOS shell (floating `NSPanel`, Carbon global hotkey, `NSVisualEffectView` materials, off-main-thread pasteboard monitor, side Quick Preview popover, native Settings window).
- `Tests/KongClipTests/` — Swift Testing unit test suites covering `KongClipCore`.

## Guidelines

- Keep zero external dependencies unless strongly justified.
- Add unit tests in `Tests/KongClipTests/` for any new `KongClipCore` logic or bug fix.
- Keep `swift test` and `./scripts/build-app.sh` warning-free under Swift 6 concurrency checks.
- Never log or persist clipboard contents marked concealed, transient, or auto-generated.
