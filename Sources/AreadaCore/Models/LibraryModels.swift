// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

public struct LibraryRoot: Equatable, Hashable, Sendable, Codable {
    public var treeUriString: String
    public var name: String

    public init(treeUriString: String, name: String) {
        self.treeUriString = treeUriString
        self.name = name
    }
}

public struct LibraryPathSegment: Equatable, Hashable, Sendable, Codable {
    public var relativePath: String
    public var name: String

    public init(relativePath: String, name: String) {
        self.relativePath = relativePath
        self.name = name
    }
}

public struct LibraryFolderPickerEntry: Equatable, Hashable, Sendable, Codable {
    public var rootUriString: String
    public var relativePath: String
    public var name: String
    public var depth: Int

    public init(rootUriString: String, relativePath: String, name: String, depth: Int) {
        self.rootUriString = rootUriString
        self.relativePath = relativePath
        self.name = name
        self.depth = depth
    }
}

public enum LibrarySortMode: String, CaseIterable, Sendable, Codable, Equatable {
    case nameAsc = "NAME_ASC"
    case nameDesc = "NAME_DESC"
    case dateAddedAsc = "DATE_ADDED_ASC"
    case dateAddedDesc = "DATE_ADDED_DESC"
    case recentlyOpened = "RECENTLY_OPENED"
    case recentlyOpenedAsc = "RECENTLY_OPENED_ASC"
    case readingProgress = "READING_PROGRESS"
    case readingProgressAsc = "READING_PROGRESS_ASC"
    case fileType = "FILE_TYPE"
    case fileTypeDesc = "FILE_TYPE_DESC"

    public var label: String {
        switch self {
        case .nameAsc: return "Name A-Z"
        case .nameDesc: return "Name Z-A"
        case .dateAddedAsc: return "Oldest added"
        case .dateAddedDesc: return "Newest added"
        case .recentlyOpened: return "Recently opened"
        case .recentlyOpenedAsc: return "Least recently opened"
        case .readingProgress: return "Reading progress"
        case .readingProgressAsc: return "Reading progress"
        case .fileType: return "File type"
        case .fileTypeDesc: return "File type Z-A"
        }
    }

    public var baseOption: LibrarySortMode {
        switch self {
        case .nameAsc, .nameDesc: return .nameAsc
        case .dateAddedAsc, .dateAddedDesc: return .dateAddedAsc
        case .recentlyOpened, .recentlyOpenedAsc: return .recentlyOpened
        case .readingProgress, .readingProgressAsc: return .readingProgress
        case .fileType, .fileTypeDesc: return .fileType
        }
    }

    public var baseLabel: String {
        switch self {
        case .nameAsc, .nameDesc: return "Name"
        case .dateAddedAsc, .dateAddedDesc: return "Date added"
        case .recentlyOpened, .recentlyOpenedAsc: return "Recently opened"
        case .readingProgress, .readingProgressAsc: return "Reading progress"
        case .fileType, .fileTypeDesc: return "File type"
        }
    }

    public var isDirectional: Bool { true }

    public func toggled() -> LibrarySortMode {
        switch self {
        case .nameAsc: return .nameDesc
        case .nameDesc: return .nameAsc
        case .dateAddedAsc: return .dateAddedDesc
        case .dateAddedDesc: return .dateAddedAsc
        case .readingProgress: return .readingProgressAsc
        case .readingProgressAsc: return .readingProgress
        case .fileType: return .fileTypeDesc
        case .fileTypeDesc: return .fileType
        case .recentlyOpened: return .recentlyOpenedAsc
        case .recentlyOpenedAsc: return .recentlyOpened
        }
    }

    public var isAscending: Bool {
        switch self {
        case .nameAsc, .dateAddedAsc, .readingProgressAsc, .fileType, .recentlyOpenedAsc:
            return true
        default:
            return false
        }
    }

    public static let baseOptions: [LibrarySortMode] = [
        .nameAsc, .dateAddedAsc, .recentlyOpened, .readingProgress, .fileType
    ]
}

public enum LibraryFileFilter: String, CaseIterable, Sendable, Codable, Equatable {
    case all = "ALL"
    case archive = "ARCHIVE"
    case epub = "EPUB"
    case fb2 = "FB2"
    case markdown = "MARKDOWN"
    case pdf = "PDF"
    case txt = "TXT"

