<!-- SPDX-License-Identifier: AGPL-3.0-only -->
# Areada Android to iOS Port Parity Matrix

Upstream repository: `iTsMe-Zen/Areada` @ commit `69e5fcc` (v1.1.4, 21,974 Kotlin source LOC).

## 1. Data Models & Persistence (`data/`)

| Upstream Kotlin File | iOS Swift File | Status | Notes |
| --- | --- | --- | --- |
| `data/reader/ReaderModels.kt` | `Models/DocumentModels.swift` | Complete | `DocumentType`, `ReaderDocument`, `RecentDocument`, `TextDocumentContent` |
| `data/BookStatus.kt` | `Models/DocumentModels.swift` | Complete | `BookStatus`, `bookStatusFromName`, `effectiveBookStatus`, `readingProgressPercent` |
| `data/BookNotes.kt` | `Models/DocumentModels.swift` | Complete | `BookNoteLink`, `hasBookNote` |
| `data/reader/ReaderPreferences.kt` | `Models/ReaderPreferences.swift` | Complete | All 6 themes, 3 fonts, 3 orientations, 3 navigation modes, 6 button layouts, 7 language modes, sanitization, palettes |
| `data/reader/ReadingProgress.kt` | `Models/ReadingProgress.swift` | Complete | Full EPUB/PDF/PDF-extracted-text/TXT progress model |
| `data/reader/ReadingBookmark.kt` | `Models/ReadingBookmark.swift` | Complete | Stable ID builders and bucket clamping |
| `data/reader/ReadingBookmarkActions.kt` | `Models/ReadingBookmark.swift` | Complete | Create, toggle, move, convert to progress, rename, re-attach document |
| `data/reader/RecentReadingActions.kt` | `Models/ReadingBookmark.swift` | Complete | Open update, remove, move, progress save completion, rename |
| `data/NoteSections.kt` | `Models/NoteSections.swift` | Complete | `# Heading` parse/serialize, unique titles, add/rename/move sections |
| `data/reader/RecentDocumentStore.kt` | `Storage/ReaderStateStore.swift` | Complete | Persisted via `areada_reader` suite recents key |
| `data/reader/ReaderStateStore.kt` | `Storage/ReaderStateStore.swift` | Complete | Full JSON persistence for preferences, progress, roots, sort/filter, pins, addedAt, bookmarks, statuses, notes, links, last sections, recents, legacy ruler migration |
| `data/TextEncoding.kt` | `Utilities/TextEncodingAndResolver.swift` | Complete | UTF-8/UTF-16LE/UTF-16BE BOM, zero-pattern UTF-16 detection, ISO-8859-1 fallback |
| `data/DocumentResolver.kt` | `Utilities/TextEncodingAndResolver.swift` | Complete | MIME and extension detection for all formats & archives |
| `data/ZipBookContainer.kt` | `Models/ZipAndArchiveBookContainer.swift` | Complete | Safe entry filtering, URI encoding/decoding, supported book extraction |
| `data/ArchiveBookContainer.kt` | `Models/ZipAndArchiveBookContainer.swift` | Complete | tar/tar.gz/tar.bz2/tar.xz/gz/bz2/xz/7z listing and extraction |
| `data/AreadaCacheManager.kt` | `Storage/AreadaCacheManager.swift` | Complete | Thread-safe cache lock, 25MB target / 50MB hard limit cleanup, protected roots |

## 2. Library & Search (`data/library/`)

| Upstream Kotlin File | iOS Swift File | Status | Notes |
| --- | --- | --- | --- |
| `data/library/LibraryModels.kt` | `Models/LibraryModels.swift` | Complete | Roots, path segments, picker entries, sort modes, filters, folders, books, search models |
| `data/library/NaturalSort.kt` | `Library/LibraryStateHelpers.swift` | Complete | Natural numeric run comparison and case-insensitive tie-breaks |
| `data/library/ListOrderHelpers.kt` | `Library/LibraryStateHelpers.swift` | Complete | `moveListItem` with bounds clamping |
| `data/library/LibraryStateHelpers.kt` | `Library/LibraryStateHelpers.swift` | Complete | Root signature, picker entries, equality checks, ancestor folder type mapping, sorting, completion detection |
| `data/library/LibraryRepository.kt` | `Library/LibraryRepository.swift` | Complete | Folder load, create/rename/delete folders/books/notes, text reading/writing, book location resolution |
| `data/library/LibrarySearch.kt` | `Library/LibrarySearch.swift` | Complete | Recursive search with depth/visit/result caps, TXT content search, search index builder/filter, home filter helpers |

