// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

public enum NaturalSort {
    public static func compare(_ left: String, _ right: String) -> Int {
        let leftChars = Array(left.lowercased())
        let rightChars = Array(right.lowercased())
        var li = 0
        var ri = 0

        while li < leftChars.count && ri < rightChars.count {
            let lc = leftChars[li]
            let rc = rightChars[ri]
            if isDigit(lc) && isDigit(rc) {
                var le = li
                var re = ri
                while le < leftChars.count && isDigit(leftChars[le]) {
                    le += 1
                }
                while re < rightChars.count && isDigit(rightChars[re]) {
                    re += 1
                }
                let leftDigits = String(leftChars[li..<le])
                let rightDigits = String(rightChars[ri..<re])
                let leftTrimmed = trimLeadingZeros(leftDigits)
                let rightTrimmed = trimLeadingZeros(rightDigits)

                if leftTrimmed.count != rightTrimmed.count {
                    return leftTrimmed.count < rightTrimmed.count ? -1 : 1
                }
                if leftTrimmed != rightTrimmed {
                    return leftTrimmed < rightTrimmed ? -1 : 1
                }
                if leftDigits.count != rightDigits.count {
                    return leftDigits.count < rightDigits.count ? -1 : 1
                }
                li = le
                ri = re
            } else {
                if lc != rc {
                    return lc < rc ? -1 : 1
                }
                li += 1
                ri += 1
            }
        }

        let leftRem = leftChars.count - li
        let rightRem = rightChars.count - ri
        if leftRem == rightRem { return 0 }
        return leftRem < rightRem ? -1 : 1
    }

    private static func isDigit(_ ch: Character) -> Bool {
        ch >= "0" && ch <= "9"
    }

    private static func trimLeadingZeros(_ value: String) -> String {
        var idx = value.startIndex
        while idx < value.index(before: value.endIndex) && value[idx] == "0" {
            idx = value.index(after: idx)
        }
        let trimmed = String(value[idx...])
        return trimmed.isEmpty ? "0" : trimmed
    }
}

public func moveListItem<T>(items: [T], index: Int, offset: Int) -> [T] {
    guard items.count >= 2, offset != 0, index >= 0, index < items.count else {
        return items
    }
    let targetIndex = min(max(index + offset, 0), items.count - 1)
    guard targetIndex != index else { return items }
    var copy = items
    let item = copy.remove(at: index)
    copy.insert(item, at: targetIndex)
    return copy
}

public extension Array where Element == LibraryRoot {
    func libraryRootSignature() -> String {
        map(\.treeUriString).joined(separator: "|")
    }
}

public func rootPickerEntries(roots: [LibraryRoot]) -> [LibraryFolderPickerEntry] {
    roots.map { root in
        LibraryFolderPickerEntry(
            rootUriString: root.treeUriString,
            relativePath: "",
            name: root.name,
            depth: 0
        )
    }
}

public func sameLibraryFolders(
    _ left: [LibraryFolderEntry],
    _ right: [LibraryFolderEntry]
) -> Bool {
    guard left.count == right.count else { return false }
    return zip(left, right).allSatisfy { lhs, rhs in
        lhs.id == rhs.id && lhs.name == rhs.name && lhs.pinned == rhs.pinned
    }
}

public func sameLibraryBooks(
    _ left: [LibraryBookEntry],
    _ right: [LibraryBookEntry]
) -> Bool {
    guard left.count == right.count else { return false }
    return zip(left, right).allSatisfy { lhs, rhs in
        lhs.id == rhs.id
            && lhs.title == rhs.title
            && lhs.fileName == rhs.fileName
            && lhs.type == rhs.type
            && lhs.pinned == rhs.pinned
    }
}

public func folderDocumentTypesById(
    _ index: [LibrarySearchIndexEntry]
) -> [String: Set<DocumentType>] {
    var typesByFolder: [String: Set<DocumentType>] = [:]
    for entry in index {
        let result = entry.result
        guard result.type == .book, let docType = result.documentType else {
            continue
        }
        let segments = result.relativePath
            .split(separator: "/")
            .map(String.init)
            .filter { !$0.isEmpty }
        guard segments.count > 1 else { continue }

        var folderPath = ""
        for segment in segments.dropLast() {
            folderPath = folderPath.isEmpty ? segment : "\(folderPath)/\(segment)"
            let root = LibraryRoot(treeUriString: result.rootUriString, name: result.rootName)
            let folderId = libraryFolderId(root: root, relativePath: folderPath)
            typesByFolder[folderId, default: []].insert(docType)
        }
    }
    return typesByFolder
}

