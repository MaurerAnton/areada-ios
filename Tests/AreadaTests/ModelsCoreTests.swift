// SPDX-License-Identifier: AGPL-3.0-only
import XCTest
@testable import AreadaCore

final class ModelsCoreTests: XCTestCase {

    // MARK: - BookNotesTest

    func testDetectsExistingBookNoteByStableBookUri() {
        let links = [
            "book://one": BookNoteLink(
                bookUriString: "book://one",
                noteUriString: "note://one",
                noteTitle: "Book Note"
            )
        ]

        XCTAssertTrue(hasBookNote(bookUriString: "book://one", linksByBookUri: links))
        XCTAssertFalse(hasBookNote(bookUriString: "book://two", linksByBookUri: links))
        XCTAssertFalse(hasBookNote(bookUriString: "", linksByBookUri: links))
    }

    func testHasBookNoteRejectsBlankNoteUri() {
        let links = [
            "book://one": BookNoteLink(
                bookUriString: "book://one",
                noteUriString: "   ",
                noteTitle: "Book Note"
            )
        ]
        XCTAssertFalse(hasBookNote(bookUriString: "book://one", linksByBookUri: links))
    }

    // MARK: - BookStatusTest

    func testStatusRestoresFromPersistedName() {
        XCTAssertEqual(bookStatusFromName("Unread"), .unread)
        XCTAssertEqual(bookStatusFromName("Reading"), .reading)
        XCTAssertEqual(bookStatusFromName("Finished"), .finished)
        XCTAssertNil(bookStatusFromName("Done"))
        XCTAssertNil(bookStatusFromName(nil))
    }

    func testEffectiveStatusUsesSavedStatusBeforeProgressInference() {
        let progress = ReadingProgress(uriString: "book", type: .epub)

        XCTAssertEqual(effectiveBookStatus(savedStatus: nil, progress: nil), .unread)
        XCTAssertEqual(effectiveBookStatus(savedStatus: nil, progress: progress), .reading)
        XCTAssertEqual(effectiveBookStatus(savedStatus: .finished, progress: progress), .finished)
    }

    func testReadingProgressPercentClampsByDocumentType() {
        XCTAssertEqual(
            readingProgressPercent(
                ReadingProgress(
                    uriString: "epub",
                    type: .epub,
                    epubChapterIndex: 4,
                    epubChapterCount: 10,
                    epubScrollFraction: 0.5
                )
            ),
            45
        )
        XCTAssertEqual(
            readingProgressPercent(
                ReadingProgress(
                    uriString: "pdf",
                    type: .pdf,
                    pdfPageIndex: 4,
                    pdfPageCount: 10
                )
            ),
            50
        )
        XCTAssertEqual(
            readingProgressPercent(
                ReadingProgress(
                    uriString: "fb2",
                    type: .fb2,
                    txtScrollFraction: 0.75
                )
            ),
            75
        )
        XCTAssertNil(readingProgressPercent(nil))
        XCTAssertNil(readingProgressPercent(ReadingProgress(uriString: "z", type: .zip)))
        XCTAssertNil(readingProgressPercent(ReadingProgress(uriString: "a", type: .archive)))
        XCTAssertNil(readingProgressPercent(ReadingProgress(uriString: "e", type: .epub, epubChapterCount: 0)))
    }

    // MARK: - DocumentResolverTest