## 3. Pure Swift Archive & XML Engines

| Upstream Dependency / File | iOS Swift File | Status | Notes |
| --- | --- | --- | --- |
| `commons-compress` ZIP + `ZipInputStream` | `Archives/ZlibInflater.swift`, `Archives/ZipArchiveReader.swift` | Complete | Pure Swift raw DEFLATE, zlib, gzip, Adler-32, CRC-32, ZIP local/central/EOCD/ZIP64 parser |
| `commons-compress` tar/gzip/bzip2/xz | `Archives/TarAndCompression.swift` | Complete | Pure Swift TAR, gzip, BZip2 (BWT + MTF + Huffman), XZ/LZMA2 decoder |
| `commons-compress` 7z | `Archives/SevenZipReader.swift` | Complete | Pure Swift 7z header, streams info, folders, files info, codec bridge |
| `org.w3c.dom` / `DocumentBuilderFactory` | `Parsers/XMLNode.swift` | Complete | Pure Swift XML DOM parser with entity decoding, CDATA, comments, DOCTYPE skipping |

## 4. Readers & Engines (`reader/`)

| Upstream Kotlin File | iOS Swift File | Status | Notes |
| --- | --- | --- | --- |
| `reader/epub/EpubEngine.kt` | `Parsers/EpubEngine.swift` | Complete | Parsing, container/OPF manifest/spine/NCX/Nav TOC, chapter extraction, referenced asset extraction, HTML sanitization, styled rendering |
| `reader/fb2/LocalTextExtractor.kt`, `Fb2Book.kt`, `Fb2Engine.kt` | `Parsers/Fb2Engine.swift` | Complete | FB2 & ZIP/FBZ XML parsing, embedded binary base64 image extraction, sections, HTML formatting, plain text extraction |
| `reader/markdown/MarkdownEngine.kt` | `Parsers/MarkdownEngine.swift` | Complete | Title extraction, Markdown-to-HTML converter, inline formatting, CSS theme shell |
| `reader/pdf/PdfOutlineModels.kt`, `PdfTextProcessor.kt` | `Parsers/PdfModels.swift` | Complete | Outline flattening, structured paragraph/heading heuristics, link hit testing, coordinate transforms, cache trimming |
| `reader/pdf/PdfPageRenderer.kt` | `Parsers/PdfPageRenderer.swift` | Complete | CGPDFDocument/PDFKit page rendering, text/structure extraction, links, outlines, pure Swift fallback `/Dest` link and `/Outlines` parser |

## 5. State Management & UI (`ui/`)