public func libraryFolderId(root: LibraryRoot, relativePath: String) -> String {
    "\(root.treeUriString)::\(relativePath)"
}

public func isReadingProgressCompleted(_ progress: ReadingProgress) -> Bool {
    switch progress.type {
    case .epub:
        return progress.epubChapterCount > 0
            && progress.epubChapterIndex >= progress.epubChapterCount - 1
            && progress.epubScrollFraction >= 0.98
    case .pdf:
        return progress.pdfPageCount > 0
            && progress.pdfPageIndex >= progress.pdfPageCount - 1
    case .txt, .fb2, .markdown, .zip, .archive:
        return false
    }
}

public func sortLibraryFolders(
    _ folders: [LibraryFolderEntry],
    sortMode: LibrarySortMode
) -> [LibraryFolderEntry] {
    let sorted: [LibraryFolderEntry]
    switch sortMode {
    case .nameAsc:
        sorted = folders.sorted { NaturalSort.compare($0.name, $1.name) < 0 }
    case .nameDesc:
        sorted = folders.sorted { NaturalSort.compare($0.name, $1.name) > 0 }
    case .dateAddedAsc:
        sorted = folders.sorted { $0.addedAt < $1.addedAt }
    case .dateAddedDesc:
        sorted = folders.sorted { $0.addedAt > $1.addedAt }
    case .recentlyOpened, .recentlyOpenedAsc, .readingProgress, .readingProgressAsc, .fileType, .fileTypeDesc:
        sorted = folders.sorted { NaturalSort.compare($0.name, $1.name) < 0 }
    }
    return sorted.sorted { lhs, rhs in
        if lhs.pinned != rhs.pinned {
            return lhs.pinned && !rhs.pinned
        }
        return false
    }
}

public func sortLibraryBooks(
    _ books: [LibraryBookEntry],
    sortMode: LibrarySortMode,
    progressByUri: [String: ReadingProgress] = [:],
    recents: [RecentDocument] = [],
    bookStatusByUri: [String: BookStatus] = [:]
) -> [LibraryBookEntry] {
    func recentlyOpenedAt(_ book: LibraryBookEntry) -> Int64 {
        recents.first(where: { $0.uriString == book.uriString })?.lastOpenedAt ?? 0
    }
    func progressPercent(_ book: LibraryBookEntry) -> Int {
        if bookStatusByUri[book.uriString] == .finished {
            return 100
        }
        return readingProgressPercent(progressByUri[book.uriString]) ?? -1
    }

    let sorted: [LibraryBookEntry]
    switch sortMode {
    case .nameAsc:
        sorted = books.sorted { NaturalSort.compare($0.title, $1.title) < 0 }
    case .nameDesc:
        sorted = books.sorted { NaturalSort.compare($0.title, $1.title) > 0 }
    case .dateAddedAsc:
        sorted = books.sorted { $0.addedAt < $1.addedAt }
    case .dateAddedDesc:
        sorted = books.sorted { $0.addedAt > $1.addedAt }
    case .recentlyOpened:
        sorted = books.sorted { lhs, rhs in
            let l = recentlyOpenedAt(lhs)
            let r = recentlyOpenedAt(rhs)
            if l != r { return l > r }
            return NaturalSort.compare(lhs.title, rhs.title) < 0
        }
    case .recentlyOpenedAsc:
        sorted = books.sorted { lhs, rhs in
            let l = recentlyOpenedAt(lhs)
            let r = recentlyOpenedAt(rhs)
            if l != r { return l < r }
            return NaturalSort.compare(lhs.title, rhs.title) < 0
        }
    case .readingProgress:
        sorted = books.sorted { lhs, rhs in
            let l = progressPercent(lhs)
            let r = progressPercent(rhs)
            if l != r { return l > r }
            return NaturalSort.compare(lhs.title, rhs.title) < 0
        }
    case .readingProgressAsc:
        sorted = books.sorted { lhs, rhs in
            let l = progressPercent(lhs)
            let r = progressPercent(rhs)
            if l != r { return l < r }
            return NaturalSort.compare(lhs.title, rhs.title) < 0
        }
    case .fileType:
        sorted = books.sorted { lhs, rhs in
            if lhs.type.ordinal != rhs.type.ordinal {
                return lhs.type.ordinal < rhs.type.ordinal
            }
            return NaturalSort.compare(lhs.title, rhs.title) < 0
        }
    case .fileTypeDesc:
        sorted = books.sorted { lhs, rhs in
            if lhs.type.ordinal != rhs.type.ordinal {
                return lhs.type.ordinal > rhs.type.ordinal
            }
            return NaturalSort.compare(lhs.title, rhs.title) < 0
        }
    }

    let pinned = sorted.filter(\.pinned)
    let unpinned = sorted.filter { !$0.pinned }
    return pinned + unpinned
}