    func testDetectsSupportedTypesFromExtensions() {
        XCTAssertEqual(DocumentResolver.detectSupportedType(mimeType: nil, name: "Book.EPUB"), .epub)
        XCTAssertEqual(DocumentResolver.detectSupportedType(mimeType: nil, name: "Manual.pdf"), .pdf)
        XCTAssertEqual(DocumentResolver.detectSupportedType(mimeType: nil, name: "Note.txt"), .txt)
        XCTAssertEqual(DocumentResolver.detectSupportedType(mimeType: nil, name: "Novel.fb2"), .fb2)
        XCTAssertEqual(DocumentResolver.detectSupportedType(mimeType: nil, name: "Novel.fb2.zip"), .fb2)
        XCTAssertEqual(DocumentResolver.detectSupportedType(mimeType: nil, name: "Novel.fbz"), .fb2)
        XCTAssertEqual(DocumentResolver.detectSupportedType(mimeType: "application/octet-stream", name: "Novel.fbz"), .fb2)
        XCTAssertEqual(DocumentResolver.detectSupportedType(mimeType: nil, name: "archive.zip"), .zip)
        XCTAssertEqual(DocumentResolver.detectSupportedType(mimeType: nil, name: "README.md"), .markdown)
        XCTAssertEqual(DocumentResolver.detectSupportedType(mimeType: nil, name: "notes.markdown"), .markdown)
        XCTAssertEqual(DocumentResolver.detectSupportedType(mimeType: nil, name: "pack.tar.gz"), .archive)
        XCTAssertEqual(DocumentResolver.detectSupportedType(mimeType: nil, name: "pack.7z"), .archive)
        XCTAssertNil(DocumentResolver.detectSupportedType(mimeType: nil, name: "photo.png"))
    }

    func testDetectsSupportedTypesFromMimeTypes() {
        XCTAssertEqual(DocumentResolver.detectSupportedType(mimeType: "application/epub+zip", name: "download"), .epub)
        XCTAssertEqual(DocumentResolver.detectSupportedType(mimeType: "application/pdf", name: "download"), .pdf)
        XCTAssertEqual(DocumentResolver.detectSupportedType(mimeType: "text/plain; charset=utf-8", name: "download"), .txt)
        XCTAssertEqual(DocumentResolver.detectSupportedType(mimeType: "application/fb2+xml", name: "download"), .fb2)
        XCTAssertEqual(DocumentResolver.detectSupportedType(mimeType: "application/x-fictionbook+xml", name: "download"), .fb2)
        XCTAssertEqual(DocumentResolver.detectSupportedType(mimeType: "application/zip", name: "download"), .zip)
        XCTAssertEqual(DocumentResolver.detectSupportedType(mimeType: "application/x-zip-compressed", name: "download"), .zip)
        XCTAssertEqual(DocumentResolver.detectSupportedType(mimeType: "text/markdown", name: "download"), .markdown)
        XCTAssertEqual(DocumentResolver.detectSupportedType(mimeType: "application/x-7z-compressed", name: "download"), .archive)
    }

    // MARK: - ListOrderHelpersTest

    func testMovesItemUpAndDownOnePosition() {
        let items = ["a", "b", "c"]
        XCTAssertEqual(moveListItem(items: items, index: 1, offset: -1), ["b", "a", "c"])
        XCTAssertEqual(moveListItem(items: items, index: 1, offset: 1), ["a", "c", "b"])
    }

    func testMoveClampsAtListEdges() {
        let items = ["a", "b", "c"]
        XCTAssertEqual(moveListItem(items: items, index: 0, offset: -1), items)
        XCTAssertEqual(moveListItem(items: items, index: 2, offset: 1), items)
        XCTAssertEqual(moveListItem(items: items, index: 9, offset: 1), items)
        XCTAssertEqual(moveListItem(items: ["single"], index: 0, offset: 1), ["single"])
    }

    // MARK: - NaturalSortTest

    func testSortsNumberRunsByNumericValue() {
        let names = ["Chapter 10", "Chapter 2", "Chapter 1"]
        let sorted = names.sorted { NaturalSort.compare($0, $1) < 0 }
        XCTAssertEqual(sorted, ["Chapter 1", "Chapter 2", "Chapter 10"])
    }

    func testComparesCaseInsensitively() {
        XCTAssertEqual(NaturalSort.compare("File 7", "file 7"), 0)
    }

    func testShorterEquivalentNumberRunSortsFirst() {
        XCTAssertLessThan(NaturalSort.compare("File 2", "File 02"), 0)
        XCTAssertGreaterThan(NaturalSort.compare("File 02", "File 2"), 0)
    }

