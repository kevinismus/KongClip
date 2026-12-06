# Changelog

All notable changes to KongClip are documented in this file.

## [1.0.0] - 2026-12-06

### Added

- Native macOS clipboard history manager built in Swift 6 with zero external dependencies (macOS 14+ universal binary for Apple Silicon and Intel).
- Cursor-near floating popover (`320 x <=390 pt`) using native `.popover` materials with source app icons, compact timestamps, contextual keyboard footer, Light and Dark Mode, and Reduce Transparency support.
- On-device Apple Vision OCR (`OCRService`) for screenshots and copied images, enabling full-text search inside images and one-key text extraction (`⌘O`) with secret filtering.
- Ranked fuzzy and multi-token search (`ClipSearchEngine`) with filter pills (`All`, `Pinned`, `Images`, `Links`, `Code`) cycled via `Tab` and inline `type:` filters.
- Universal side Quick Preview (`Space` / `⌘Y`) supporting screenshots (with OCR snippet), multi-line text and code, URLs, file lists, and CSS color swatches (`#HEX`, `rgb()`, `hsl()`, and SwiftUI conversion).
- Instant Transform and Paste (`⌘T` and context menu): strip URL tracking params, format or minify JSON, trim whitespace, join to single line, case conversions, Markdown code fences and quotes, and color format conversions.
- Sequential FIFO Paste Queue (`⌘E`, `⇧⌘V`, and menu bar auto-record mode) preserving copy-time ordering across async captures.
- High-confidence secret detector (`SecretDetector`) blocking leaked API keys, private keys, and database credentials across both clipboard text and screenshot OCR.
- Multi-file Finder copy support (paste as files or POSIX paths, `⌘↩` Reveal in Finder) and timed pause (5 min, 15 min, indefinite) with visual paused menu bar state.
- Universal release packaging (`scripts/release.sh`) producing a drag-to-Applications DMG, ZIP archive, `SHA256SUMS.txt`, and Homebrew Cask (`Casks/kongclip.rb`).
