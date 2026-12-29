// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

public enum LibraryRepositoryError: Error, LocalizedError {
    case unableToReadFolder
    case unableToOpenFolder
    case folderNoLongerAvailable
    case unableToDeleteFolder
    case unableToDeleteBook
    case unableToRenameFolder
    case unableToRenameBook
    case unableToCreateNote
    case unableToReadFb2
    case fb2NoReadableText

    public var errorDescription: String? {
        switch self {
        case .unableToReadFolder: return "Unable to read that folder."
        case .unableToOpenFolder: return "Unable to open that folder."
        case .folderNoLongerAvailable: return "That folder is no longer available."
        case .unableToDeleteFolder: return "Unable to delete that folder."
        case .unableToDeleteBook: return "Unable to delete that book."
        case .unableToRenameFolder: return "Unable to rename that folder."
        case .unableToRenameBook: return "Unable to rename that book."
        case .unableToCreateNote: return "Unable to create that note."
        case .unableToReadFb2: return "Unable to read that FB2."
        case .fb2NoReadableText: return "This FB2 does not contain readable text."
        }
    }
}

public final class LibraryRepository: @unchecked Sendable {
    public static let shared = LibraryRepository()

    private static let maxSearchDepth = 18
    private let invalidFileNameCharacters: Set<Character> = ["/", "\\", ":", "*", "?", "\"", "<", ">", "|"]

    public init() {}

