// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

private let zipEntryUriSeparator = "#areadaZipEntry="

public struct ZipBookEntry: Equatable, Hashable, Sendable, Codable {
    public var archiveUriString: String
    public var entryName: String
    public var displayName: String
    public var type: DocumentType
    public var isArchiveEntry: Bool

    public var uriString: String {
        if isArchiveEntry {
            return archiveBookUriString(archiveUriString: archiveUriString, entryName: entryName)
        } else {
            return zipBookUriString(archiveUriString: archiveUriString, entryName: entryName)
        }
    }

    public var title: String {
        let base = displayName.split(separator: "/").last.map(String.init) ?? displayName
        if let dot = base.lastIndex(of: ".") {
            let stem = String(base[..<dot]).trimmingCharacters(in: .whitespacesAndNewlines)
            return stem.isEmpty ? base : stem
        }
        return base.isEmpty ? displayName : base
    }

    public init(
        archiveUriString: String,
        entryName: String,
        displayName: String,
        type: DocumentType,
        isArchiveEntry: Bool = false
    ) {
        self.archiveUriString = archiveUriString
        self.entryName = entryName
        self.displayName = displayName
        self.type = type
        self.isArchiveEntry = isArchiveEntry
    }
}

public struct ZipBookReference: Equatable, Hashable, Sendable {
    public var archiveUriString: String
    public var entryName: String

    public init(archiveUriString: String, entryName: String) {
        self.archiveUriString = archiveUriString
        self.entryName = entryName
    }
}

private func formURLEncode(_ value: String) -> String {
    value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? value
}

private func formURLDecode(_ value: String) -> String {
    value.removingPercentEncoding ?? value
}

public func zipBookUriString(archiveUriString: String, entryName: String) -> String {
    archiveUriString + zipEntryUriSeparator + formURLEncode(entryName)
}

public func parseZipBookUriString(_ uriString: String) -> ZipBookReference? {
    guard let range = uriString.range(of: zipEntryUriSeparator, options: .backwards) else {
        return nil
    }
    let archiveUriString = String(uriString[..<range.lowerBound])
    let encodedEntry = String(uriString[range.upperBound...])
    let entryName = formURLDecode(encodedEntry)
    guard !archiveUriString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          !entryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        return nil
    }
    return ZipBookReference(archiveUriString: archiveUriString, entryName: entryName)
}

private let archiveEntryUriSeparator = "#areadaArchiveEntry="

public func archiveBookUriString(archiveUriString: String, entryName: String) -> String {
    archiveUriString + archiveEntryUriSeparator + formURLEncode(entryName)
}

public func parseArchiveBookUriString(_ uriString: String) -> ZipBookReference? {
    guard let range = uriString.range(of: archiveEntryUriSeparator, options: .backwards) else {
        return nil
    }
    let archiveUriString = String(uriString[..<range.lowerBound])
    let encodedEntry = String(uriString[range.upperBound...])
    let entryName = formURLDecode(encodedEntry)
    guard !archiveUriString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          !entryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        return nil
    }
    return ZipBookReference(archiveUriString: archiveUriString, entryName: entryName)
}

public func safeZipEntryName(_ rawName: String?) -> String? {
    guard var normalized = rawName else { return nil }
    normalized = normalized
        .replacingOccurrences(of: "\\", with: "/")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    if normalized.isEmpty || normalized.hasPrefix("/") || normalized.contains("\0") {
        return nil
    }
    let parts = normalized.split(separator: "/")
        .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
    if parts.isEmpty || parts.contains("..") {
        return nil
    }
    if parts[0].caseInsensitiveCompare("__MACOSX") == .orderedSame {
        return nil
    }
    let fileName = parts[parts.count - 1]
    if fileName.caseInsensitiveCompare(".DS_Store") == .orderedSame
        || fileName.caseInsensitiveCompare("Thumbs.db") == .orderedSame {
        return nil
    }
    return parts.joined(separator: "/")
}

public func supportedZipEntryType(_ entryName: String) -> DocumentType? {
    let lowerName = entryName.lowercased()
    if lowerName.hasSuffix(".epub") { return .epub }
    if lowerName.hasSuffix(".pdf") { return .pdf }
    if lowerName.hasSuffix(".txt") { return .txt }
    if lowerName.hasSuffix(".fb2") { return .fb2 }
    return nil
}

