// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

private let maxNoteSearchChars = 24_000
private let maxSearchResults = 80
private let maxSearchVisited = 50_000
private let maxIndexEntries = 10_000

public enum LibrarySearch {
    public static func searchLibrary(
        roots: [LibraryRoot],
        query: String
    ) -> [LibrarySearchResult] {
        let cleanQuery = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if cleanQuery.isEmpty || roots.isEmpty {
            return []
        }

        var results: [LibrarySearchResult] = []
        var visited = 0
        let repo = LibraryRepository.shared

        for root in roots {
            if results.count >= maxSearchResults || visited >= maxSearchVisited {
                break
            }
            guard let rootURL = repo.rootFolderURL(for: root) else { continue }
            if root.name.lowercased().contains(cleanQuery) {
                results.append(
                    LibrarySearchResult(
                        id: libraryFolderId(root: root, relativePath: ""),
                        rootUriString: root.treeUriString,
                        rootName: root.name,
                        relativePath: "",
                        title: root.name,
                        type: .folder
                    )
                )
            }
            searchFolderRecursive(
                root: root,
                folderURL: rootURL,
                relativePath: "",
                query: cleanQuery,
                depth: 0,
                results: &results,
                visited: &visited
            )
        }
        return results
    }

    private static func searchFolderRecursive(
        root: LibraryRoot,
        folderURL: URL,
        relativePath: String,
        query: String,
        depth: Int,
        results: inout [LibrarySearchResult],
        visited: inout Int
    ) {
        if depth > 18 || results.count >= maxSearchResults || visited >= maxSearchVisited {
            return
        }
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: folderURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: []
        ) else {
            return
        }

        for child in children {
            if results.count >= maxSearchResults || visited >= maxSearchVisited {
                return
            }
            visited += 1

            let name = child.lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty || name.hasPrefix(".") { continue }
            let childRelativePath = relativePath.isEmpty ? name : "\(relativePath)/\(name)"
            let lowerName = name.lowercased()
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: child.path, isDirectory: &isDir) else {
                continue
            }

            if isDir.boolValue {
                if lowerName.contains(query) {
                    results.append(
                        LibrarySearchResult(
                            id: libraryFolderId(root: root, relativePath: childRelativePath),
                            rootUriString: root.treeUriString,
                            rootName: root.name,
                            relativePath: childRelativePath,
                            title: name,
                            type: .folder
                        )
                    )
                }
                searchFolderRecursive(
                    root: root,
                    folderURL: child,
                    relativePath: childRelativePath,
                    query: query,
                    depth: depth + 1,
                    results: &results,
                    visited: &visited
                )
                continue
            }