    public var label: String {
        switch self {
        case .all: return "All"
        case .archive: return "Archives"
        case .epub: return "EPUB"
        case .fb2: return "FB2"
        case .markdown: return "Markdown"
        case .pdf: return "PDF"
        case .txt: return "TXT"
        }
    }

    public var documentTypes: Set<DocumentType>? {
        switch self {
        case .all: return nil
        case .archive: return [.zip, .archive]
        case .epub: return [.epub]
        case .fb2: return [.fb2]
        case .markdown: return [.markdown]
        case .pdf: return [.pdf]
        case .txt: return [.txt]
        }
    }

    public var emptyLibraryMessage: String {
        switch self {
        case .all: return "No EPUB, PDF, TXT, Markdown, FB2, or archive files here."
        case .epub: return "No EPUB files found."
        case .pdf: return "No PDF files found."
        case .txt: return "No TXT files found."
        case .markdown: return "No Markdown files found."
        case .fb2: return "No FB2 files found."
        case .archive: return "No archive files found."
        }
    }
}

public struct LibraryFolderEntry: Equatable, Hashable, Sendable, Codable, Identifiable {
    public var id: String
    public var relativePath: String
    public var name: String
    public var addedAt: Int64
    public var pinned: Bool

    public init(
        id: String,
        relativePath: String,
        name: String,
        addedAt: Int64 = 0,
        pinned: Bool = false
    ) {
        self.id = id
        self.relativePath = relativePath
        self.name = name
        self.addedAt = addedAt
        self.pinned = pinned
    }
}

public struct LibraryBookEntry: Equatable, Hashable, Sendable, Codable, Identifiable {
    public var id: String
    public var uriString: String
    public var fileName: String
    public var title: String
    public var type: DocumentType
    public var addedAt: Int64
    public var pinned: Bool

    public init(
        id: String,
        uriString: String,
        fileName: String,
        title: String,
        type: DocumentType,
        addedAt: Int64 = 0,
        pinned: Bool = false
    ) {
        self.id = id
        self.uriString = uriString
        self.fileName = fileName
        self.title = title
        self.type = type
        self.addedAt = addedAt
        self.pinned = pinned
    }
}

public struct LibraryBookLocation: Equatable, Hashable, Sendable {
    public var root: LibraryRoot
    public var folderRelativePath: String

    public init(root: LibraryRoot, folderRelativePath: String) {
        self.root = root
        self.folderRelativePath = folderRelativePath
    }
}

public enum LibrarySearchResultType: String, Sendable, Codable, Equatable {
    case folder = "FOLDER"
    case book = "BOOK"
}

public struct LibrarySearchResult: Equatable, Hashable, Sendable, Codable, Identifiable {
    public var id: String
    public var rootUriString: String
    public var rootName: String
    public var relativePath: String
    public var title: String
    public var type: LibrarySearchResultType
    public var documentType: DocumentType?
    public var uriString: String?

    public init(
        id: String,
        rootUriString: String,
        rootName: String,
        relativePath: String,
        title: String,
        type: LibrarySearchResultType,
        documentType: DocumentType? = nil,
        uriString: String? = nil
    ) {
        self.id = id
        self.rootUriString = rootUriString
        self.rootName = rootName
        self.relativePath = relativePath
        self.title = title
        self.type = type
        self.documentType = documentType
        self.uriString = uriString
    }
}

public struct LibrarySearchIndexEntry: Equatable, Hashable, Sendable {
    public var result: LibrarySearchResult
    public var searchText: String

    public init(result: LibrarySearchResult, searchText: String) {
        self.result = result
        self.searchText = searchText
    }
}

public struct LibraryFolderState: Equatable, Sendable {
    public var root: LibraryRoot
    public var currentRelativePath: String
    public var pathSegments: [LibraryPathSegment]
    public var folders: [LibraryFolderEntry]
    public var books: [LibraryBookEntry]

    public init(
        root: LibraryRoot,
        currentRelativePath: String,
        pathSegments: [LibraryPathSegment],
        folders: [LibraryFolderEntry],
        books: [LibraryBookEntry]
    ) {
        self.root = root
        self.currentRelativePath = currentRelativePath
        self.pathSegments = pathSegments
        self.folders = folders
        self.books = books
    }
}