    public func resolveRoot(folderURL: URL) throws -> LibraryRoot {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folderURL.path, isDirectory: &isDir), isDir.boolValue else {
            throw LibraryRepositoryError.unableToReadFolder
        }
        let trimmed = folderURL.lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? "Library" : trimmed
        return LibraryRoot(
            treeUriString: folderURL.standardizedFileURL.absoluteString,
            name: name
        )
    }

    public func rootFolderURL(for root: LibraryRoot) -> URL? {
        guard let url = URL(string: root.treeUriString) else { return nil }
        return url.standardizedFileURL
    }

    public func loadFolder(
        root: LibraryRoot,
        relativePath: String
    ) throws -> LibraryFolderState {
        guard let rootURL = rootFolderURL(for: root) else {
            throw LibraryRepositoryError.unableToOpenFolder
        }
        let targetURL = resolveFolderURL(rootURL: rootURL, relativePath: relativePath)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: targetURL.path, isDirectory: &isDir), isDir.boolValue else {
            throw LibraryRepositoryError.folderNoLongerAvailable
        }
        let children: [URL]
        do {
            children = try FileManager.default.contentsOfDirectory(
                at: targetURL,
                includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
                options: []
            )
        } catch {
            throw LibraryRepositoryError.unableToOpenFolder
        }

        var folders: [LibraryFolderEntry] = []
        var books: [LibraryBookEntry] = []

        for child in children {
            let name = child.lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty || name.hasPrefix(".") {
                continue
            }
            var childIsDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: child.path, isDirectory: &childIsDir) else {
                continue
            }
            if childIsDir.boolValue {
                let folderPath = relativePath.isEmpty ? name : "\(relativePath)/\(name)"
                folders.append(
                    LibraryFolderEntry(
                        id: libraryFolderId(root: root, relativePath: folderPath),
                        relativePath: folderPath,
                        name: name
                    )
                )
            } else {
                guard let docType = DocumentResolver.supportedTypeFromName(name) else {
                    continue
                }
                let lastDot = name.lastIndex(of: ".")
                var title: String
                if let lastDot {
                    let stem = String(name[..<lastDot]).trimmingCharacters(in: .whitespacesAndNewlines)
                    title = stem.isEmpty ? name : stem
                } else {
                    title = name
                }
                let uri = child.standardizedFileURL.absoluteString
                books.append(
                    LibraryBookEntry(
                        id: uri,
                        uriString: uri,
                        fileName: name,
                        title: title,
                        type: docType
                    )
                )
            }
        }

        folders.sort { NaturalSort.compare($0.name, $1.name) < 0 }
        books.sort { NaturalSort.compare($0.title, $1.title) < 0 }

        return LibraryFolderState(
            root: root,
            currentRelativePath: relativePath,
            pathSegments: buildPathSegments(root: root, relativePath: relativePath),
            folders: folders,
            books: books
        )
    }

    public func deleteFolder(
        root: LibraryRoot,
        relativePath: String
    ) -> Bool {
        guard !relativePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let rootURL = rootFolderURL(for: root) else {
            return false
        }
        let target = resolveFolderURL(rootURL: rootURL, relativePath: relativePath)
        guard target.standardizedFileURL.path.hasPrefix(rootURL.standardizedFileURL.path + "/") else {
            return false
        }
        return (try? FileManager.default.removeItem(at: target)) != nil
    }

    public func deleteBook(uriString: String) -> Bool {
        guard let url = URL(string: uriString), url.isFileURL else { return false }
        return (try? FileManager.default.removeItem(at: url)) != nil
    }

    public func renameFolder(
        root: LibraryRoot,
        relativePath: String,
        newName: String
    ) -> Bool {
        let cleanName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty,
              let rootURL = rootFolderURL(for: root) else {
            return false
        }
        let source = resolveFolderURL(rootURL: rootURL, relativePath: relativePath)
        let destination = source.deletingLastPathComponent().appendingPathComponent(cleanName)
        do {
            try FileManager.default.moveItem(at: source, to: destination)
            return true
        } catch {
            return false
        }
    }

    public func renameBook(
        root: LibraryRoot?,
        relativePath: String,
        book: LibraryBookEntry,
        newTitle: String
    ) -> Bool {
        let cleanTitle = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty,
              let sourceURL = URL(string: book.uriString), sourceURL.isFileURL else {
            return false
        }
        let originalExt: String
        if let dot = book.fileName.lastIndex(of: ".") {
            originalExt = String(book.fileName[book.fileName.index(after: dot)...])
        } else {
            originalExt = ""
        }
        let targetName: String
        if !originalExt.isEmpty && !cleanTitle.lowercased().hasSuffix("." + originalExt.lowercased()) {
            targetName = "\(cleanTitle).\(originalExt)"
        } else {
            targetName = cleanTitle
        }
        let destination = sourceURL.deletingLastPathComponent().appendingPathComponent(targetName)
        do {
            try FileManager.default.moveItem(at: sourceURL, to: destination)
            return true
        } catch {
            return false
        }
    }

    public func renameTextDocument(
        roots: [LibraryRoot],
        currentRoot: LibraryRoot?,
        currentRelativePath: String,
        document: ReaderDocument,
        newTitle: String
    ) -> ReaderDocument? {
        guard let targetName = targetTextFileName(newTitle),
              let fileURL = document.fileURL, fileURL.isFileURL else {
            return nil
        }
        let currentName = fileURL.lastPathComponent
        let destination = fileURL.deletingLastPathComponent().appendingPathComponent(targetName)
        if currentName == targetName {
            return ReaderDocument(
                uriString: destination.standardizedFileURL.absoluteString,
                title: targetName.strippingTextExtension,
                type: .txt,
                localFilePath: destination.path
            )
        }
        do {
            try FileManager.default.moveItem(at: fileURL, to: destination)
            return ReaderDocument(
                uriString: destination.standardizedFileURL.absoluteString,
                title: targetName.strippingTextExtension,
                type: .txt,
                localFilePath: destination.path
            )
        } catch {
            return nil
        }
    }

    public func createTextNote(
        root: LibraryRoot,
        relativePath: String,
        baseName: String? = nil
    ) -> LibraryBookEntry? {
        guard let rootURL = rootFolderURL(for: root) else { return nil }
        let targetFolder = resolveFolderURL(rootURL: rootURL, relativePath: relativePath)
        let noteName = uniqueNoteName(folderURL: targetFolder, baseName: baseName)
        let fileURL = targetFolder.appendingPathComponent(noteName)
        do {
            try Data().write(to: fileURL, options: .atomic)
        } catch {
            return nil
        }
        let uri = fileURL.standardizedFileURL.absoluteString
        return LibraryBookEntry(
            id: uri,
            uriString: uri,
            fileName: noteName,
            title: noteName.strippingTextExtension,
            type: .txt
        )
    }

    public func findBookLocation(
        roots: [LibraryRoot],
        uriString: String
    ) -> LibraryBookLocation? {
        guard !uriString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let targetURL = URL(string: uriString), targetURL.isFileURL else {
            return nil
        }
        let targetStd = targetURL.standardizedFileURL
        for root in roots {
            guard let rootURL = rootFolderURL(for: root) else { continue }
            let rootStd = rootURL.standardizedFileURL
            let parentDir = targetStd.deletingLastPathComponent()
            let parentPath = parentDir.path
            let rootPath = rootStd.path
            if parentPath == rootPath {
                return LibraryBookLocation(root: root, folderRelativePath: "")
            }
            if parentPath.hasPrefix(rootPath + "/") {
                let rel = String(parentPath.dropFirst(rootPath.count + 1))
                return LibraryBookLocation(root: root, folderRelativePath: rel)
            }
        }
        return nil
    }

    public func readText(_ fileURL: URL) -> String {
        guard let data = try? Data(contentsOf: fileURL) else { return "" }
        return decodeLocalText(data)
    }

    public func readTextLikeDocument(_ document: ReaderDocument) -> String {
        readTextLikeDocumentContent(document).text
    }

    public func readTextLikeDocumentContent(_ document: ReaderDocument) -> TextDocumentContent {
        guard let fileURL = document.fileURL else {
            return TextDocumentContent(text: "")
        }
        switch document.type {
        case .txt, .markdown:
            return TextDocumentContent(text: readText(fileURL))
        case .fb2:
            guard let bytes = try? Data(contentsOf: fileURL) else {
                return TextDocumentContent(text: "")
            }
            let fb2 = LocalTextExtractor.readFb2Document(data: bytes)
            let text = fb2.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : fb2.text
            var titleParts: [String] = []
            if let t = fb2.title?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
                titleParts.append(t)
            }
            if let a = fb2.author?.trimmingCharacters(in: .whitespacesAndNewlines), !a.isEmpty {
                titleParts.append(a)
            }
            let joinedTitle = titleParts.isEmpty ? nil : titleParts.joined(separator: " - ")
            return TextDocumentContent(text: text, title: joinedTitle)
        case .epub, .pdf, .zip, .archive:
            return TextDocumentContent(text: "")
        }
    }

    public func saveText(fileURL: URL, text: String) -> Bool {
        do {
            guard let data = text.data(using: .utf8) else { return false }
            try data.write(to: fileURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    public func targetTextFileName(_ rawTitle: String) -> String? {
        var clean = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        var mapped = ""
        for ch in clean {
            mapped.append(invalidFileNameCharacters.contains(ch) ? " " : ch)
        }
        clean = mapped.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty {
            return nil
        }
        if clean.lowercased().hasSuffix(".txt") {
            return clean
        }
        return "\(clean).txt"
    }

    public func resolveFolderURL(rootURL: URL, relativePath: String) -> URL {
        let rootStd = rootURL.standardizedFileURL
        let trimmed = relativePath.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return rootStd }
        var current = rootStd
        for segment in trimmed.split(separator: "/") where !segment.isEmpty {
            current = current.appendingPathComponent(String(segment))
        }
        return current.standardizedFileURL
    }

    private func buildPathSegments(
        root: LibraryRoot,
        relativePath: String
    ) -> [LibraryPathSegment] {
        var segments: [LibraryPathSegment] = [
            LibraryPathSegment(relativePath: "", name: root.name)
        ]
        let trimmed = relativePath.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return segments }
        var running = ""
        for name in trimmed.split(separator: "/") where !name.isEmpty {
            running = running.isEmpty ? String(name) : "\(running)/\(name)"
            segments.append(LibraryPathSegment(relativePath: running, name: String(name)))
        }
        return segments
    }

    private func uniqueNoteName(folderURL: URL, baseName: String? = nil) -> String {
        let existingNames: Set<String>
        if let contents = try? FileManager.default.contentsOfDirectory(atPath: folderURL.path) {
            existingNames = Set(contents.map { $0.lowercased() })
        } else {
            existingNames = []
        }

        var cleanBase = "Note"
        if let baseName,
           let target = targetTextFileName(baseName) {
            let stem: String
            if target.lowercased().hasSuffix(".txt") {
                stem = String(target.dropLast(4)).trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                stem = target
            }
            if !stem.isEmpty {
                cleanBase = stem
            }
        }

        for index in 0..<1000 {
            let name = index == 0 ? "\(cleanBase).txt" : "\(cleanBase) \(index + 1).txt"
            if !existingNames.contains(name.lowercased()) {
                return name
            }
        }
        let timestamp = Int64(Date().timeIntervalSince1970 * 1000.0)
        return "\(cleanBase) \(timestamp).txt"
    }
}

private extension String {
    var strippingTextExtension: String {
        if lowercased().hasSuffix(".txt") {
            let stem = String(dropLast(4)).trimmingCharacters(in: .whitespacesAndNewlines)
            return stem.isEmpty ? self : stem
        }
        return self
    }
}