            guard let docType = DocumentResolver.supportedTypeFromName(name) else {
                continue
            }
            let noteMatches: Bool
            if docType == .txt {
                noteMatches = LibraryRepository.shared.readText(child).lowercased().contains(query)
            } else {
                noteMatches = false
            }
            if !lowerName.contains(query) && !noteMatches {
                continue
            }
            let uri = child.standardizedFileURL.absoluteString
            let stem: String
            if let dot = name.lastIndex(of: ".") {
                let s = String(name[..<dot]).trimmingCharacters(in: .whitespacesAndNewlines)
                stem = s.isEmpty ? name : s
            } else {
                stem = name
            }
            results.append(
                LibrarySearchResult(
                    id: uri,
                    rootUriString: root.treeUriString,
                    rootName: root.name,
                    relativePath: childRelativePath,
                    title: stem,
                    type: .book,
                    documentType: docType,
                    uriString: uri
                )
            )
        }
    }

    public static func buildSearchIndex(roots: [LibraryRoot]) -> [LibrarySearchIndexEntry] {
        if roots.isEmpty { return [] }
        var index: [LibrarySearchIndexEntry] = []
        var visited = 0
        let repo = LibraryRepository.shared

        for root in roots {
            if index.count >= maxIndexEntries || visited >= maxSearchVisited {
                break
            }
            guard let rootURL = repo.rootFolderURL(for: root) else { continue }
            index.append(rootSearchIndexEntry(root: root))

            var pending: [(url: URL, relativePath: String, depth: Int)] = [(rootURL, "", 0)]
            var cursor = 0

            while cursor < pending.count && index.count < maxIndexEntries && visited < maxSearchVisited {
                let work = pending[cursor]
                cursor += 1
                if work.depth > 18 { continue }

                guard let children = try? FileManager.default.contentsOfDirectory(
                    at: work.url,
                    includingPropertiesForKeys: [.isDirectoryKey],
                    options: []
                ) else {
                    continue
                }

                for child in children {
                    if index.count >= maxIndexEntries || visited >= maxSearchVisited {
                        break
                    }
                    visited += 1
                    let name = child.lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
                    if name.isEmpty || name.hasPrefix(".") { continue }
                    let childRel = work.relativePath.isEmpty ? name : "\(work.relativePath)/\(name)"
                    var isDir: ObjCBool = false
                    guard FileManager.default.fileExists(atPath: child.path, isDirectory: &isDir) else {
                        continue
                    }

                    if isDir.boolValue {
                        index.append(folderSearchIndexEntry(root: root, relativePath: childRel, name: name))
                        pending.append((child, childRel, work.depth + 1))
                        continue
                    }

                    guard let docType = DocumentResolver.supportedTypeFromName(name) else {
                        continue
                    }
                    let noteContent: String
                    if docType == .txt {
                        let text = repo.readText(child)
                        noteContent = String(text.prefix(maxNoteSearchChars)).lowercased()
                    } else {
                        noteContent = ""
                    }
                    let uri = child.standardizedFileURL.absoluteString
                    index.append(
                        bookSearchIndexEntry(
                            root: root,
                            relativePath: childRel,
                            name: name,
                            documentType: docType,
                            uriString: uri,
                            noteContent: noteContent
                        )
                    )
                }
            }
        }
        return index
    }

    public static func filterSearchIndex(
        _ index: [LibrarySearchIndexEntry],
        query: String
    ) -> [LibrarySearchResult] {
        let clean = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if clean.isEmpty { return [] }
        var results: [LibrarySearchResult] = []
        for entry in index {
            if entry.searchText.contains(clean) {
                results.append(entry.result)
                if results.count >= maxSearchResults {
                    break
                }
            }
        }
        return results
    }

    private static func rootSearchIndexEntry(root: LibraryRoot) -> LibrarySearchIndexEntry {
        folderSearchIndexEntry(root: root, relativePath: "", name: root.name)
    }

    private static func folderSearchIndexEntry(
        root: LibraryRoot,
        relativePath: String,
        name: String
    ) -> LibrarySearchIndexEntry {
        let result = LibrarySearchResult(
            id: libraryFolderId(root: root, relativePath: relativePath),
            rootUriString: root.treeUriString,
            rootName: root.name,
            relativePath: relativePath,
            title: name,
            type: .folder
        )
        return LibrarySearchIndexEntry(
            result: result,
            searchText: "\(root.name) \(relativePath) \(name)".lowercased()
        )
    }

    private static func bookSearchIndexEntry(
        root: LibraryRoot,
        relativePath: String,
        name: String,
        documentType: DocumentType,
        uriString: String,
        noteContent: String = ""
    ) -> LibrarySearchIndexEntry {
        let stem: String
        if let dot = name.lastIndex(of: ".") {
            let s = String(name[..<dot]).trimmingCharacters(in: .whitespacesAndNewlines)
            stem = s.isEmpty ? name : s
        } else {
            stem = name
        }
        let result = LibrarySearchResult(
            id: uriString,
            rootUriString: root.treeUriString,
            rootName: root.name,
            relativePath: relativePath,
            title: stem,
            type: .book,
            documentType: documentType,
            uriString: uriString
        )
        return LibrarySearchIndexEntry(
            result: result,
            searchText: "\(root.name) \(relativePath) \(stem) \(name) \(noteContent)".lowercased()
        )
    }
}