| Upstream Kotlin File | iOS Swift File | Status | Notes |
| --- | --- | --- | --- |
| `ui/reader/ReaderViewModel.kt` (2,514 lines) | `State/ReaderViewModel.swift` | Complete | Full state machine: initialize, roots, folder navigation & cache, search debounce, open document (ZIP/archives/EPUB/PDF/FB2/MD/TXT), book notes, bookmarks, recents, progress, notes CRUD, pin, delete, rename, cache cleanup |
| `ui/reader/ReaderUiState.kt`, `ReaderUtils.kt` | `State/ReaderUiState.swift` | Complete | `ReaderUiState`, `ReaderScreen` cases, `withLatestProgress` |
| `ui/theme/Theme.kt` | `Sources/AreadaApp/Theme/AreadaTheme.swift` | Complete | All 6 theme color schemes, flat shapes, CSS render palette override |
| `ui/DateFormatting.kt`, `TextEditorComponents.kt` | `Utilities/NoteEditorSupport.swift` | Complete | Date formatting, note timestamps, history trim/memory limit, styled range edit tracking, search matches, PDF extracted HTML builder |
| `ui/AreadaApp.kt`, `MainActivity.kt` | `Sources/AreadaApp/AreadaApp.swift`, `AreadaRootView.swift` | Complete | App entry, orientation, keep-screen-on, exit prompt, error banner, loading overlay, zip picker, reading ruler overlay, folder/document importers |
| `ui/home/HomeScreen.kt`, `HomeSections.kt`, `HomeFilterPanel.kt`, `HomeTabRow.kt`, `SearchBar.kt`, `HomeActionSheets.kt`, `SwipeActionBox.kt`, `HomeEnums.kt`, `HomeFilters.kt` | `Sources/AreadaApp/Home/HomeScreen.swift`, `HomeComponents.swift` | Complete | Collection/Reading/Bookmarks tabs, search bar, sort & filter inline panels, folder picker, manage folders sheet, book info sheet, rename/delete/remove/action sheets, batch selection & batch action bar |
| `ui/reader/ReaderDialogs.kt`, `ReaderSettingsSheet.kt`, `SettingsComponents.kt`, `ReaderSharedComponents.kt`, `ReaderTopBar.kt`, `ReaderFooter.kt`, `ReaderTocSheet.kt`, `DirectionalButtons.kt`, `ReaderComfortOverlay.kt`, `ReaderOverlays.kt` | `Sources/AreadaApp/Reader/ReaderComponents.swift`, `Settings/ReaderSettingsSheet.swift` | Complete | All dialogs, settings sheet with sliders/segmented grids/collapsible sections/toggles, reader top bar & scrubber footer, TOC overlay, chapter search overlay, directional buttons with all 6 layouts, reading ruler overlay, scroll thumb |
| `ui/reader/EpubReaderScreen.kt`, `EpubWebView.kt`, `EpubWebViewUtils.kt`, `Fb2ReaderScreen.kt`, `MarkdownReaderScreen.kt`, `PdfReaderScreen.kt`, `PdfExtractedTextContent.kt`, `PdfZoomablePage.kt`, `TextReaderScreen.kt` | `Sources/AreadaApp/Reader/EpubReaderScreen.swift`, `Fb2ReaderScreen.swift`, `MarkdownReaderScreen.swift`, `PdfReaderScreen.swift`, `TextReaderScreen.swift`, `ReaderWebView.swift` | Complete | All five reader screens with WKWebView JS bridge, scroll restoration, search highlighting, note popups, external link confirmation, immersive chrome, zoom/pan PDF viewer, extracted text reflow, and full sectioned note editor |

## 6. Upstream Unit Test Mapping

| Upstream Kotlin Test File | iOS Swift Test File | Status |
| --- | --- | --- |
| `BookNotesTest.kt` | `Tests/AreadaTests/ModelsCoreTests.swift` | Ported + extended |
| `BookStatusTest.kt` | `Tests/AreadaTests/ModelsCoreTests.swift` | Ported + extended |
| `DocumentResolverTest.kt` | `Tests/AreadaTests/ModelsCoreTests.swift` | Ported + extended |
| `LibraryStateHelpersTest.kt` | `Tests/AreadaTests/ModelsCoreTests.swift` | Ported + extended |
| `ListOrderHelpersTest.kt` | `Tests/AreadaTests/ModelsCoreTests.swift` | Ported + extended |
| `NaturalSortTest.kt` | `Tests/AreadaTests/ModelsCoreTests.swift` | Ported + extended |
| `NoteSectionsTest.kt` | `Tests/AreadaTests/ModelsCoreTests.swift` | Ported + extended |
| `ReaderPreferencesTest.kt` | `Tests/AreadaTests/ModelsCoreTests.swift` | Ported + extended |
| `ReadingBookmarkTest.kt` | `Tests/AreadaTests/ModelsCoreTests.swift` | Ported + extended |
| `TextEncodingTest.kt` | `Tests/AreadaTests/ModelsCoreTests.swift` | Ported + extended |
| `ZipBookContainerTest.kt` | `Tests/AreadaTests/ModelsCoreTests.swift` | Ported + extended |
| `LocalTextExtractorTest.kt` | `Tests/AreadaTests/ParsersAndEnginesTests.swift` | Ported + extended |
| `HomeTabStateTest.kt` | `Tests/AreadaTests/ModelsCoreTests.swift` | Ported + extended |
| `PdfReaderStateTest.kt` | `Tests/AreadaTests/ModelsCoreTests.swift` | Ported + extended |

Additional iOS test coverage includes Markdown/FB2/EPUB/PDF engine tests, archive/compression tests, persistence round-trip tests, ViewModel integration tests, and XCUITest end-to-end tests.