public enum ZipBookContainer {
    public static func listSupportedEntries(archiveURL: URL) throws -> [ZipBookEntry] {
        let archiveUriString = archiveURL.absoluteString
        return try archiveURL.withUnsafeFileSystemRepresentation { pathPtr in
            guard let pathPtr else {
                throw ArchiveContainerError.openFailed("Could not open ZIP file.")
            }
            let entries = try ZipArchiveReader.listEntries(path: String(cString: pathPtr))
            var supported: [ZipBookEntry] = []
            for entry in entries {
                guard !entry.isDirectory, let entryName = safeZipEntryName(entry.name) else {
                    continue
                }
                if let type = supportedZipEntryType(entryName) {
                    supported.append(
                        ZipBookEntry(
                            archiveUriString: archiveUriString,
                            entryName: entryName,
                            displayName: entryName,
                            type: type,
                            isArchiveEntry: false
                        )
                    )
                }
            }
            return supported
        }
    }

    public static func extractEntry(
        entry: ZipBookEntry,
        cacheDirectory: URL
    ) throws -> ReaderDocument {
        guard let archiveURL = URL(string: entry.archiveUriString) else {
            throw ArchiveContainerError.openFailed("Could not open ZIP file.")
        }
        let targetDir = cacheDirectory.appendingPathComponent("zip-books", isDirectory: true)
        try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
        let lowerExt = entry.displayName.lowercased().split(separator: ".").last.map(String.init) ?? ""
        let ext: String
        switch lowerExt {
        case "epub", "pdf", "txt", "fb2": ext = lowerExt
        default: ext = "book"
        }
        let target = targetDir.appendingPathComponent("\(archiveStableFileName(entry.uriString)).\(ext)")

        do {
            let data = try ZipArchiveReader.readEntryData(archiveURL: archiveURL, entryName: entry.entryName)
            try data.write(to: target, options: .atomic)
            return ReaderDocument(
                uriString: entry.uriString,
                title: entry.title,
                type: entry.type,
                localFilePath: target.path
            )
        } catch {
            throw ArchiveContainerError.extractFailed("Could not open selected file from ZIP.")
        }
    }
}

public enum ArchiveContainerError: Error, LocalizedError {
    case unsupportedFormat
    case openFailed(String)
    case extractFailed(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedFormat: return "Unsupported archive format."
        case .openFailed(let msg), .extractFailed(let msg): return msg
        }
    }
}

public enum ArchiveBookContainer {
    public static func listSupportedEntries(archiveURL: URL) throws -> [ZipBookEntry] {
        let name = archiveURL.lastPathComponent.lowercased()
        let archiveUriString = archiveURL.absoluteString

        if name.hasSuffix(".tar.gz") || name.hasSuffix(".tgz") {
            let raw = try ArchiveReader.readArchive(url: archiveURL, format: .tarGz)
            return parseTarEntries(raw, archiveUriString: archiveUriString)
        } else if name.hasSuffix(".tar.bz2") || name.hasSuffix(".tbz2") {
            let raw = try ArchiveReader.readArchive(url: archiveURL, format: .tarBz2)
            return parseTarEntries(raw, archiveUriString: archiveUriString)
        } else if name.hasSuffix(".tar.xz") || name.hasSuffix(".txz") {
            let raw = try ArchiveReader.readArchive(url: archiveURL, format: .tarXz)
            return parseTarEntries(raw, archiveUriString: archiveUriString)
        } else if name.hasSuffix(".tar") {
            let raw = try ArchiveReader.readArchive(url: archiveURL, format: .tar)
            return parseTarEntries(raw, archiveUriString: archiveUriString)
        } else if name.hasSuffix(".bz2") {
            return listSingleCompressedEntry(name: name, suffix: ".bz2", archiveUriString: archiveUriString)
        } else if name.hasSuffix(".gz") {
            return listSingleCompressedEntry(name: name, suffix: ".gz", archiveUriString: archiveUriString)
        } else if name.hasSuffix(".xz") {
            return listSingleCompressedEntry(name: name, suffix: ".xz", archiveUriString: archiveUriString)
        } else if name.hasSuffix(".7z") {
            let entries = try SevenZipReader.listEntries(url: archiveURL)
            var supported: [ZipBookEntry] = []
            for entry in entries {
                guard !entry.isDirectory, let entryName = safeZipEntryName(entry.name) else { continue }
                if let type = supportedZipEntryType(entryName) {
                    supported.append(
                        ZipBookEntry(
                            archiveUriString: archiveUriString,
                            entryName: entryName,
                            displayName: entryName,
                            type: type,
                            isArchiveEntry: true
                        )
                    )
                }
            }
            return supported
        } else {
            throw ArchiveContainerError.unsupportedFormat
        }
    }