    // MARK: - NoteSectionsTest

    func testPlainNoteBecomesSingleNoteSectionWithoutRewritingText() {
        let parsed = parseNoteSections("First line\nSecond line")
        XCTAssertFalse(parsed.hasExplicitSections)
        XCTAssertEqual(parsed.sections, [NoteSection(title: "Note", content: "First line\nSecond line")])
    }

    func testHeadingBasedNoteParsesSectionsAndPreservesContent() {
        let parsed = parseNoteSections(
            """
            # Description

            Text for description.

            # Skills

            Kotlin
            Compose
            """
        )
        XCTAssertTrue(parsed.hasExplicitSections)
        XCTAssertEqual(parsed.sections[0].title, "Description")
        XCTAssertEqual(parsed.sections[0].content, "Text for description.")
        XCTAssertEqual(parsed.sections[1].title, "Skills")
        XCTAssertEqual(parsed.sections[1].content, "Kotlin\nCompose")
    }

    func testDuplicateAndBlankHeadingNamesAreMadeSafe() {
        let parsed = parseNoteSections(
            """
            #
            First
            # Skills
            Second
            # Skills
            Third
            """
        )
        XCTAssertEqual(parsed.sections.map(\.title), ["Section", "Skills", "Skills 2"])
    }

    func testSerializerWritesReadableTxtHeadings() {
        let serialized = serializeNoteSections([
            NoteSection(title: "Description", content: "Text for description."),
            NoteSection(title: "Skills", content: "Kotlin\nCompose")
        ])
        XCTAssertEqual(
            serialized,
            """
            # Description

            Text for description.

            # Skills

            Kotlin
            Compose
            """
        )
    }

    func testAddAndRenamePreserveExistingSectionContent() {
        let sections = [
            NoteSection(title: "Description", content: "Keep me"),
            NoteSection(title: "Skills", content: "Kotlin")
        ]
        let added = addNoteSection(sections)
        let renamed = renameNoteSection(added, index: 1, requestedTitle: "Description")
        XCTAssertEqual(renamed[0].content, "Keep me")
        XCTAssertEqual(renamed[1].title, "Description 2")
        XCTAssertEqual(renamed[1].content, "Kotlin")
        XCTAssertEqual(renamed[2].title, "New section")
    }

    func testResolvesLastOpenedSectionByTitleAndFallsBackSafely() {
        let sections = [
            NoteSection(title: "Description", content: "A"),
            NoteSection(title: "Skills", content: "B")
        ]
        XCTAssertEqual(resolveNoteSectionIndex(sections, savedTitle: "Skills"), 1)
        XCTAssertEqual(resolveNoteSectionIndex(sections, savedTitle: "Missing"), 0)
        XCTAssertEqual(resolveNoteSectionIndex(sections, savedTitle: ""), 0)
        XCTAssertEqual(resolveNoteSectionIndex([], savedTitle: "Skills"), 0)
    }

    func testMoveNoteSectionUpAndDown() {
        let sections = [
            NoteSection(title: "A", content: "1"),
            NoteSection(title: "B", content: "2"),
            NoteSection(title: "C", content: "3")
        ]
        XCTAssertEqual(moveNoteSectionDown(sections, index: 0).map(\.title), ["B", "A", "C"])
        XCTAssertEqual(moveNoteSectionUp(sections, index: 1).map(\.title), ["B", "A", "C"])
        XCTAssertEqual(moveNoteSectionUp(sections, index: 0).map(\.title), ["A", "B", "C"])
        XCTAssertEqual(moveNoteSectionDown(sections, index: 2).map(\.title), ["A", "B", "C"])
    }

    // MARK: - ReaderPreferencesTest