// MARK: - Home Filters

public func filterBooksByLibraryFileFilter(
    _ books: [LibraryBookEntry],
    filter: LibraryFileFilter
) -> [LibraryBookEntry] {
    guard let types = filter.documentTypes else { return books }
    return books.filter { types.contains($0.type) }
}

public func filterBookmarksByLibraryFileFilter(
    _ bookmarks: [ReadingBookmark],
    filter: LibraryFileFilter
) -> [ReadingBookmark] {
    guard let types = filter.documentTypes else { return bookmarks }
    return bookmarks.filter { types.contains($0.type) }
}

public func filterRecentsByLibraryFileFilter(
    _ recents: [RecentDocument],
    filter: LibraryFileFilter
) -> [RecentDocument] {
    guard let types = filter.documentTypes else { return recents }
    return recents.filter { types.contains($0.type) }
}

public func filterFoldersByLibraryFileFilter(
    _ folders: [LibraryFolderEntry],
    filter: LibraryFileFilter,
    folderDocumentTypesById: [String: Set<DocumentType>]
) -> [LibraryFolderEntry] {
    guard let types = filter.documentTypes else { return folders }
    if folderDocumentTypesById.isEmpty { return folders }
    return folders.filter { folder in
        guard let folderTypes = folderDocumentTypesById[folder.id] else { return false }
        return types.contains { folderTypes.contains($0) }
    }
}

public func filterSearchResultsByLibraryFileFilter(
    _ results: [LibrarySearchResult],
    filter: LibraryFileFilter,
    folderDocumentTypesById: [String: Set<DocumentType>]
) -> [LibrarySearchResult] {
    guard let types = filter.documentTypes else { return results }
    if folderDocumentTypesById.isEmpty {
        return results.filter { result in
            result.type == .folder || (result.documentType.map { types.contains($0) } ?? false)
        }
    }
    return results.filter { result in
        switch result.type {
        case .book:
            return result.documentType.map { types.contains($0) } ?? false
        case .folder:
            guard let folderTypes = folderDocumentTypesById[result.id] else { return false }
            return types.contains { folderTypes.contains($0) }
        }
    }
}

public func bookRowProgressLabel(
    type: DocumentType,
    progress: ReadingProgress?,
    status: BookStatus?
) -> String? {
    if status == .finished {
        return "Finished"
    }
    if let percent = readingProgressPercent(progress) {
        return "\(percent)%"
    }
    return nil
}

public func buildResumeLabel(
    progress: ReadingProgress?,
    type: DocumentType
) -> String? {
    guard let progress else { return nil }
    switch type {
    case .epub:
        if progress.epubChapterCount > 0 {
            return "Resume chapter \(progress.epubChapterIndex + 1) of \(progress.epubChapterCount)"
        }
        return "Resume chapter \(progress.epubChapterIndex + 1)"
    case .pdf:
        if progress.pdfPageCount > 0 {
            return "Resume page \(progress.pdfPageIndex + 1) of \(progress.pdfPageCount)"
        }
        return "Resume page \(progress.pdfPageIndex + 1)"
    case .txt, .markdown, .zip, .archive:
        return nil
    case .fb2:
        let pct = Int((min(max(progress.txtScrollFraction, 0), 1) * 100.0).rounded())
        return pct <= 0 ? nil : "Resume \(pct)%"
    }
}

public func searchResultSubtitle(_ result: LibrarySearchResult) -> String {
    let parentPath: String
    if let slash = result.relativePath.lastIndex(of: "/") {
        parentPath = String(result.relativePath[..<slash])
    } else {
        parentPath = ""
    }
    let location = parentPath.isEmpty ? result.rootName : "\(result.rootName) / \(parentPath)"
    switch result.type {
    case .folder:
        return "Folder in \(location)"
    case .book:
        let fileType = result.documentType?.rawValue ?? "FILE"
        return "\(fileType) in \(location)"
    }
}
