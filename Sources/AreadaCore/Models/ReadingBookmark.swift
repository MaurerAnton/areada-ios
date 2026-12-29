// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

public struct ReadingBookmark: Equatable, Hashable, Sendable, Codable, Identifiable {
    public var id: String
    public var uriString: String
    public var title: String
    public var type: DocumentType
    public var positionLabel: String
    public var customName: String?
    public var epubChapterIndex: Int
    public var epubChapterCount: Int
    public var epubChapterTitle: String
    public var epubScrollFraction: Float
    public var pdfPageIndex: Int
    public var pdfPageCount: Int
    public var pdfExtractedTextSectionIndex: Int
    public var pdfExtractedTextSectionCount: Int
    public var pdfExtractedTextScrollFraction: Float
    public var txtScrollFraction: Float
    public var createdAt: Int64
    public var updatedAt: Int64

    public init(
        id: String,
        uriString: String,
        title: String,
        type: DocumentType,
        positionLabel: String,
        customName: String? = nil,
        epubChapterIndex: Int = 0,
        epubChapterCount: Int = 0,
        epubChapterTitle: String = "",
        epubScrollFraction: Float = 0,
        pdfPageIndex: Int = 0,
        pdfPageCount: Int = 0,
        pdfExtractedTextSectionIndex: Int = 0,
        pdfExtractedTextSectionCount: Int = 0,
        pdfExtractedTextScrollFraction: Float = 0,
        txtScrollFraction: Float = 0,
        createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000.0),
        updatedAt: Int64? = nil
    ) {
        self.id = id
        self.uriString = uriString
        self.title = title
        self.type = type
        self.positionLabel = positionLabel
        self.customName = customName
        self.epubChapterIndex = epubChapterIndex
        self.epubChapterCount = epubChapterCount
        self.epubChapterTitle = epubChapterTitle
        self.epubScrollFraction = epubScrollFraction
        self.pdfPageIndex = pdfPageIndex
        self.pdfPageCount = pdfPageCount
        self.pdfExtractedTextSectionIndex = pdfExtractedTextSectionIndex
        self.pdfExtractedTextSectionCount = pdfExtractedTextSectionCount
        self.pdfExtractedTextScrollFraction = pdfExtractedTextScrollFraction
        self.txtScrollFraction = txtScrollFraction
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
    }
}

private func scrollBucket(_ scrollFraction: Float) -> Int {
    let clamped = min(max(scrollFraction, 0), 1)
    return min(max(Int((clamped * 20.0).rounded()), 0), 20)
}

public func epubBookmarkId(
    uriString: String,
    chapterIndex: Int,
    scrollFraction: Float
) -> String {
    "epub|\(uriString)|\(max(chapterIndex, 0))|\(scrollBucket(scrollFraction))"
}

public func pdfBookmarkId(
    uriString: String,
    pageIndex: Int
) -> String {
    "pdf|\(uriString)|\(max(pageIndex, 0))"
}

public func pdfExtractedTextBookmarkId(
    uriString: String,
    sectionIndex: Int,
    scrollFraction: Float
) -> String {
    "pdf-extract-text|\(uriString)|\(max(sectionIndex, 0))|\(scrollBucket(scrollFraction))"
}

public func txtBookmarkId(
    uriString: String,
    scrollFraction: Float
) -> String {
    "txt|\(uriString)|\(scrollBucket(scrollFraction))"
}

public enum ReadingBookmarkActions {
    public static func createEpubBookmark(
        document: ReaderDocument,
        chapterIndex: Int,
        chapterCount: Int,
        scrollFraction: Float,
        chapterTitle: String,
        timestamp: Int64 = Int64(Date().timeIntervalSince1970 * 1000.0)
    ) -> ReadingBookmark {
        let safeIndex = max(chapterIndex, 0)
        let safeCount = max(chapterCount, 0)
        let safeScroll = min(max(scrollFraction, 0), 1)
        let id = epubBookmarkId(
            uriString: document.uriString,
            chapterIndex: safeIndex,
            scrollFraction: safeScroll
        )
        let label = safeCount > 0
            ? "Section \(safeIndex + 1) of \(safeCount)"
            : "Section \(safeIndex + 1)"
        return ReadingBookmark(
            id: id,
            uriString: document.uriString,
            title: document.title,
            type: document.type,
            positionLabel: label,
            epubChapterIndex: safeIndex,
            epubChapterCount: safeCount,
            epubChapterTitle: chapterTitle,
            epubScrollFraction: safeScroll,
            createdAt: timestamp,
            updatedAt: timestamp
        )
    }

