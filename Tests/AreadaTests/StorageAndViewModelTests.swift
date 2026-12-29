// SPDX-License-Identifier: AGPL-3.0-only
import XCTest
@testable import AreadaCore

final class StorageAndViewModelTests: XCTestCase {

    // MARK: - ReaderStateStore Persistence Round-Trips

    func testPreferencesStateStoreRoundTripAndLegacyMigration() {
        let store = ReaderStateStore.makeEphemeralStore(identifier: UUID().uuidString)
        let custom = ReaderPreferences(
            themeMode: .sepia,
            fontChoice: .mono,
            languageMode: .spanish,
            orientationMode: .landscape,
            navigationMode: .buttons,
            fontSizeSp: 26,
            lineSpacing: 2.0,
            keepScreenOn: true,
            volumeButtonsTurnPages: true,
            invertVolumeButtons: true,
            readingRuler: true,
            readingRulerPosition: 0.35,
            showGuideIcon: false,
            openPreviousChapterAtEnd: true,
            vibrateOnPageTurn: true,
            invertScrolling: false,
            buttonLayout: .pageFirst
        )
        store.savePreferences(custom)
        let loaded = store.loadPreferences()
        XCTAssertEqual(loaded, custom)

        // Verify legacy readingRulerStrength migration
        let legacySuite = "areada_legacy_\(UUID().uuidString)"
        let legacyDefaults = UserDefaults(suiteName: legacySuite)!
        legacyDefaults.set(#"{"themeMode":"SEPIA","readingRulerStrength":0.45}"#, forKey: "reader_preferences")
        let legacyStore = ReaderStateStore(userDefaults: legacyDefaults)
        let migrated = legacyStore.loadPreferences()
        XCTAssertEqual(migrated.themeMode, .sepia)
        XCTAssertTrue(migrated.readingRuler)
        XCTAssertEqual(migrated.readingRulerPosition, 0.45, accuracy: 0.001)
    }

    func testAllStateStoreCollectionsRoundTrip() {
        let store = ReaderStateStore.makeEphemeralStore(identifier: UUID().uuidString)

        let roots = [
            LibraryRoot(treeUriString: "file:///Books/One", name: "One"),
            LibraryRoot(treeUriString: "file:///Books/Two", name: "Two")
        ]
        store.saveLibraryRoots(roots)
        XCTAssertEqual(store.loadLibraryRoots(), roots)

        store.saveLibrarySortMode(.dateAddedDesc)
        XCTAssertEqual(store.loadLibrarySortMode(), .dateAddedDesc)
        store.saveLibraryFileFilter(.pdf)
        XCTAssertEqual(store.loadLibraryFileFilter(), .pdf)
        store.saveHomeTabName("Bookmarks")
        XCTAssertEqual(store.loadHomeTabName(), "Bookmarks")

        store.savePinnedLibraryItemIds(["b", "a"])
        XCTAssertEqual(store.loadPinnedLibraryItemIds(), ["a", "b"])

        store.saveLibraryAddedAt(["id1": 1000, "id2": 2000])
        XCTAssertEqual(store.loadLibraryAddedAt(), ["id1": 1000, "id2": 2000])

        let statuses: [String: BookStatus] = ["u1": .reading, "u2": .finished]
        store.saveBookStatuses(statuses)
        XCTAssertEqual(store.loadBookStatuses(), statuses)

        let noteIds: Set<String> = ["file:///n1.txt", "file:///n2.txt"]
        store.saveNoteDocumentIds(noteIds)
        XCTAssertEqual(store.loadNoteDocumentIds(), noteIds)

        let links = [
            "file:///b.epub": BookNoteLink(
                bookUriString: "file:///b.epub",
                noteUriString: "file:///b Note.txt",
                noteTitle: "b Note"
            )
        ]
        store.saveBookNoteLinks(links)
        XCTAssertEqual(store.loadBookNoteLinks(), links)

        store.saveLastNoteSections(["file:///n.txt": "Skills"])
        XCTAssertEqual(store.loadLastNoteSections(), ["file:///n.txt": "Skills"])

        let progress: [String: ReadingProgress] = [
            "file:///a.epub": ReadingProgress(
                uriString: "file:///a.epub",
                type: .epub,
                epubChapterIndex: 3,
                epubChapterCount: 12,
                epubScrollFraction: 0.6,
                updatedAt: 500
            ),
            "file:///a.pdf": ReadingProgress(
                uriString: "file:///a.pdf",
                type: .pdf,
                pdfPageIndex: 2,
                pdfPageCount: 20,
                pdfZoomScale: 2.2,
                pdfExtractedTextEnabled: true,
                pdfExtractedTextPageIndex: 4,
                pdfExtractedTextScrollMode: true,
                updatedAt: 900
            )
        ]
        store.saveProgress(progress)
        let loadedProgress = store.loadProgress()
        XCTAssertEqual(loadedProgress.count, 2)
        XCTAssertEqual(loadedProgress["file:///a.epub"]?.epubChapterIndex, 3)
        XCTAssertEqual(loadedProgress["file:///a.pdf"]?.pdfZoomScale ?? 0, 2.2, accuracy: 0.001)
        XCTAssertTrue(loadedProgress["file:///a.pdf"]?.pdfExtractedTextEnabled ?? false)

        let bookmarks = [
            ReadingBookmark(
                id: "epub|file:///a.epub|3|12",
                uriString: "file:///a.epub",
                title: "A",
                type: .epub,
                positionLabel: "Section 4 of 12",
                customName: "Favorite",
                epubChapterIndex: 3,
                epubChapterCount: 12,
                epubChapterTitle: "Chapter 4",
                epubScrollFraction: 0.6,
                createdAt: 100,
                updatedAt: 200
            )
        ]
        store.saveBookmarks(bookmarks)
        let loadedBookmarks = store.loadBookmarks()
        XCTAssertEqual(loadedBookmarks.count, 1)
        XCTAssertEqual(loadedBookmarks[0].customName, "Favorite")
        XCTAssertEqual(loadedBookmarks[0].positionLabel, "Section 4 of 12")

        let recents = [
            RecentDocument(uriString: "file:///a.epub", title: "A", type: .epub, lastOpenedAt: 777)
        ]
        store.saveRecents(recents)
        XCTAssertEqual(store.loadRecents(), recents)
    }

    // MARK: - NoteEditorSupport

    func testTimestampRecognitionAndEditRangeTracking() {
        let sample = "2026-04-15 | 09:30 AM : First note\nPlain line"
        let ranges = findRecognizableTimestampRanges(in: sample)
        XCTAssertEqual(ranges.count, 1)
        XCTAssertEqual(ranges[0].start, 0)
        XCTAssertGreaterThan(ranges[0].end, 20)

        var active = normalizeNoteStyledRanges(ranges, textLength: sample.count)
        let edited = "Prefix " + sample
        updateTimestampRangesAfterEdit(activeRanges: &active, oldText: sample, newText: edited)
        XCTAssertEqual(active.count, 1)
        XCTAssertEqual(active[0].start, 7)

        let matches = findTextMatches(text: "Read READ read", query: "read")
        XCTAssertEqual(matches.count, 3)
    }

    func testTrimNoteHistoriesEnforcesDepthLimit() {
        var undo: [NoteHistoryEntry] = []
        var redo: [NoteHistoryEntry] = []
        for i in 0..<30 {
            undo.append(
                NoteHistoryEntry(
                    text: "snapshot \(i)",
                    selectionStart: 0,
                    selectionEnd: 0,
                    timestampRanges: [],
                    order: Int64(i)
                )
            )
        }
        trimNoteHistories(undoHistory: &undo, redoHistory: &redo)
        XCTAssertEqual(undo.count, NoteHistoryMaxDepth)
        XCTAssertEqual(undo.first?.text, "snapshot 10")
    }

    // MARK: - Cache Manager

    func testCacheManagerRespectsProtectedRootsAndStableHash() {
        XCTAssertEqual(archiveStableFileName("abc"), archiveStableFileName("abc"))
        XCTAssertNotEqual(archiveStableFileName("abc"), archiveStableFileName("xyz"))

        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("areada_cache_\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let protectedDir = tmp.appendingPathComponent("areada/epub/protected", isDirectory: true)
        try? FileManager.default.createDirectory(at: protectedDir, withIntermediateDirectories: true)
        let protectedFile = protectedDir.appendingPathComponent("book.epub")
        try? Data(repeating: 1, count: 1024).write(to: protectedFile)

        let manager = AreadaCacheManager()
        manager.cleanup(cacheDirectory: tmp, protectedRoots: [protectedDir])
        XCTAssertTrue(FileManager.default.fileExists(atPath: protectedFile.path))
    }

    // MARK: - ReaderViewModel Integration Tests

    @MainActor
    func testViewModelLibraryFlowSortFilterSearchAndNotes() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("areada_vm_\(UUID().uuidString)", isDirectory: true)
        let libDir = tmp.appendingPathComponent("Library", isDirectory: true)
        let cacheDir = tmp.appendingPathComponent("Cache", isDirectory: true)
        try FileManager.default.createDirectory(at: libDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        // Seed files
        try "Hello searchable note content".write(
            to: libDir.appendingPathComponent("Note One.txt"),
            atomically: true,
            encoding: .utf8
        )
        try "# Markdown Doc\n\nSome body".write(
            to: libDir.appendingPathComponent("Doc.md"),
            atomically: true,
            encoding: .utf8
        )
        let fb2XML = """
        <FictionBook><description><title-info><book-title>FB2 Tale</book-title></title-info></description>
        <body><section><title><p>Sec 1</p></title><p>Hello FB2</p></section></body></FictionBook>
        """
        try fb2XML.write(
            to: libDir.appendingPathComponent("Tale.fb2"),
            atomically: true,
            encoding: .utf8
        )
        let subDir = libDir.appendingPathComponent("Sub", isDirectory: true)
        try FileManager.default.createDirectory(at: subDir, withIntermediateDirectories: true)
        try "Inside subfolder".write(
            to: subDir.appendingPathComponent("Inner.txt"),
            atomically: true,
            encoding: .utf8
        )

        let store = ReaderStateStore.makeEphemeralStore(identifier: UUID().uuidString)
        let vm = ReaderViewModel(store: store, cacheDirectory: cacheDir)
        vm.initialize()
        XCTAssertTrue(vm.state.libraryRoots.isEmpty)

        vm.addLibraryRoot(folderURL: libDir)
        XCTAssertEqual(vm.state.libraryRoots.count, 1)
        XCTAssertEqual(vm.state.currentBooks.count, 3)
        XCTAssertEqual(vm.state.currentFolders.count, 1)
        XCTAssertEqual(vm.state.currentFolders[0].name, "Sub")

        // Search inside notes
        vm.updateSearchQuery("searchable")
        // Allow debounce
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        XCTAssertTrue(vm.state.searchResults.contains(where: { $0.title == "Note One" }))
        vm.updateSearchQuery("")
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        XCTAssertTrue(vm.state.searchResults.isEmpty)

        // Filter to TXT
        vm.updateLibraryFileFilter(.txt)
        XCTAssertEqual(vm.state.libraryFileFilter, .txt)
        vm.updateLibraryFileFilter(.all)

        // Sort mode
        vm.updateLibrarySortMode(.nameDesc)
        XCTAssertEqual(vm.state.librarySortMode, .nameDesc)
        vm.updateLibrarySortMode(.nameAsc)

        // Pin a book
        let firstBook = vm.state.currentBooks[0]
        vm.togglePinBook(firstBook)
        XCTAssertTrue(vm.state.pinnedLibraryItemIds.contains(firstBook.id))
        vm.togglePinBook(firstBook)
        XCTAssertFalse(vm.state.pinnedLibraryItemIds.contains(firstBook.id))

        // Open FB2 book & navigate chapters
        guard let fb2Book = vm.state.currentBooks.first(where: { $0.type == .fb2 }) else {
            XCTFail("Expected FB2 book")
            return
        }
        vm.openLibraryBook(fb2Book)
        if case .fb2(let doc, let parsed, _, _) = vm.state.currentScreen {
            XCTAssertEqual(parsed.chapters.count, 1)
            vm.toggleEpubBookmark(
                document: doc,
                chapterIndex: 0,
                chapterCount: 1,
                scrollFraction: 0.5,
                chapterTitle: "Sec 1"
            )
            XCTAssertEqual(vm.state.bookmarks.count, 1)
        } else {
            XCTFail("Expected FB2 reader screen")
        }

        // Create book note from FB2 reader, then close back to FB2
        if case .fb2(let doc, _, _, _) = vm.state.currentScreen {
            vm.openBookNote(document: doc)
            if case .text(_, _, _, let delOnDiscard, _, let sectioned, _) = vm.state.currentScreen {
                XCTAssertFalse(delOnDiscard)
                XCTAssertTrue(sectioned)
            } else {
                XCTFail("Expected sectioned text note")
            }
            vm.closeReader()
            if case .fb2 = vm.state.currentScreen {
                // Returned to reader as expected
            } else {
                XCTFail("Expected return to FB2 screen")
            }
        }

        // Close reader -> Home
        vm.closeReader()
        XCTAssertEqual(vm.state.currentScreen, .home)

        // Create new text note and persist text
        let booksBefore = vm.state.currentBooks.count
        vm.createTextNote()
        XCTAssertEqual(vm.state.currentBooks.count, booksBefore + 1)
        if case .text(let noteDoc, _, _, let deleteOnDiscard, _, let sectioned, _) = vm.state.currentScreen {
            XCTAssertTrue(deleteOnDiscard)
            XCTAssertTrue(sectioned)
            let content = "# First\n\nHello world"
            vm.saveTextDocument(document: noteDoc, text: content)
            XCTAssertEqual(store.loadNoteDocumentIds().contains(noteDoc.uriString), true)
            vm.closeReader()
        } else {
            XCTFail("Expected new text note screen")
        }

        // Navigate into subfolder and back
        vm.openLibraryFolder("Sub")
        XCTAssertEqual(vm.state.currentRelativePath, "Sub")
        XCTAssertTrue(vm.goBackInLibrary())
        XCTAssertEqual(vm.state.currentRelativePath, "")

        // Update preferences
        var prefs = vm.state.preferences
        prefs.themeMode = .dark
        vm.updatePreferences(prefs)
        XCTAssertEqual(vm.state.preferences.themeMode, .dark)
        XCTAssertEqual(store.loadPreferences().themeMode, .dark)
    }
}