    func testOrientationModeDefaultsAndRestores() {
        XCTAssertEqual(ReaderPreferences().orientationMode, .followSystem)
        XCTAssertEqual(readerOrientationModeFromName("Portrait"), .portrait)
        XCTAssertEqual(readerOrientationModeFromName("Landscape"), .landscape)
        XCTAssertEqual(readerOrientationModeFromName("FollowSystem"), .followSystem)
        XCTAssertEqual(readerOrientationModeFromName(""), .followSystem)
        XCTAssertEqual(readerOrientationModeFromName("SomethingElse"), .followSystem)
    }

    func testLanguageModeDefaultsAndRestores() {
        XCTAssertEqual(ReaderPreferences().languageMode, .system)
        XCTAssertEqual(readerLanguageModeFromName("System"), .system)
        XCTAssertEqual(readerLanguageModeFromName("English"), .english)
        XCTAssertEqual(readerLanguageModeFromName("Russian"), .russian)
        XCTAssertEqual(readerLanguageModeFromName("Spanish"), .spanish)
        XCTAssertEqual(readerLanguageModeFromName("Nepali"), .nepali)
        XCTAssertEqual(readerLanguageModeFromName("PortugueseBrazil"), .portugueseBrazil)
        XCTAssertEqual(readerLanguageModeFromName("ChineseSimplified"), .chineseSimplified)
        XCTAssertEqual(readerLanguageModeFromName(""), .system)
        XCTAssertEqual(readerLanguageModeFromName("UnknownLanguage"), .system)
    }

    func testComfortPreferencesDefaultOff() {
        XCTAssertFalse(ReaderPreferences().readingRuler)
        XCTAssertEqual(ReaderPreferences().readingRulerPosition, ReaderRulerPositionDefault, accuracy: 0.0001)
    }

    func testSanitizePreferencesClampsDisplayValuesAndKeepsRulerValues() {
        let sanitized = sanitizeReaderPreferences(
            ReaderPreferences(
                fontSizeSp: 99,
                lineSpacing: 9,
                readingRuler: true,
                readingRulerPosition: 2
            )
        )
        XCTAssertEqual(sanitized.fontSizeSp, 40)
        XCTAssertEqual(sanitized.lineSpacing, 2.4, accuracy: 0.0001)
        XCTAssertTrue(sanitized.readingRuler)
        XCTAssertEqual(sanitized.readingRulerPosition, ReaderRulerPositionMax, accuracy: 0.0001)
    }

    func testReadingRulerPositionSnapsToFivePercentSteps() {
        XCTAssertEqual(sanitizeReadingRulerPosition(-1), ReaderRulerPositionMin, accuracy: 0.0001)
        XCTAssertEqual(sanitizeReadingRulerPosition(0.33), 0.35, accuracy: 0.0001)
        XCTAssertEqual(sanitizeReadingRulerPosition(1), ReaderRulerPositionMax, accuracy: 0.0001)
        XCTAssertEqual(readingRulerPositionLabel(0.52), "50%")
    }

    // MARK: - ReadingBookmarkTest

    func testBookmarkIdClampingAndBucketing() {
        XCTAssertEqual(epubBookmarkId(uriString: "content://book", chapterIndex: -3, scrollFraction: 0.24), "epub|content://book|0|5")
        XCTAssertEqual(pdfBookmarkId(uriString: "content://book", pageIndex: -9), "pdf|content://book|0")
        XCTAssertEqual(txtBookmarkId(uriString: "content://note", scrollFraction: -1), "txt|content://note|0")
        XCTAssertEqual(txtBookmarkId(uriString: "content://note", scrollFraction: 2), "txt|content://note|20")
    }

    func testBookmarkCreationAndToggle() {
        let doc = ReaderDocument(uriString: "file:///a.epub", title: "Story", type: .epub)
        let bm = ReadingBookmarkActions.createEpubBookmark(
            document: doc,
            chapterIndex: 2,
            chapterCount: 10,
            scrollFraction: 0.5,
            chapterTitle: "Chapter Three",
            timestamp: 1000
        )
        XCTAssertEqual(bm.positionLabel, "Section 3 of 10")
        XCTAssertEqual(bm.epubChapterTitle, "Chapter Three")

        let added = ReadingBookmarkActions.toggled(bookmarks: [], bookmark: bm)
        XCTAssertEqual(added.count, 1)
        let removed = ReadingBookmarkActions.toggled(bookmarks: added, bookmark: bm)
        XCTAssertTrue(removed.isEmpty)
    }