public func sortRecentDocuments(
    _ recents: [RecentDocument],
    sortMode: LibrarySortMode,
    progressByUri: [String: ReadingProgress] = [:]
) -> [RecentDocument] {
    switch sortMode {
    case .nameAsc:
        return recents.sorted { NaturalSort.compare($0.title, $1.title) < 0 }
    case .nameDesc:
        return recents.sorted { NaturalSort.compare($0.title, $1.title) > 0 }
    case .dateAddedAsc, .recentlyOpenedAsc:
        return recents.sorted { $0.lastOpenedAt < $1.lastOpenedAt }
    case .dateAddedDesc, .recentlyOpened:
        return recents.sorted { $0.lastOpenedAt > $1.lastOpenedAt }
    case .readingProgressAsc:
        return recents.sorted { lhs, rhs in
            let l = readingProgressPercent(progressByUri[lhs.uriString]) ?? -1
            let r = readingProgressPercent(progressByUri[rhs.uriString]) ?? -1
            if l != r { return l < r }
            return NaturalSort.compare(lhs.title, rhs.title) < 0
        }
    case .readingProgress:
        return recents.sorted { lhs, rhs in
            let l = readingProgressPercent(progressByUri[lhs.uriString]) ?? -1
            let r = readingProgressPercent(progressByUri[rhs.uriString]) ?? -1
            if l != r { return l > r }
            return NaturalSort.compare(lhs.title, rhs.title) < 0
        }
    case .fileType:
        return recents.sorted { lhs, rhs in
            if lhs.type.ordinal != rhs.type.ordinal {
                return lhs.type.ordinal < rhs.type.ordinal
            }
            return NaturalSort.compare(lhs.title, rhs.title) < 0
        }
    case .fileTypeDesc:
        return recents.sorted { lhs, rhs in
            if lhs.type.ordinal != rhs.type.ordinal {
                return lhs.type.ordinal > rhs.type.ordinal
            }
            return NaturalSort.compare(lhs.title, rhs.title) < 0
        }
    }
}

public func sortReadingBookmarks(
    _ bookmarks: [ReadingBookmark],
    sortMode: LibrarySortMode
) -> [ReadingBookmark] {
    switch sortMode {
    case .nameAsc, .readingProgress, .readingProgressAsc:
        return bookmarks.sorted { NaturalSort.compare($0.title, $1.title) < 0 }
    case .nameDesc:
        return bookmarks.sorted { NaturalSort.compare($0.title, $1.title) > 0 }
    case .dateAddedAsc:
        return bookmarks.sorted { $0.createdAt < $1.createdAt }
    case .dateAddedDesc:
        return bookmarks.sorted { $0.createdAt > $1.createdAt }
    case .recentlyOpened, .recentlyOpenedAsc:
        return bookmarks.sorted { $0.updatedAt > $1.updatedAt }
    case .fileType:
        return bookmarks.sorted { lhs, rhs in
            if lhs.type.ordinal != rhs.type.ordinal {
                return lhs.type.ordinal < rhs.type.ordinal
            }
            return NaturalSort.compare(lhs.title, rhs.title) < 0
        }
    case .fileTypeDesc:
        return bookmarks.sorted { lhs, rhs in
            if lhs.type.ordinal != rhs.type.ordinal {
                return lhs.type.ordinal > rhs.type.ordinal
            }
            return NaturalSort.compare(lhs.title, rhs.title) < 0
        }
    }
}

public func archiveFormatLabel(_ fileName: String) -> String? {
    let lower = fileName.lowercased()
    if lower.hasSuffix(".tar.gz") || lower.hasSuffix(".tgz") { return "TAR.GZ" }
    if lower.hasSuffix(".tar.bz2") || lower.hasSuffix(".tbz2") { return "TAR.BZ2" }
    if lower.hasSuffix(".tar.xz") || lower.hasSuffix(".txz") { return "TAR.XZ" }
    if lower.hasSuffix(".tar") { return "TAR" }
    if lower.hasSuffix(".7z") { return "7z" }
    if lower.hasSuffix(".bz2") { return "BZ2" }
    if lower.hasSuffix(".gz") { return "GZ" }
    if lower.hasSuffix(".xz") { return "XZ" }
    if lower.hasSuffix(".rar") { return "RAR" }
    return nil
}