    public static func createPdfBookmark(
        document: ReaderDocument,
        pageIndex: Int,
        pageCount: Int,
        timestamp: Int64 = Int64(Date().timeIntervalSince1970 * 1000.0)
    ) -> ReadingBookmark {
        let safeIndex = max(pageIndex, 0)
        let safeCount = max(pageCount, 0)
        let id = pdfBookmarkId(uriString: document.uriString, pageIndex: safeIndex)
        let label = safeCount > 0
            ? "Page \(safeIndex + 1) of \(safeCount)"
            : "Page \(safeIndex + 1)"
        return ReadingBookmark(
            id: id,
            uriString: document.uriString,
            title: document.title,
            type: document.type,
            positionLabel: label,
            pdfPageIndex: safeIndex,
            pdfPageCount: safeCount,
            createdAt: timestamp,
            updatedAt: timestamp
        )
    }

    public static func createPdfExtractedTextBookmark(
        document: ReaderDocument,
        sectionIndex: Int,
        sectionCount: Int,
        scrollFraction: Float,
        timestamp: Int64 = Int64(Date().timeIntervalSince1970 * 1000.0)
    ) -> ReadingBookmark {
        let safeIndex = max(sectionIndex, 0)
        let safeCount = max(sectionCount, 0)
        let safeScroll = min(max(scrollFraction, 0), 1)
        let id = pdfExtractedTextBookmarkId(
            uriString: document.uriString,
            sectionIndex: safeIndex,
            scrollFraction: safeScroll
        )
        let label = safeCount > 0
            ? "Section \(safeIndex + 1) of \(safeCount)"
            : "Section \(safeIndex + 1)"
        return ReadingBookmark(
            id: id,
            uriString: document.uriString,
            title: document.title,
            type: document.type,
            positionLabel: label,
            pdfExtractedTextSectionIndex: safeIndex,
            pdfExtractedTextSectionCount: safeCount,
            pdfExtractedTextScrollFraction: safeScroll,
            createdAt: timestamp,
            updatedAt: timestamp
        )
    }

    public static func createTextBookmark(
        document: ReaderDocument,
        scrollFraction: Float,
        timestamp: Int64 = Int64(Date().timeIntervalSince1970 * 1000.0)
    ) -> ReadingBookmark {
        let safeScroll = min(max(scrollFraction, 0), 1)
        let id = txtBookmarkId(uriString: document.uriString, scrollFraction: safeScroll)
        let pct = min(max(Int(safeScroll * 100.0), 0), 100)
        return ReadingBookmark(
            id: id,
            uriString: document.uriString,
            title: document.title,
            type: document.type,
            positionLabel: "\(document.type.rawValue) \(pct)%",
            txtScrollFraction: safeScroll,
            createdAt: timestamp,
            updatedAt: timestamp
        )
    }

    public static func toggled(
        bookmarks: [ReadingBookmark],
        bookmark: ReadingBookmark
    ) -> [ReadingBookmark] {
        let base: [ReadingBookmark]
        if bookmarks.contains(where: { $0.id == bookmark.id }) {
            base = bookmarks.filter { $0.id != bookmark.id }
        } else {
            base = [bookmark] + bookmarks
        }
        return base.sorted { $0.updatedAt > $1.updatedAt }
    }

    public static func moved(
        bookmarks: [ReadingBookmark],
        bookmark: ReadingBookmark,
        offset: Int
    ) -> [ReadingBookmark] {
        guard let index = bookmarks.firstIndex(where: { $0.id == bookmark.id }) else {
            return bookmarks
        }
        return moveListItem(items: bookmarks, index: index, offset: offset)
    }

