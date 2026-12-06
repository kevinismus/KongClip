# Changelog

All notable changes to KongClip are documented in this file.

## [1.0.0] - 2026-12-06

### Added

- Native macOS clipboard history manager built in Swift 6 with zero external dependencies (macOS 14+ universal binary for Apple Silicon and Intel).
- Cursor-near floating popover (`300 x <=320 pt`) using native `.popover` materials with Light Mode, Dark Mode, and Reduce Transparency support.
- Off-main-thread screenshot and image capture (PNG, JPEG, HEIC, WebP, TIFF, GIF, and copied image files) with wide inline preview cards and a non-activating Quick Preview side popover.
- Customizable global hotkey (defaults to `Control+Option+V`) via Carbon `RegisterEventHotKey` with a live shortcut recorder in Settings.
- Keyboard-first controls: instant search, arrow navigation, `Command+1` through `Command+9` quick paste, `Enter` (original format) and `Shift+Enter` (plain text), `Command+P` pin, `Command+Delete` delete, and `Command+,` Settings.
- Inline color swatch previews for copied hex colors (`#RGB`, `#RRGGBB`, `#RRGGBBAA`).
- Privacy filtering for concealed, transient, and auto-generated pasteboard markers plus default password-manager exclusions, with atomic `0700`/`0600` local storage.
- First-launch popover display with hotkey hint and Accessibility prompt support.
- Universal release packaging (`scripts/release.sh`) producing a drag-to-Applications DMG, ZIP archive, `SHA256SUMS.txt`, and Homebrew Cask (`Casks/kongclip.rb`).