    // MARK: - TextEncodingTest

    func testDecodesUtf8WithBom() {
        var bytes: [UInt8] = [0xEF, 0xBB, 0xBF]
        bytes.append(contentsOf: Array("Hello".utf8))
        XCTAssertEqual(decodeLocalText(Data(bytes)), "Hello")
    }

    func testDecodesUtf16LittleEndianWithBom() {
        var bytes: [UInt8] = [0xFF, 0xFE]
        for unit in "Hello".utf16 {
            bytes.append(UInt8(unit & 0xFF))
            bytes.append(UInt8((unit >> 8) & 0xFF))
        }
        XCTAssertEqual(decodeLocalText(Data(bytes)), "Hello")
    }

    func testFallsBackForSimpleLatin1Text() {
        let bytes: [UInt8] = [0x43, 0x61, 0x66, 0xE9]
        XCTAssertEqual(decodeLocalText(Data(bytes)), "Café")
    }

    // MARK: - ZipBookContainerTest

    func testDetectsSupportedInnerBookTypes() {
        XCTAssertEqual(supportedZipEntryType("Books/Story.epub"), .epub)
        XCTAssertEqual(supportedZipEntryType("Manual.PDF"), .pdf)
        XCTAssertEqual(supportedZipEntryType("notes.txt"), .txt)
        XCTAssertEqual(supportedZipEntryType("fiction/book.fb2"), .fb2)
        XCTAssertNil(supportedZipEntryType("nested/book.fb2.zip"))
        XCTAssertNil(supportedZipEntryType("image.png"))
    }

    func testRejectsUnsafeOrJunkZipEntryNames() {
        XCTAssertEqual(safeZipEntryName("Folder\\Book.epub"), "Folder/Book.epub")
        XCTAssertNil(safeZipEntryName("../Book.epub"))
        XCTAssertNil(safeZipEntryName("/Book.epub"))
        XCTAssertNil(safeZipEntryName("__MACOSX/Book.epub"))
        XCTAssertNil(safeZipEntryName("Folder/.DS_Store"))
        XCTAssertNil(safeZipEntryName("Thumbs.db"))
    }

    func testBuildsStableZipEntryUriKeys() {
        let archiveUri = "content://library/archive.zip"
        let entryName = "Folder/Book.epub"
        let uriString = zipBookUriString(archiveUriString: archiveUri, entryName: entryName)
        let parsed = parseZipBookUriString(uriString)
        XCTAssertEqual(parsed?.archiveUriString, archiveUri)
        XCTAssertEqual(parsed?.entryName, entryName)

        let archUri = archiveBookUriString(archiveUriString: archiveUri, entryName: "Folder/Book.pdf")
        let parsedArch = parseArchiveBookUriString(archUri)
        XCTAssertEqual(parsedArch?.archiveUriString, archiveUri)
        XCTAssertEqual(parsedArch?.entryName, "Folder/Book.pdf")
    }

    // MARK: - HomeTabStateTest & PdfReaderStateTest

    func testHomeTabFromNameRestoresValidPersistedTabAndFallback() {
        XCTAssertEqual(homeTabFromName("Reading"), .reading)
        XCTAssertEqual(homeTabFromName("Bookmarks"), .bookmarks)
        XCTAssertEqual(homeTabFromName(""), .collection)
        XCTAssertEqual(homeTabFromName("Missing"), .collection)
    }

