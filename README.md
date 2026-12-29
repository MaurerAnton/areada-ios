<!-- SPDX-License-Identifier: AGPL-3.0-only -->
# Areada for iOS

Areada for iOS is a native Swift and SwiftUI port of the offline reader **Areada** (`iTsMe-Zen/Areada` @ `69e5fcc`, v1.1.4), preserving 100% feature parity offline without ads, analytics, or tracking.

## Upstream Attribution

- Original Android Project: [Areada](https://github.com/iTsMe-Zen/Areada)
- Upstream Commit: `69e5fcc` (`v1.1.4`)
- Upstream License: Apache License, Version 2.0 (full copyright and license notice preserved in [NOTICE](NOTICE))
- iOS Port License: GNU Affero General Public License v3.0 only (`AGPL-3.0-only`, see [LICENSE](LICENSE))

## Features

- **Supported Formats:** EPUB (`.epub`), PDF (`.pdf`), TXT (`.txt`), FB2 (`.fb2`, `.fb2.zip`, `.fbz`), Markdown (`.md`, `.markdown`), and archives (`.zip`, `.7z`, `.gz`, `.bz2`, `.xz`, `.tar`, `.tar.gz` / `.tgz`, `.tar.bz2` / `.tbz2`, `.tar.xz` / `.txz`) containing supported book files with multi-book archive chooser.
- **Local Folder Library:** Folder-based library navigation, nested folder browsing, breadcrumb path segments, refresh, rename, delete, and multi-select batch actions.
- **Home Tabs:** Books (Collection), Reading (in-progress recents), and Bookmarks (grouped by book title with expand/collapse).
- **Search & Filters:** Fast recursive library search index covering folder names, file names, and TXT note content, plus format filters (`All`, `Archives`, `EPUB`, `FB2`, `Markdown`, `PDF`, `TXT`) that preserve ancestor folders containing matching files.
- **Sorting & Pinning:** Sort by Name, Date added, Recently opened, Reading progress, and File type (ascending/descending) with pinned items always first.
- **Readers:**
  - **EPUB Reader:** Pure Swift ZIP reader + container/OPF/NCX/Nav TOC parser, chapter extraction, inline HTML/CSS renderer, chapter search overlay, TOC overlay, progress tracking, and neighbor prefetching.
  - **FB2 Reader:** Pure Swift XML + FB2 ZIP/FBZ parser with embedded base64 image extraction, chapter sections, and rendered HTML view.
  - **Markdown Reader:** CommonMark-style pure Swift Markdown-to-HTML engine with fenced code blocks, inline styles, links, lists, blockquotes, and tables.
  - **PDF Reader:** Native CoreGraphics/PDFKit page renderer with zoom/pan/tap/swipe gestures, outline TOC, page navigation, extracted-text reflow mode with structured paragraph headings, link annotations, and fallback low-level PDF direct `/Dest` and `/Outlines` parser.
  - **Text & Sectioned Notes Reader:** Editable `.txt` notes with `# Heading` sections, section picker, pinned sections, rename/move/delete sections, inline search, undo/redo history, timestamp insertion (`YYYY-MM-DD | hh:mm AM :`), and save/discard prompts.
- **Reader Controls & Comfort:** Day, Sepia, Dark, Sage, Blush, and System themes; Serif/Sans/Mono fonts; font size (12-40sp); line spacing (1.2x-2.4x); orientation; page navigation modes (Swipe, Tap, Buttons) with 6 button layouts; reading ruler overlay; keep screen on; vibrate on page turn; open previous chapter at end; PDF extracted text mode.
- **Bookmarks & Progress:** Persistent local bookmarks for EPUB, FB2, Markdown, PDF (page and extracted-text section), and TXT notes, with custom bookmark names and automatic resume progress.
- **Book Notes:** Create and link local sectioned notes to books directly from the reader settings sheet or home action menu.
- **100% Offline:** No network dependencies, no telemetry, no accounts, no third-party binary SDKs.

## Architecture

- `AreadaCore` (`Sources/AreadaCore`): static library containing all models, pure Swift archive/compression decoders (ZIP, raw deflate, zlib, gzip, tar, BZip2, XZ/LZMA2, 7z), XML parser, EPUB/FB2/Markdown/PDF engines, library repository/search, persistent state store, and `ReaderViewModel`.
- `Areada` (`Sources/AreadaApp`): SwiftUI application with HomeScreen, custom reader screens (`EpubReaderScreen`, `Fb2ReaderScreen`, `MarkdownReaderScreen`, `PdfReaderScreen`, `TextReaderScreen`), settings sheet, dialogs, and theme system.
- `AreadaTests` (`Tests/AreadaTests`): Unit and integration tests linking `AreadaCore`.
- `AreadaUITests` (`UITests/AreadaUITests`): End-to-end XCUITests running against the simulator app bundle.

## Building & Testing

All builds and tests run via GitHub Actions CI on `macos-15` using XcodeGen (`project.yml`), XCTest, XCUITest, and unsigned arm64 Release IPA packaging.

See [PARITY.md](PARITY.md) for the full upstream-to-iOS feature mapping.
