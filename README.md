# KongClip

A free, open-source, native macOS clipboard history manager inspired by Windows `Win+V`. Built in pure Swift 6 with zero external dependencies, no accounts, and no paywalls.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/preview-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="docs/images/preview-light.png">
    <img alt="KongClip floating clipboard history popover with filter pills, OCR badge, and side Quick Preview" src="docs/images/preview-dark.png" width="640">
  </picture>
</p>

## Install

Requires **macOS 14 (Sonoma)** or newer. Universal binary for Apple Silicon and Intel Macs (2.0 MB DMG, 5.4 MB installed).

### Option 1: Download DMG (recommended, no Xcode required)

1. Download `KongClip-1.1.0-universal.dmg` from [GitHub Releases](https://github.com/kevinismus/KongClip/releases/latest).
2. Open the DMG and drag **KongClip** into **Applications**.
3. Open **KongClip** from Applications.

> **First-launch Gatekeeper note:** KongClip is a free open-source build and is not notarized with a paid Apple Developer ID. On macOS 14 and newer, macOS blocks the first launch of un-notarized downloads. Either open **System Settings > Privacy & Security** and click **Open Anyway**, or remove the quarantine attribute from Terminal:
>
> ```bash
> xattr -dr com.apple.quarantine /Applications/KongClip.app
> ```
>
> You can verify any release archive against `SHA256SUMS.txt` on the release page:
>
> ```bash
> shasum -a 256 -c SHA256SUMS.txt
> ```

### Option 2: Homebrew Cask

```bash
brew tap kevinismus/kongclip https://github.com/kevinismus/KongClip.git
brew install --cask --no-quarantine kongclip
```

### Option 3: Build from source

Requires Xcode 16 or the Swift 6 toolchain.

```bash
git clone https://github.com/kevinismus/KongClip.git
cd KongClip
./scripts/install.sh
```

### Auto-paste permission

To paste into your active app when you press `Enter`, grant **KongClip** permission in **System Settings > Privacy & Security > Accessibility** (there is a one-click **Settings** button inside the popover and Settings window). Without Accessibility, `Enter` still copies the selected item cleanly so you can press `⌘V`.

## Highlights

- **Cursor-near native popover (`320 x <=390 pt`).** Opens next to your active text caret (falling back to your mouse cursor) across Spaces and fullscreen apps using native `.popover` materials, source app icons, compact timestamps, Light and Dark Mode, and Reduce Transparency support.
- **On-device Apple Vision OCR for screenshots.** Extracts text from copied screenshots off the main thread using Apple's local Vision framework. Search screenshots by the text inside them, or press `⌘O` to extract and paste recognized text straight out of any image.
- **Ranked fuzzy search and filter pills.** Search text, titles, URLs, app names and recognised screenshot text. Results highlight the match in context. Use `app:Safari invoice` or `app:"Visual Studio Code" type:code` to narrow results by source. Switch tabs with `Tab` (`All`, `Pinned`, `Images`, `Links`, `Code`) or type inline filters (`type:image`, `type:url`, `type:code`, `type:color`, `type:file`, `is:pinned`).
- **Universal Quick Preview (`Space` / `⌘Y`).** Hover over a clip to preview it without changing the keyboard selection. Move the pointer into the side pane to scroll long clips, file lists or recognised screenshot text. Move away from both to return to the previous preview. Press `Space` with an empty search or `⌘Y` to toggle preview for the selected clip. Long text, code and screenshot previews open around the search match.
- **Transform on paste (`⌘T`).** Strip URL tracking parameters (`utm_*`, `fbclid`, `gclid`, X share params), pretty-print or minify JSON, unwrap multi-line text to a single line, trim trailing whitespace, convert case (`UPPER`, `lower`, `Title`, `camelCase`, `snake_case`), wrap in Markdown code fences or quotes, and convert colors between HEX, RGB, HSL, and SwiftUI.
- **Sequential Paste Queue (`⌘E` / `⇧⌘V`).** Turn on **Record New Copies to Queue** in the menu bar to paste fields in order, including repeats. The badge shows the first remaining position. Pressing `⌘E` on a queued clip removes all its occurrences. If a clipboard write fails, retry or remove the clip.
- **File copy and CSS color support.** Copy single or multiple files in Finder (`Enter` pastes files, `Shift+Enter` pastes POSIX paths, `⌘↩` reveals in Finder). If any file is unavailable, KongClip leaves the clipboard unchanged. Plain-text paste still copies the paths. Parses `#HEX`, `rgb(...)`, and `hsl(...)` color strings with inline swatches.
- **Secret and privacy guard.** Automatically blocks AWS, GitHub, OpenAI, Anthropic, Stripe, Slack, Google, npm, PyPI, HuggingFace, database credential URLs, and PEM private keys (including inside OCR text), alongside concealed pasteboard markers and password managers. By default, the original image is saved before OCR. Enable **Settings > Privacy > Scan images before saving** to skip new images with detected secrets or failed scans. OCR can miss secrets. Timed pause (5 min / 15 min / indefinite) lives in the menu bar. See [SECURITY.md](SECURITY.md).
- **Lightweight and 100% local.** ~30 MB idle RAM, 5.4 MB universal bundle, zero telemetry, zero network requests, and zero third-party packages. Verify linked libraries with `otool -L /Applications/KongClip.app/Contents/MacOS/KongClip`.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/settings-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="docs/images/settings-light.png">
    <img alt="KongClip native macOS Settings window" src="docs/images/settings-dark.png" width="500">
  </picture>
</p>

## Keyboard shortcuts

| Action | Shortcut |
|---|---|
| Open or close KongClip | `⌃⌥V` (customizable) |
| Navigate items | `↑` / `↓` |
| Switch filter tab | `Tab` / `⇧Tab` |
| Paste (original format) | `Enter` |
| Paste as plain text | `Shift+Enter` |
| Quick Preview (text, code, URL, color, files, image) | `Space` (empty search) / `⌘Y` |
| Transform and paste menu | `⌘T` |
| Extract and paste image text (OCR) | `⌘O` |
| Open URL in browser or reveal file in Finder | `⌘↩` |
| Add or remove item from Paste Queue | `⌘E` |
| Paste next item from Paste Queue | `⇧⌘V` |
| Quick paste item 1 through 9 | `⌘1` through `⌘9` (`⇧⌘1` through `⇧⌘9` plain text) |
| Pin or unpin item | `⌘P` |
| Delete selected item | `⌘⌫` |
| Open Settings | `⌘,` |
| Close preview or panel | `Esc` |

## Uninstall

If you installed with Homebrew:

```bash
brew uninstall --cask --zap kongclip
```

If you installed with the DMG, ZIP, or source script:

1. Quit **KongClip** from the menu bar.
2. Move `/Applications/KongClip.app` to Trash.
3. Remove local history and preferences if you want a clean slate:

```bash
rm -rf "$HOME/Library/Application Support/KongClip"
defaults delete com.kevinismus.KongClip
```

## Build, test, and package

```bash
# Run unit tests
swift test

# Build a local release app bundle (dist/KongClip.app)
./scripts/build-app.sh

# Build universal (arm64 + x86_64) DMG, ZIP, and SHA256SUMS.txt
./scripts/release.sh
```

## Architecture

- **`KongClipCore`** is a pure, testable Swift library holding the domain model (`ClipItem`, `ClipKind`, `AppSettings`, `HotKeyShortcut`, `ColorSwatch`), ranked search engine (`ClipSearchEngine`, `ClipFilter`), transform engine (`ClipTransform`), secret and privacy filter (`SecretDetector`, `PasteboardPrivacyFilter`), classifier, retention and persistence store with FIFO Paste Queue, and panel geometry.
- **`KongClip`** is a native AppKit and SwiftUI executable (`NSVisualEffectView`, borderless non-activating `NSPanel`, Carbon hotkey manager, off-main-thread `PasteboardMonitor`, on-device Apple Vision `OCRService`, universal `ImagePreviewPanel`, timed-pause `MenuBarController`, and grouped macOS `SettingsView`).
- **`KongClipTests`** contains Swift Testing suites covering secret detection, transforms, fuzzy and OCR search, Paste Queue ordering, privacy filtering, classification, deduplication, persistence permissions, hotkey validation, settings round-trips, and multi-monitor geometry.

## Credits

Built in Swift 6 with Gemini 4 Neon.

## License

[MIT](LICENSE). Free and open source.
