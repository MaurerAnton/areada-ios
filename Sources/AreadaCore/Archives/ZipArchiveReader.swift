// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

public struct ZipEntryMetadata: Equatable, Sendable {
    public var name: String
    public var isDirectory: Bool
    public var compressionMethod: UInt16
    public var compressedSize: UInt64
    public var uncompressedSize: UInt64
    public var localHeaderOffset: UInt64
    public var crc32: UInt32

    public init(
        name: String,
        isDirectory: Bool,
        compressionMethod: UInt16,
        compressedSize: UInt64,
        uncompressedSize: UInt64,
        localHeaderOffset: UInt64,
        crc32: UInt32
    ) {
        self.name = name
        self.isDirectory = isDirectory
        self.compressionMethod = compressionMethod
        self.compressedSize = compressedSize
        self.uncompressedSize = uncompressedSize
        self.localHeaderOffset = localHeaderOffset
        self.crc32 = crc32
    }
}

public enum ZipArchiveError: Error, LocalizedError {
    case invalidArchive
    case entryNotFound(String)
    case unsupportedCompression(UInt16)
    case corruptEntry

    public var errorDescription: String? {
        switch self {
        case .invalidArchive: return "Invalid ZIP archive."
        case .entryNotFound(let name): return "ZIP entry not found: \(name)"
        case .unsupportedCompression(let m): return "Unsupported ZIP compression method \(m)."
        case .corruptEntry: return "Corrupt ZIP entry."
        }
    }
}

public enum ZipArchiveReader {
    private static let eocdSignature: UInt32 = 0x06054b50
    private static let zip64EocdLocatorSignature: UInt32 = 0x07064b50
    private static let zip64EocdSignature: UInt32 = 0x06064b50
    private static let centralDirSignature: UInt32 = 0x02014b50
    private static let localHeaderSignature: UInt32 = 0x04034b50

    public static func listEntries(path: String) throws -> [ZipEntryMetadata] {
        guard let handle = FileHandle(forReadingAtPath: path) else {
            throw ZipArchiveError.invalidArchive
        }
        defer { try? handle.close() }
        let fileSize = (try? handle.seekToEnd()) ?? 0
        return try listEntries(handle: handle, fileSize: UInt64(fileSize))
    }

    public static func listEntries(data: Data) throws -> [ZipEntryMetadata] {
        let handle = FileHandle(data: data)
        defer { try? handle.close() }
        return try listEntries(handle: handle, fileSize: UInt64(data.count))
    }

    public static func readEntryData(archiveURL: URL, entryName: String) throws -> Data {
        guard archiveURL.isFileURL, let handle = FileHandle(forReadingAtPath: archiveURL.path) else {
            throw ZipArchiveError.invalidArchive
        }
        defer { try? handle.close() }
        let fileSize = (try? handle.seekToEnd()) ?? 0
        let entries = try listEntries(handle: handle, fileSize: UInt64(fileSize))
        guard let entry = entries.first(where: { $0.name == entryName || $0.name.lowercased() == entryName.lowercased() }) else {
            throw ZipArchiveError.entryNotFound(entryName)
        }
        return try extractEntry(handle: handle, fileSize: UInt64(fileSize), entry: entry)
    }

    public static func readEntryData(zipData: Data, entryName: String) throws -> Data {
        let handle = FileHandle(data: zipData)
        defer { try? handle.close() }
        let fileSize = UInt64(zipData.count)
        let entries = try listEntries(handle: handle, fileSize: fileSize)
        guard let entry = entries.first(where: { $0.name == entryName || $0.name.lowercased() == entryName.lowercased() }) else {
            throw ZipArchiveError.entryNotFound(entryName)
        }
        return try extractEntry(handle: handle, fileSize: fileSize, entry: entry)
    }