    func testPdfRenderScaleBuckets() {
        XCTAssertEqual(pdfRenderScaleForZoom(1.15), 1.0, accuracy: 0.0001)
        XCTAssertEqual(pdfRenderScaleForZoom(1.16), 1.5, accuracy: 0.0001)
        XCTAssertEqual(pdfRenderScaleForZoom(2.5), 2.0, accuracy: 0.0001)
        XCTAssertEqual(pdfRenderScaleForZoom(2.51), 3.0, accuracy: 0.0001)
        XCTAssertEqual(pdfRenderScaleBucket(1.0), 100)
        XCTAssertEqual(pdfRenderScaleBucket(1.5), 150)
        XCTAssertEqual(pdfRenderScaleBucket(3.0), 300)
    }

    // MARK: - LibraryStateHelpersTest

    func testSortsPinnedBooksBeforeNaturalNameOrder() {
        let books = [
            makeBook(id: "1", title: "Volume 10"),
            makeBook(id: "2", title: "Volume 2", pinned: true),
            makeBook(id: "3", title: "Volume 1")
        ]
        let sorted = sortLibraryBooks(books, sortMode: .nameAsc)
        XCTAssertEqual(sorted.map(\.title), ["Volume 2", "Volume 1", "Volume 10"])
    }

    func testSortsFoldersByNewestAddedWithPinnedFirst() {
        let folders = [
            makeFolder(id: "old", name: "Old", addedAt: 1),
            makeFolder(id: "new", name: "New", addedAt: 3),
            makeFolder(id: "pinned", name: "Pinned", addedAt: 2, pinned: true)
        ]
        let sorted = sortLibraryFolders(folders, sortMode: .dateAddedDesc)
        XCTAssertEqual(sorted.map(\.name), ["Pinned", "New", "Old"])
    }

    func testSortsBooksByRecentlyOpenedProgressAndFileType() {
        let books = [
            makeBook(id: "epub", title: "Alpha", type: .epub),
            makeBook(id: "pdf", title: "Beta", type: .pdf),
            makeBook(id: "txt", title: "Gamma", type: .txt)
        ]
        let recents = [
            RecentDocument(uriString: "content://book/pdf", title: "Beta", type: .pdf, lastOpenedAt: 30),
            RecentDocument(uriString: "content://book/epub", title: "Alpha", type: .epub, lastOpenedAt: 10)
        ]
        let progress = [
            "content://book/epub": ReadingProgress(uriString: "content://book/epub", type: .epub, epubChapterIndex: 1, epubChapterCount: 2),
            "content://book/pdf": ReadingProgress(uriString: "content://book/pdf", type: .pdf, pdfPageIndex: 0, pdfPageCount: 10)
        ]

        XCTAssertEqual(
            sortLibraryBooks(books, sortMode: .recentlyOpened, recents: recents).map(\.title),
            ["Beta", "Alpha", "Gamma"]
        )
        XCTAssertEqual(
            sortLibraryBooks(books, sortMode: .readingProgress, progressByUri: progress).map(\.title),
            ["Alpha", "Beta", "Gamma"]
        )
        XCTAssertEqual(
            sortLibraryBooks(Array(books.reversed()), sortMode: .fileType).map(\.title),
            ["Alpha", "Beta", "Gamma"]
        )
    }

    func testMapsDocumentTypesToAncestorFolders() {
        let root = LibraryRoot(treeUriString: "content://root", name: "Root")
        let index = [
            makeBookIndex(root: root, relativePath: "Fiction/Series/Book.pdf", type: .pdf),
            makeBookIndex(root: root, relativePath: "Fiction/Story.epub", type: .epub),
            makeFolderIndex(root: root, relativePath: "Fiction")
        ]
        let typesByFolder = folderDocumentTypesById(index)
        XCTAssertEqual(typesByFolder[libraryFolderId(root: root, relativePath: "Fiction")], [.pdf, .epub])
        XCTAssertEqual(typesByFolder[libraryFolderId(root: root, relativePath: "Fiction/Series")], [.pdf])
        XCTAssertFalse(typesByFolder.keys.contains(libraryFolderId(root: root, relativePath: "")))
    }