    public static func toProgress(bookmark: ReadingBookmark) -> ReadingProgress {
        ReadingProgress(
            uriString: bookmark.uriString,
            type: bookmark.type,
            epubChapterIndex: bookmark.epubChapterIndex,
            epubChapterCount: bookmark.epubChapterCount,
            epubScrollFraction: bookmark.epubScrollFraction,
            pdfPageIndex: bookmark.pdfPageIndex,
            pdfPageCount: bookmark.pdfPageCount,
            pdfExtractedTextEnabled: bookmark.pdfExtractedTextSectionCount > 0,
            pdfExtractedTextSectionIndex: bookmark.pdfExtractedTextSectionIndex,
            pdfExtractedTextSectionCount: bookmark.pdfExtractedTextSectionCount,
            pdfExtractedTextScrollFraction: bookmark.pdfExtractedTextScrollFraction,
            txtScrollFraction: bookmark.txtScrollFraction,
            updatedAt: bookmark.updatedAt
        )
    }

    public static func withDocument(
        bookmark: ReadingBookmark,
        document: ReaderDocument,
        timestamp: Int64 = Int64(Date().timeIntervalSince1970 * 1000.0)
    ) -> ReadingBookmark {
        let newId: String
        if bookmark.type == .pdf && bookmark.pdfExtractedTextSectionCount > 0 {
            newId = pdfExtractedTextBookmarkId(
                uriString: document.uriString,
                sectionIndex: bookmark.pdfExtractedTextSectionIndex,
                scrollFraction: bookmark.pdfExtractedTextScrollFraction
            )
        } else if bookmark.type == .pdf {
            newId = pdfBookmarkId(
                uriString: document.uriString,
                pageIndex: bookmark.pdfPageIndex
            )
        } else if bookmark.type == .epub || bookmark.type == .fb2 {
            newId = epubBookmarkId(
                uriString: document.uriString,
                chapterIndex: bookmark.epubChapterIndex,
                scrollFraction: bookmark.epubScrollFraction
            )
        } else {
            newId = txtBookmarkId(
                uriString: document.uriString,
                scrollFraction: bookmark.txtScrollFraction
            )
        }
        var updated = bookmark
        updated.id = newId
        updated.uriString = document.uriString
        updated.title = document.title
        updated.updatedAt = timestamp
        return updated
    }

    public static func renameBookmark(
        _ bookmark: ReadingBookmark,
        newName: String,
        timestamp: Int64 = Int64(Date().timeIntervalSince1970 * 1000.0)
    ) -> ReadingBookmark {
        var copy = bookmark
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.customName = trimmed.isEmpty ? nil : newName
        copy.updatedAt = timestamp
        return copy
    }
}

public enum RecentReadingActions {
    public static func updatedForOpen(
        recents: [RecentDocument],
        document: ReaderDocument,
        timestamp: Int64 = Int64(Date().timeIntervalSince1970 * 1000.0)
    ) -> [RecentDocument] {
        let updated = RecentDocument(
            uriString: document.uriString,
            title: document.title,
            type: document.type,
            lastOpenedAt: timestamp
        )
        return [updated] + recents.filter { $0.uriString != document.uriString }
    }

    public static func removed(
        recents: [RecentDocument],
        progressByUri: [String: ReadingProgress],
        uriString: String
    ) -> RecentProgressState {
        RecentProgressState(
            recents: recents.filter { $0.uriString != uriString },
            progressByUri: progressByUri.filter { $0.key != uriString }
        )
    }

    public static func moved(
        recents: [RecentDocument],
        recent: RecentDocument,
        offset: Int
    ) -> [RecentDocument] {
        guard let index = recents.firstIndex(where: { $0.uriString == recent.uriString }) else {
            return recents
        }
        return moveListItem(items: recents, index: index, offset: offset)
    }

    public static func updatedForProgressSave(
        recents: [RecentDocument],
        progressByUri: [String: ReadingProgress],
        progress: ReadingProgress,
        completed: Bool
    ) -> RecentProgressState {
        if completed {
            return RecentProgressState(
                recents: recents.filter { $0.uriString != progress.uriString },
                progressByUri: progressByUri.filter { $0.key != progress.uriString }
            )
        } else {
            var updated = progressByUri
            updated[progress.uriString] = progress
            return RecentProgressState(
                recents: recents,
                progressByUri: updated
            )
        }
    }

    public static func renamedDocument(
        recents: [RecentDocument],
        oldUriString: String,
        document: ReaderDocument
    ) -> [RecentDocument] {
        recents.map { recent in
            if recent.uriString == oldUriString {
                var updated = recent
                updated.uriString = document.uriString
                updated.title = document.title
                return updated
            }
            return recent
        }
    }
}
