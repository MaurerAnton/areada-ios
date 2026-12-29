// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

public struct LibraryScrollPosition: Equatable, Sendable {
    public var firstVisibleItemIndex: Int
    public var firstVisibleItemScrollOffset: Int

    public init(firstVisibleItemIndex: Int, firstVisibleItemScrollOffset: Int) {
        self.firstVisibleItemIndex = firstVisibleItemIndex
        self.firstVisibleItemScrollOffset = firstVisibleItemScrollOffset
    }
}

public enum HomeTab: String, CaseIterable, Sendable, Codable {
    case collection = "Collection"
    case reading = "Reading"
    case bookmarks = "Bookmarks"

    public var label: String {
        switch self {
        case .collection: return "Books"
        case .reading: return "Reading"
        case .bookmarks: return "Bookmarks"
        }
    }
}

public func homeTabFromName(_ name: String) -> HomeTab {
    HomeTab(rawValue: name) ?? .collection
}

public enum LibraryActionTarget: Equatable, Hashable, Sendable {
    case folder(LibraryFolderEntry)
    case book(LibraryBookEntry)

    public var displayName: String {
        switch self {
        case .folder(let folder): return folder.name
        case .book(let book): return book.title
        }
    }

    public var pinned: Bool {
        switch self {
        case .folder(let folder): return folder.pinned
        case .book(let book): return book.pinned
        }
    }
}

public enum ReaderScreen: Equatable, Sendable {
    case home
    case epub(document: ReaderDocument, book: EpubBook, initialChapterIndex: Int, initialScrollFraction: Float)
    case fb2(document: ReaderDocument, book: Fb2Book, initialChapterIndex: Int, initialScrollFraction: Float)
    case pdf(
        document: ReaderDocument,
        initialPageIndex: Int,
        initialZoomScale: Float,
        initialExtractedTextEnabled: Bool,
        initialExtractedTextPageIndex: Int,
        initialExtractedTextScrollMode: Bool
    )
    case text(
        document: ReaderDocument,
        initialText: String,
        initialScrollFraction: Float,
        deleteOnDiscard: Bool,
        editable: Bool,
        sectionedNote: Bool,
        initialNoteSectionTitle: String?
    )
    case markdown(document: ReaderDocument, book: MarkdownBook, initialChapterIndex: Int, initialScrollFraction: Float)

    public func withLatestProgress(_ progressByUri: [String: ReadingProgress]) -> ReaderScreen {
        switch self {
        case .home:
            return self
        case .epub(let document, let book, _, _):
            guard let progress = progressByUri[document.uriString] else { return self }
            let maxIndex = max(book.chapters.count - 1, 0)
            return .epub(
                document: document,
                book: book,
                initialChapterIndex: min(max(progress.epubChapterIndex, 0), maxIndex),
                initialScrollFraction: min(max(progress.epubScrollFraction, 0), 1)
            )
        case .fb2(let document, let book, _, _):
            guard let progress = progressByUri[document.uriString] else { return self }
            let maxIndex = max(book.chapters.count - 1, 0)
            return .fb2(
                document: document,
                book: book,
                initialChapterIndex: min(max(progress.epubChapterIndex, 0), maxIndex),
                initialScrollFraction: min(max(progress.epubScrollFraction, 0), 1)
            )
        case .pdf(let document, _, _, _, _, _):
            guard let progress = progressByUri[document.uriString] else { return self }
            return .pdf(
                document: document,
                initialPageIndex: max(progress.pdfPageIndex, 0),
                initialZoomScale: min(max(progress.pdfZoomScale, 1), 5),
                initialExtractedTextEnabled: progress.pdfExtractedTextEnabled,
                initialExtractedTextPageIndex: max(progress.pdfExtractedTextPageIndex, 0),
                initialExtractedTextScrollMode: progress.pdfExtractedTextScrollMode
            )
        case .text(let document, let initialText, _, let deleteOnDiscard, let editable, let sectionedNote, let initialNoteSectionTitle):
            guard let progress = progressByUri[document.uriString] else { return self }
            return .text(
                document: document,
                initialText: initialText,
                initialScrollFraction: min(max(progress.txtScrollFraction, 0), 1),
                deleteOnDiscard: deleteOnDiscard,
                editable: editable,
                sectionedNote: sectionedNote,
                initialNoteSectionTitle: initialNoteSectionTitle
            )
        case .markdown(let document, let book, _, _):
            guard let progress = progressByUri[document.uriString] else { return self }
            let maxIndex = max(book.chapters.count - 1, 0)
            return .markdown(
                document: document,
                book: book,
                initialChapterIndex: min(max(progress.epubChapterIndex, 0), maxIndex),
                initialScrollFraction: min(max(progress.epubScrollFraction, 0), 1)
            )
        }
    }
}

public struct ReaderUiState: Equatable, Sendable {
    public var isLoading: Bool = false
    public var recents: [RecentDocument] = []
    public var bookmarks: [ReadingBookmark] = []
    public var preferences: ReaderPreferences = ReaderPreferences()
    public var progressByUri: [String: ReadingProgress] = [:]
    public var bookStatusByUri: [String: BookStatus] = [:]
    public var bookNoteLinksByUri: [String: BookNoteLink] = [:]
    public var lastNoteSectionByUri: [String: String] = [:]
    public var libraryRoots: [LibraryRoot] = []
    public var libraryFolderPickerEntries: [LibraryFolderPickerEntry] = []
    public var selectedRootUriString: String? = nil
    public var currentRelativePath: String = ""
    public var currentPathSegments: [LibraryPathSegment] = []
    public var currentFolders: [LibraryFolderEntry] = []
    public var currentBooks: [LibraryBookEntry] = []
    public var folderDocumentTypesById: [String: Set<DocumentType>] = [:]
    public var searchQuery: String = ""
    public var searchResults: [LibrarySearchResult] = []
    public var isSearching: Bool = false
    public var librarySortMode: LibrarySortMode = .nameAsc
    public var libraryFileFilter: LibraryFileFilter = .all
    public var selectedHomeTabName: String = "Collection"
    public var pinnedLibraryItemIds: Set<String> = []
    public var libraryAddedAtById: [String: Int64] = [:]
    public var currentScreen: ReaderScreen = .home
    public var zipEntriesToChoose: [ZipBookEntry] = []
    public var errorMessage: String? = nil

    public init() {}
}