    public static func extractEntry(
        entry: ZipBookEntry,
        cacheDirectory: URL
    ) throws -> ReaderDocument {
        guard let archiveURL = URL(string: entry.archiveUriString) else {
            throw ArchiveContainerError.openFailed("Could not open archive file.")
        }
        let name = archiveURL.lastPathComponent.lowercased()
        let targetDir = cacheDirectory.appendingPathComponent("archive-books", isDirectory: true)
        try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
        let lowerExt = entry.displayName.lowercased().split(separator: ".").last.map(String.init) ?? ""
        let ext: String
        switch lowerExt {
        case "epub", "pdf", "txt", "fb2": ext = lowerExt
        default: ext = "book"
        }
        let target = targetDir.appendingPathComponent("\(archiveStableFileName(entry.uriString)).\(ext)")

        if name.hasSuffix(".7z") {
            let entries = try SevenZipReader.listEntries(url: archiveURL)
            guard let match = entries.first(where: { !$0.isDirectory && safeZipEntryName($0.name) == entry.entryName }) else {
                throw ArchiveContainerError.extractFailed("Could not open selected file from archive.")
            }
            let data = try SevenZipReader.readEntryData(url: archiveURL, entryIndex: match.index)
            try data.write(to: target, options: .atomic)
            return ReaderDocument(uriString: entry.uriString, title: entry.title, type: entry.type, localFilePath: target.path)
        }

        if name.hasSuffix(".gz") && !name.hasSuffix(".tar.gz") && !name.hasSuffix(".tgz") {
            let data = try ArchiveReader.readArchive(url: archiveURL, format: .gz)
            try data.write(to: target, options: .atomic)
            return ReaderDocument(uriString: entry.uriString, title: entry.title, type: entry.type, localFilePath: target.path)
        }
        if name.hasSuffix(".bz2") && !name.hasSuffix(".tar.bz2") && !name.hasSuffix(".tbz2") {
            let data = try ArchiveReader.readArchive(url: archiveURL, format: .bz2)
            try data.write(to: target, options: .atomic)
            return ReaderDocument(uriString: entry.uriString, title: entry.title, type: entry.type, localFilePath: target.path)
        }
        if name.hasSuffix(".xz") && !name.hasSuffix(".tar.xz") && !name.hasSuffix(".txz") {
            let data = try ArchiveReader.readArchive(url: archiveURL, format: .xz)
            try data.write(to: target, options: .atomic)
            return ReaderDocument(uriString: entry.uriString, title: entry.title, type: entry.type, localFilePath: target.path)
        }

        let format: ArchiveReader.Format
        if name.hasSuffix(".tar.gz") || name.hasSuffix(".tgz") {
            format = .tarGz
        } else if name.hasSuffix(".tar.bz2") || name.hasSuffix(".tbz2") {
            format = .tarBz2
        } else if name.hasSuffix(".tar.xz") || name.hasSuffix(".txz") {
            format = .tarXz
        } else if name.hasSuffix(".tar") {
            format = .tar
        } else {
            throw ArchiveContainerError.unsupportedFormat
        }

        let raw = try ArchiveReader.readArchive(url: archiveURL, format: format)
        let entries = try ArchiveReader.parseTar(raw)
        guard let match = entries.first(where: { !$0.isDirectory && safeZipEntryName($0.name) == entry.entryName }) else {
            throw ArchiveContainerError.extractFailed("Could not open selected file from archive.")
        }
        try match.data.write(to: target, options: .atomic)
        return ReaderDocument(uriString: entry.uriString, title: entry.title, type: entry.type, localFilePath: target.path)
    }

    private static func parseTarEntries(
        _ raw: Data,
        archiveUriString: String
    ) -> [ZipBookEntry] {
        guard let entries = try? ArchiveReader.parseTar(raw) else {
            return []
        }
        var supported: [ZipBookEntry] = []
        for entry in entries {
            guard !entry.isDirectory, let entryName = safeZipEntryName(entry.name) else {
                continue
            }
            if let type = supportedZipEntryType(entryName) {
                supported.append(
                    ZipBookEntry(
                        archiveUriString: archiveUriString,
                        entryName: entryName,
                        displayName: entryName,
                        type: type,
                        isArchiveEntry: true
                    )
                )
            }
        }
        return supported
    }

    private static func listSingleCompressedEntry(
        name: String,
        suffix: String,
        archiveUriString: String
    ) -> [ZipBookEntry] {
        var innerName = name
        if innerName.hasSuffix(suffix) {
            innerName = String(innerName.dropLast(suffix.count))
        }
        if innerName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            innerName = "extracted"
        }
        guard let type = supportedZipEntryType(innerName) else {
            return []
        }
        return [
            ZipBookEntry(
                archiveUriString: archiveUriString,
                entryName: innerName,
                displayName: innerName,
                type: type,
                isArchiveEntry: true
            )
        ]
    }
}