    private static func readU16(_ data: Data, _ offset: Int) -> UInt16 {
        guard offset + 2 <= data.count else { return 0 }
        return UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readU32(_ data: Data, _ offset: Int) -> UInt32 {
        guard offset + 4 <= data.count else { return 0 }
        return UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }

    private static func readU64(_ data: Data, _ offset: Int) -> UInt64 {
        let lo = UInt64(readU32(data, offset))
        let hi = UInt64(readU32(data, offset + 4))
        return lo | (hi << 32)
    }

    private static func listEntries(handle: FileHandle, fileSize: UInt64) throws -> [ZipEntryMetadata] {
        guard fileSize >= 22 else { throw ZipArchiveError.invalidArchive }
        let tailSize = Int(min(fileSize, 65557))
        try handle.seek(toOffset: fileSize - UInt64(tailSize))
        let tailData = try handle.read(upToCount: tailSize) ?? Data()
        guard tailData.count >= 22 else { throw ZipArchiveError.invalidArchive }

        var eocdOffset: Int? = nil
        var idx = tailData.count - 22
        while idx >= 0 {
            if readU32(tailData, idx) == eocdSignature {
                let commentLen = Int(readU16(tailData, idx + 20))
                if idx + 22 + commentLen <= tailData.count {
                    eocdOffset = idx
                    break
                }
            }
            idx -= 1
        }
        guard let eocd = eocdOffset else { throw ZipArchiveError.invalidArchive }

        var totalEntries = Int(readU16(tailData, eocd + 10))
        var cdSize = UInt64(readU32(tailData, eocd + 12))
        var cdOffset = UInt64(readU32(tailData, eocd + 16))

        let eocdFileOffset = fileSize - UInt64(tailSize) + UInt64(eocd)
        if eocdFileOffset >= 20 && tailSize - eocd >= 20 {
            let locIndex = eocd - 20
            if readU32(tailData, locIndex) == zip64EocdLocatorSignature {
                let zip64EocdOffset = readU64(tailData, locIndex + 8)
                let zip64TotalDisks = readU32(tailData, locIndex + 16)
                if zip64TotalDisks <= 1, zip64EocdOffset + 56 <= fileSize {
                    try handle.seek(toOffset: zip64EocdOffset)
                    if let z64 = try handle.read(upToCount: 56), z64.count == 56,
                       readU32(z64, 0) == zip64EocdSignature {
                        totalEntries = Int(readU64(z64, 32))
                        cdSize = readU64(z64, 40)
                        cdOffset = readU64(z64, 48)
                    }
                }
            }
        }

        guard cdOffset <= fileSize, cdOffset + cdSize <= fileSize else {
            throw ZipArchiveError.invalidArchive
        }
        try handle.seek(toOffset: cdOffset)
        let cdData = try handle.read(upToCount: Int(cdSize)) ?? Data()
        guard cdData.count >= 46 else { throw ZipArchiveError.invalidArchive }

        var entries: [ZipEntryMetadata] = []
        entries.reserveCapacity(totalEntries)
        var pos = 0
        while pos + 46 <= cdData.count && entries.count < max(totalEntries, 100_000) {
            guard readU32(cdData, pos) == centralDirSignature else { break }
            let flags = readU16(cdData, pos + 8)
            let method = readU16(cdData, pos + 10)
            let crc = readU32(cdData, pos + 16)
            var compSize = UInt64(readU32(cdData, pos + 20))
            var uncompSize = UInt64(readU32(cdData, pos + 24))
            let nameLen = Int(readU16(cdData, pos + 28))
            let extraLen = Int(readU16(cdData, pos + 30))
            let commentLen = Int(readU16(cdData, pos + 32))
            var localOffset = UInt64(readU32(cdData, pos + 42))

            let nameStart = pos + 46
            let extraStart = nameStart + nameLen
            let nextPos = extraStart + extraLen + commentLen
            guard nextPos <= cdData.count else { break }

            let nameData = cdData.subdata(in: nameStart..<extraStart)
            let utf8Name = String(data: nameData, encoding: .utf8)
            let cp437Name = String(data: nameData, encoding: .isoLatin1)
            let name = utf8Name ?? cp437Name ?? ""

            if compSize == 0xFFFF_FFFF || uncompSize == 0xFFFF_FFFF || localOffset == 0xFFFF_FFFF {
                parseZip64Extra(
                    extraData: cdData.subdata(in: extraStart..<(extraStart + extraLen)),
                    uncompSize: &uncompSize,
                    compSize: &compSize,
                    localOffset: &localOffset
                )
            }

            let isDir = name.hasSuffix("/") || ((flags & 0x800) == 0 && compSize == 0 && uncompSize == 0 && name.hasSuffix("\\"))
            entries.append(
                ZipEntryMetadata(
                    name: name.replacingOccurrences(of: "\\", with: "/"),
                    isDirectory: isDir,
                    compressionMethod: method,
                    compressedSize: compSize,
                    uncompressedSize: uncompSize,
                    localHeaderOffset: localOffset,
                    crc32: crc
                )
            )
            pos = nextPos
        }
        return entries
    }

    private static func parseZip64Extra(
        extraData: Data,
        uncompSize: inout UInt64,
        compSize: inout UInt64,
        localOffset: inout UInt64
    ) {
        var pos = 0
        while pos + 4 <= extraData.count {
            let tag = readU16(extraData, pos)
            let size = Int(readU16(extraData, pos + 2))
            let bodyStart = pos + 4
            guard bodyStart + size <= extraData.count else { break }
            if tag == 0x0001 {
                var cursor = bodyStart
                if uncompSize == 0xFFFF_FFFF, cursor + 8 <= bodyStart + size {
                    uncompSize = readU64(extraData, cursor)
                    cursor += 8
                }
                if compSize == 0xFFFF_FFFF, cursor + 8 <= bodyStart + size {
                    compSize = readU64(extraData, cursor)
                    cursor += 8
                }
                if localOffset == 0xFFFF_FFFF, cursor + 8 <= bodyStart + size {
                    localOffset = readU64(extraData, cursor)
                }
                return
            }
            pos = bodyStart + size
        }
    }

    private static func extractEntry(
        handle: FileHandle,
        fileSize: UInt64,
        entry: ZipEntryMetadata
    ) throws -> Data {
        guard entry.localHeaderOffset + 30 <= fileSize else {
            throw ZipArchiveError.corruptEntry
        }
        try handle.seek(toOffset: entry.localHeaderOffset)
        guard let localHeader = try handle.read(upToCount: 30), localHeader.count == 30 else {
            throw ZipArchiveError.corruptEntry
        }
        guard readU32(localHeader, 0) == localHeaderSignature else {
            throw ZipArchiveError.corruptEntry
        }
        let nameLen = Int(readU16(localHeader, 26))
        let extraLen = Int(readU16(localHeader, 28))
        let dataOffset = entry.localHeaderOffset + 30 + UInt64(nameLen) + UInt64(extraLen)
        guard dataOffset + entry.compressedSize <= fileSize else {
            throw ZipArchiveError.corruptEntry
        }
        try handle.seek(toOffset: dataOffset)
        guard let compressedData = try handle.read(upToCount: Int(entry.compressedSize)) else {
            throw ZipArchiveError.corruptEntry
        }
        let compBytes = [UInt8](compressedData)
        let output: [UInt8]
        switch entry.compressionMethod {
        case 0:
            output = compBytes
        case 8:
            output = try DeflateDecoder.inflateRaw(compBytes, maxOutput: Int(max(entry.uncompressedSize, 1)) * 2 + 1024)
        default:
            throw ZipArchiveError.unsupportedCompression(entry.compressionMethod)
        }
        let data = Data(output)
        return data
    }
}
