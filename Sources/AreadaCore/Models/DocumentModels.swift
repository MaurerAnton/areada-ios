// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

public enum DocumentType: String, CaseIterable, Sendable, Codable, Equatable, Hashable {
    case epub = "EPUB"
    case pdf = "PDF"
    case txt = "TXT"
    case fb2 = "FB2"
    case zip = "ZIP"
    case archive = "ARCHIVE"
    case markdown = "MARKDOWN"

    public var ordinal: Int {
        switch self {
        case .epub: return 0
        case .pdf: return 1
        case .txt: return 2
        case .fb2: return 3
        case .zip: return 4
        case .archive: return 5
        case .markdown: return 6
        }
    }
}

public struct ReaderDocument: Equatable, Hashable, Sendable, Codable {
    public var uriString: String
    public var title: String
    public var type: DocumentType
    public var localFilePath: String?

    public init(
        uriString: String,
        title: String,
        type: DocumentType,
        localFilePath: String? = nil
    ) {
        self.uriString = uriString
        self.title = title
        self.type = type
        self.localFilePath = localFilePath
    }

    public var fileURL: URL? {
        if let localFilePath, !localFilePath.isEmpty {
            return URL(fileURLWithPath: localFilePath)
        }
        if uriString.hasPrefix("file://") {
            return URL(string: uriString)
        }
        return URL(string: uriString)
    }
}

public struct RecentDocument: Equatable, Hashable, Sendable, Codable, Identifiable {
    public var uriString: String
    public var title: String
    public var type: DocumentType
    public var lastOpenedAt: Int64

    public var id: String { uriString }

    public init(
        uriString: String,
        title: String,
        type: DocumentType,
        lastOpenedAt: Int64
    ) {
        self.uriString = uriString
        self.title = title
        self.type = type
        self.lastOpenedAt = lastOpenedAt
    }
}

public struct TextDocumentContent: Equatable, Sendable {
    public var text: String
    public var title: String?

    public init(text: String, title: String? = nil) {
        self.text = text
        self.title = title
    }
}

public enum BookStatus: String, CaseIterable, Sendable, Codable, Equatable {
    case unread = "Unread"
    case reading = "Reading"
    case finished = "Finished"

    public var label: String { rawValue }
}

public func bookStatusFromName(_ name: String?) -> BookStatus? {
    guard let name else { return nil }
    return BookStatus(rawValue: name)
}

public func effectiveBookStatus(
    savedStatus: BookStatus?,
    progress: ReadingProgress?
) -> BookStatus {
    if let savedStatus {
        return savedStatus
    }
    return progress == nil ? .unread : .reading
}

public func readingProgressPercent(_ progress: ReadingProgress?) -> Int? {
    guard let progress else {
        return nil
    }

    let fraction: Float
    switch progress.type {
    case .epub:
        let chapterCount = progress.epubChapterCount
        guard chapterCount > 0 else { return nil }
        let safeIndex = min(max(progress.epubChapterIndex, 0), chapterCount - 1)
        let safeScroll = min(max(progress.epubScrollFraction, 0), 1)
        fraction = (Float(safeIndex) + safeScroll) / Float(chapterCount)

    case .pdf:
        let pageCount = progress.pdfPageCount
        guard pageCount > 0 else { return nil }
        let safePage = min(max(progress.pdfPageIndex, 0), pageCount - 1)
        fraction = Float(safePage + 1) / Float(pageCount)

    case .txt, .fb2, .markdown:
        fraction = min(max(progress.txtScrollFraction, 0), 1)

    case .zip, .archive:
        return nil
    }

    let clamped = min(max(fraction, 0), 1)
    let rounded = Int((clamped * 100.0).rounded())
    return min(max(rounded, 0), 100)
}

public struct BookNoteLink: Equatable, Hashable, Sendable, Codable {
    public var bookUriString: String
    public var noteUriString: String
    public var noteTitle: String

    public init(bookUriString: String, noteUriString: String, noteTitle: String) {
        self.bookUriString = bookUriString
        self.noteUriString = noteUriString
        self.noteTitle = noteTitle
    }
}

public func hasBookNote(
    bookUriString: String,
    linksByBookUri: [String: BookNoteLink]
) -> Bool {
    guard !bookUriString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        return false
    }
    guard let link = linksByBookUri[bookUriString] else {
        return false
    }
    return !link.noteUriString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
}

public struct LocalFb2Document: Equatable, Sendable {
    public var text: String
    public var title: String?
    public var author: String?

    public init(text: String = "", title: String? = nil, author: String? = nil) {
        self.text = text
        self.title = title
        self.author = author
    }
}