    func testDetectsCompletedProgressOnlyForFinalEpubAndPdfPositions() {
        XCTAssertTrue(isReadingProgressCompleted(
            ReadingProgress(uriString: "epub", type: .epub, epubChapterIndex: 4, epubChapterCount: 5, epubScrollFraction: 0.98)
        ))
        XCTAssertTrue(isReadingProgressCompleted(
            ReadingProgress(uriString: "pdf", type: .pdf, pdfPageIndex: 2, pdfPageCount: 3)
        ))
        XCTAssertFalse(isReadingProgressCompleted(
            ReadingProgress(uriString: "txt", type: .txt, txtScrollFraction: 1.0)
        ))
    }

    func testCreatesRootPickerEntriesFromLibraryRoots() {
        let entries = rootPickerEntries(roots: [
            LibraryRoot(treeUriString: "content://one", name: "One"),
            LibraryRoot(treeUriString: "content://two", name: "Two")
        ])
        XCTAssertEqual(entries.map(\.name), ["One", "Two"])
        XCTAssertEqual(entries.map(\.relativePath), ["", ""])
        XCTAssertEqual(entries.map(\.depth), [0, 0])
    }

    func testFileFiltersApplyToBooksFoldersAndSearch() {
        let root = LibraryRoot(treeUriString: "content://root", name: "Root")
        let books = [
            makeBook(id: "1", title: "A", type: .epub),
            makeBook(id: "2", title: "B", type: .pdf)
        ]
        XCTAssertEqual(filterBooksByLibraryFileFilter(books, filter: .pdf).map(\.title), ["B"])
        XCTAssertEqual(filterBooksByLibraryFileFilter(books, filter: .all).count, 2)

        let folder = makeFolder(id: libraryFolderId(root: root, relativePath: "Docs"), name: "Docs", addedAt: 1)
        let typesMap = [folder.id: Set([DocumentType.pdf])]
        XCTAssertEqual(filterFoldersByLibraryFileFilter([folder], filter: .pdf, folderDocumentTypesById: typesMap).count, 1)
        XCTAssertTrue(filterFoldersByLibraryFileFilter([folder], filter: .epub, folderDocumentTypesById: typesMap).isEmpty)
    }

    private func makeBook(
        id: String,
        title: String,
        type: DocumentType = .epub,
        addedAt: Int64 = 0,
        pinned: Bool = false
    ) -> LibraryBookEntry {
        LibraryBookEntry(
            id: id,
            uriString: "content://book/\(id)",
            fileName: "\(title).epub",
            title: title,
            type: type,
            addedAt: addedAt,
            pinned: pinned
        )
    }

    private func makeFolder(
        id: String,
        name: String,
        addedAt: Int64,
        pinned: Bool = false
    ) -> LibraryFolderEntry {
        LibraryFolderEntry(
            id: id,
            relativePath: name,
            name: name,
            addedAt: addedAt,
            pinned: pinned
        )
    }

    private func makeBookIndex(
        root: LibraryRoot,
        relativePath: String,
        type: DocumentType
    ) -> LibrarySearchIndexEntry {
        LibrarySearchIndexEntry(
            result: LibrarySearchResult(
                id: "content://\(relativePath)",
                rootUriString: root.treeUriString,
                rootName: root.name,
                relativePath: relativePath,
                title: relativePath.split(separator: "/").last.map(String.init) ?? relativePath,
                type: .book,
                documentType: type,
                uriString: "content://\(relativePath)"
            ),
            searchText: relativePath.lowercased()
        )
    }

    private func makeFolderIndex(
        root: LibraryRoot,
        relativePath: String
    ) -> LibrarySearchIndexEntry {
        LibrarySearchIndexEntry(
            result: LibrarySearchResult(
                id: libraryFolderId(root: root, relativePath: relativePath),
                rootUriString: root.treeUriString,
                rootName: root.name,
                relativePath: relativePath,
                title: relativePath.split(separator: "/").last.map(String.init) ?? relativePath,
                type: .folder
            ),
            searchText: relativePath.lowercased()
        )
    }
}
