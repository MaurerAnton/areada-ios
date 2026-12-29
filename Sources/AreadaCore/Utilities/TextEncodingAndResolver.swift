// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

public func decodeLocalText(_ bytes: Data) -> String {
    guard !bytes.isEmpty else {
        return ""
    }

    if bytes.starts(with: [0xEF, 0xBB, 0xBF]) {
        let slice = bytes.dropFirst(3)
        return String(data: slice, encoding: .utf8) ?? String(data: slice, encoding: .utf16) ?? ""
    }
    if bytes.starts(with: [0xFF, 0xFE]) {
        let slice = bytes.dropFirst(2)
        return String(data: slice, encoding: .utf16LittleEndian) ?? String(data: slice, encoding: .utf8) ?? ""
    }
    if bytes.starts(with: [0xFE, 0xFF]) {
        let slice = bytes.dropFirst(2)
        return String(data: slice, encoding: .utf16BigEndian) ?? String(data: slice, encoding: .utf8) ?? ""
    }
    if looksLikeUTF16(bytes, zeroIndexParity: 1) {
        return String(data: bytes, encoding: .utf16LittleEndian) ?? String(data: bytes, encoding: .utf8) ?? ""
    }
    if looksLikeUTF16(bytes, zeroIndexParity: 0) {
        return String(data: bytes, encoding: .utf16BigEndian) ?? String(data: bytes, encoding: .utf8) ?? ""
    }
    if let utf8 = String(data: bytes, encoding: .utf8) {
        return utf8
    }
    return String(data: bytes, encoding: .isoLatin1) ?? ""
}

private func looksLikeUTF16(_ bytes: Data, zeroIndexParity: Int) -> Bool {
    let sampleSize = min(bytes.count, 128)
    if sampleSize < 8 {
        return false
    }
    var zeros = 0
    var checked = 0
    bytes.withUnsafeBytes { raw in
        guard let ptr = raw.bindMemory(to: UInt8.self).baseAddress else { return }
        for index in 0..<sampleSize {
            if index % 2 == zeroIndexParity {
                checked += 1
                if ptr[index] == 0 {
                    zeros += 1
                }
            }
        }
    }
    return checked > 0 && zeros >= checked / 2 && zeros >= 3
}

public enum DocumentResolver {
    public static func detectSupportedType(mimeType: String?, name: String) -> DocumentType? {
        let normalizedMime = mimeType?
            .split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false)
            .first
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        let lowerName = name.lowercased()

        if normalizedMime == "application/epub+zip"
            || normalizedMime == "application/x-epub"
            || normalizedMime == "application/epub"
            || lowerName.hasSuffix(".epub") {
            return .epub
        }
        if normalizedMime == "application/pdf" || lowerName.hasSuffix(".pdf") {
            return .pdf
        }
        if normalizedMime == "text/plain" || lowerName.hasSuffix(".txt") {
            return .txt
        }
        if normalizedMime == "application/x-fictionbook+xml"
            || normalizedMime == "application/fb2+xml"
            || lowerName.hasSuffix(".fb2")
            || lowerName.hasSuffix(".fb2.zip")
            || lowerName.hasSuffix(".fbz") {
            return .fb2
        }
        if normalizedMime == "text/markdown"
            || normalizedMime == "text/x-markdown"
            || lowerName.hasSuffix(".md")
            || lowerName.hasSuffix(".markdown") {
            return .markdown
        }
        if normalizedMime == "application/zip"
            || normalizedMime == "application/x-zip-compressed"
            || lowerName.hasSuffix(".zip") {
            return .zip
        }
        if normalizedMime == "application/x-7z-compressed"
            || normalizedMime == "application/x-tar"
            || normalizedMime == "application/x-bzip2"
            || normalizedMime == "application/x-xz"
            || normalizedMime == "application/x-rar-compressed"
            || normalizedMime == "application/gzip"
            || lowerName.hasSuffix(".7z")
            || lowerName.hasSuffix(".tar")
            || lowerName.hasSuffix(".tar.gz")
            || lowerName.hasSuffix(".tgz")
            || lowerName.hasSuffix(".tar.bz2")
            || lowerName.hasSuffix(".tbz2")
            || lowerName.hasSuffix(".tar.xz")
            || lowerName.hasSuffix(".txz")
            || lowerName.hasSuffix(".rar")
            || lowerName.hasSuffix(".gz")
            || lowerName.hasSuffix(".bz2")
            || lowerName.hasSuffix(".xz") {
            return .archive
        }
        return nil
    }

    public static func supportedTypeFromName(_ name: String) -> DocumentType? {
        let lowerName = name.lowercased()
        if lowerName.hasSuffix(".epub") { return .epub }
        if lowerName.hasSuffix(".pdf") { return .pdf }
        if lowerName.hasSuffix(".txt") { return .txt }
        if lowerName.hasSuffix(".md") || lowerName.hasSuffix(".markdown") { return .markdown }
        if lowerName.hasSuffix(".fb2") || lowerName.hasSuffix(".fb2.zip") || lowerName.hasSuffix(".fbz") {
            return .fb2
        }
        if lowerName.hasSuffix(".zip") { return .zip }
        if lowerName.hasSuffix(".7z")
            || lowerName.hasSuffix(".tar")
            || lowerName.hasSuffix(".tar.gz")
            || lowerName.hasSuffix(".tgz")
            || lowerName.hasSuffix(".tar.bz2")
            || lowerName.hasSuffix(".tbz2")
            || lowerName.hasSuffix(".tar.xz")
            || lowerName.hasSuffix(".txz")
            || lowerName.hasSuffix(".rar")
            || lowerName.hasSuffix(".gz")
            || lowerName.hasSuffix(".bz2")
            || lowerName.hasSuffix(".xz") {
            return .archive
        }
        return nil
    }

    public static func resolve(fileURL: URL) throws -> ReaderDocument {
        let displayName: String
        if fileURL.isFileURL {
            let last = fileURL.lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
            displayName = last.isEmpty ? "Untitled" : last
        } else {
            let last = fileURL.lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
            displayName = last.isEmpty ? "Untitled" : last
        }

        guard let docType = detectSupportedType(mimeType: nil, name: displayName) else {
            throw DocumentResolverError.unsupportedFileType
        }
        let lastDot = displayName.lastIndex(of: ".")
        let rawTitle: String
        if let lastDot {
            let stem = String(displayName[..<lastDot]).trimmingCharacters(in: .whitespacesAndNewlines)
            rawTitle = stem.isEmpty ? displayName : stem
        } else {
            rawTitle = displayName
        }
        return ReaderDocument(
            uriString: fileURL.absoluteString,
            title: rawTitle,
            type: docType
        )
    }
}

public enum DocumentResolverError: Error, LocalizedError {
    case unsupportedFileType

    public var errorDescription: String? {
        switch self {
        case .unsupportedFileType:
            return "Only EPUB, PDF, TXT, FB2, and archive files are supported."
        }
    }
}
