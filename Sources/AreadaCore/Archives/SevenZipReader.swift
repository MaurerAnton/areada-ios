// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

public struct SevenZipEntry: Equatable, Sendable {
    public var index: Int
    public var name: String
    public var isDirectory: Bool
    public var size: UInt64
    public var crc32: UInt32
}

public enum SevenZipReaderError: Error, LocalizedError {
    case invalidArchive
    case unsupportedCodec(String)
    case corruptArchive
    case encryptedArchive

    public var errorDescription: String? {
        switch self {
        case .invalidArchive: return "Invalid 7z archive."
        case .unsupportedCodec(let c): return "Unsupported 7z codec: \(c)"
        case .corruptArchive: return "Corrupt 7z archive."
        case .encryptedArchive: return "Encrypted 7z archives are not supported."
        }
    }
}

public enum SevenZipReader {
    private static let signature: [UInt8] = [0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C]

    public static func listEntries(url: URL) throws -> [SevenZipEntry] {
        let data = try Data(contentsOf: url)
        return try parseEntries(data: data)
    }

    public static func readEntryData(url: URL, entryIndex: Int) throws -> Data {
        let data = try Data(contentsOf: url)
        let parsed = try parseArchive(data: data)
        guard entryIndex >= 0, entryIndex < parsed.entries.count else {
            throw SevenZipReaderError.corruptArchive
        }
        let output = try extractAllOutputStreams(data: data, parsed: parsed)
        return output[entryIndex]
    }

    public static func parseEntries(data: Data) throws -> [SevenZipEntry] {
        try parseArchive(data: data).entries
    }

    private struct ParsedMatch {
        var packPos: UInt64 = 0
        var packSizes: [UInt64] = []
        var folderUnpackSizes: [UInt64] = []
        var folders: [FolderInfo] = []
    }

    private struct FolderInfo {
        var coders: [CoderInfo] = []
        var bindPairs: [(inIndex: Int, outIndex: Int)] = []
        var packedIndices: [Int] = []
        var unpackSize: UInt64 = 0
    }

    private struct CoderInfo {
        var codecId: [UInt8]
        var numInStreams: Int
        var numOutStreams: Int
        var properties: [UInt8]
    }

    private struct ParsedStreamsInfo {
        var match: ParsedMatch = ParsedMatch()
        var substreamsSizes: [[UInt64]] = []
    }

    private struct ParsedArchive {
        var entries: [SevenZipEntry]
        var streamsInfo: ParsedStreamsInfo
    }

    private static func parseEntries(data: Data) throws -> [SevenZipEntry] {
        try parseArchive(data: data).entries
    }

    private static func parseArchive(data: Data) throws -> ParsedArchive {
        let bytes = [UInt8](data)
        guard bytes.count >= 32, Array(bytes[0..<6]) == signature else {
            throw SevenZipReaderError.invalidArchive
        }
        let nextHeaderOffset = readU64LE(bytes, 12)
        let nextHeaderSize = readU64LE(bytes, 20)
        guard nextHeaderSize <= 512 * 1024 * 1024 as UInt64 else {
            throw SevenZipReaderError.corruptArchive
        }
        let headerStart = 32 + Int(nextHeaderOffset)
        guard headerStart + Int(nextHeaderSize) <= bytes.count else {
            throw SevenZipReaderError.invalidArchive
        }
        var headerBytes = Array(bytes[headerStart..<(headerStart + Int(nextHeaderSize))])
        if headerBytes.first == 0x17 { // Encoded header
            let streams = try parseStreamsInfo(&headerBytes, pos: 1)
            if !streams.match.packSizes.isEmpty {
                let packPos = 32 + Int(streams.match.packPos)
                let packSize = Int(streams.match.packSizes[0])
                if packPos + packSize <= bytes.count {
                    let packed = Array(bytes[packPos..<(packPos + packSize)])
                    if let decoded = try? decodeFolderData(packed, folder: streams.match.folders[0], unpackSize: streams.match.folderUnpackSizes[0]) {
                        headerBytes = decoded
                    }
                }
            }
        }

        var pos = 0
        let kEnd: UInt8 = 0x00
        let kHeader: UInt8 = 0x01
        let kArchiveProperties: UInt8 = 0x02
        let kAdditionalStreamsInfo: UInt8 = 0x03
        let kMainStreamsInfo: UInt8 = 0x04
        let kFilesInfo: UInt8 = 0x05

        var mainStreams = ParsedStreamsInfo()
        var entries: [SevenZipEntry] = []

        guard pos < headerBytes.count, headerBytes[pos] == kHeader else {
            throw SevenZipReaderError.corruptArchive
        }
        pos += 1

        while pos < headerBytes.count {
            let prop = headerBytes[pos]
            pos += 1
            if prop == kEnd { break }
            switch prop {
            case kMainStreamsInfo:
                mainStreams = try parseStreamsInfo(&headerBytes, pos: pos)
            case kFilesInfo:
                entries = try parseFilesInfo(&headerBytes, pos: &pos, streams: mainStreams)
            case kArchiveProperties:
                try skipArchiveProperties(&headerBytes, pos: &pos)
            case kAdditionalStreamsInfo:
                _ = try parseStreamsInfo(&headerBytes, pos: pos)
                return ParsedArchive(entries: entries, streamsInfo: mainStreams)
            default:
                break
            }
        }

        return ParsedArchive(entries: entries, streamsInfo: mainStreams)
    }

    private static func skipArchiveProperties(_ bytes: inout [UInt8], pos: inout Int) throws {
        while pos < bytes.count {
            let type = bytes[pos]
            pos += 1
            if type == 0x00 { break }
            let size = Int(try readVarInt(&bytes, &pos))
            pos += size
        }
    }

    private static func parseStreamsInfo(_ bytes: inout [UInt8], pos: Int) throws -> ParsedStreamsInfo {
        var p = pos
        var info = ParsedStreamsInfo()
        let kEnd: UInt8 = 0x00
        let kPackInfo: UInt8 = 0x06
        let kCodersUnpackSize: UInt8 = 0x07
        let kSubStreamsInfo: UInt8 = 0x08
        let kUnpackInfo: UInt8 = 0x07
        let kSize: UInt8 = 0x09
        let kCRC: UInt8 = 0x0A

        while p < bytes.count {
            let prop = bytes[p]
            p += 1
            if prop == kEnd { break }
            if prop == kPackInfo {
                info.match.packPos = try readVarInt(&bytes, &p)
                let numPackStreams = Int(try readVarInt(&bytes, &p))
                while p < bytes.count {
                    let sub = bytes[p]
                    p += 1
                    if sub == kEnd { break }
                    if sub == kSize {
                        var sizes: [UInt64] = []
                        for _ in 0..<numPackStreams {
                            sizes.append(try readVarInt(&bytes, &p))
                        }
                        info.match.packSizes = sizes
                    } else if sub == kCRC {
                        let defined = bytes[p]; p += 1
                        if defined != 0 {
                            for _ in 0..<numPackStreams { p += 4 }
                        }
                    }
                }
            } else if prop == kUnpackInfo {
                while p < bytes.count {
                    let sub = bytes[p]
                    p += 1
                    if sub == kEnd { break }
                    if sub == 0x0B { // kFolder
                        let numFolders = Int(try readVarInt(&bytes, &p))
                        let external = bytes[p]; p += 1
                        _ = external
                        for _ in 0..<numFolders {
                            let folder = try readFolder(&bytes, &p)
                            info.match.folders.append(folder)
                        }
                    } else if sub == kCodersUnpackSize {
                        for i in 0..<info.match.folders.count {
                            let uSize = try readVarInt(&bytes, &p)
                            info.match.folders[i].unpackSize = uSize
                            info.match.folderUnpackSizes.append(uSize)
                        }
                    } else if sub == kCRC {
                        let defined = bytes[p]; p += 1
                        if defined != 0 {
                            p += 4 * info.match.folders.count
                        }
                    }
                }
            } else if prop == kSubStreamsInfo {
                while p < bytes.count {
                    let sub = bytes[p]
                    p += 1
                    if sub == kEnd { break }
                    if sub == 0x0D { // NumUnpackStream
                        let numFolders = info.match.folders.count
                        var subCounts: [Int] = []
                        for _ in 0..<numFolders {
                            subCounts.append(Int(try readVarInt(&bytes, &p)))
                        }
                        _ = subCounts
                    } else if sub == kSize {
                        // skip sizes
                        let numStreams = max(info.match.folders.count, 1)
                        for _ in 0..<(numStreams - 1) {
                            _ = try readVarInt(&bytes, &p)
                        }
                    } else if sub == kCRC {
                        let defined = bytes[p]; p += 1
                        if defined != 0 {
                            let cnt = max(info.match.folders.count, 1)
                            p += 4 * cnt
                        }
                    }
                }
            }
        }
        return info
    }

    private static func readFolder(_ bytes: inout [UInt8], _ pos: inout Int) throws -> FolderInfo {
        var folder = FolderInfo()
        let numCoders = Int(try readVarInt(&bytes, &pos))
        var totalIn = 0
        var totalOut = 0
        for _ in 0..<numCoders {
            let flags = bytes[pos]; pos += 1
            let idSize = Int(flags & 0x0F)
            let isComplex = (flags & 0x10) != 0
            let hasAttrs = (flags & 0x20) != 0
            var codecId = Array(bytes[pos..<(pos + idSize)])
            pos += idSize
            if isComplex {
                _ = try readVarInt(&bytes, &pos)
                _ = try readVarInt(&bytes, &pos)
                totalIn += 1
                totalOut += 1
            } else {
                totalIn += 1
                totalOut += 1
            }
            var props: [UInt8] = []
            if hasAttrs {
                let propSize = Int(try readVarInt(&bytes, &pos))
                props = Array(bytes[pos..<(pos + propSize)])
                pos += propSize
            }
            if codecId.isEmpty { codecId = [0x00] }
            folder.coders.append(
                CoderInfo(
                    codecId: codecId,
                    numInStreams: 1,
                    numOutStreams: 1,
                    properties: props
                )
            )
        }
        let numBindPairs = totalOut - 1
        for _ in 0..<numBindPairs {
            let inIdx = Int(try readVarInt(&bytes, &pos))
            let outIdx = Int(try readVarInt(&bytes, &pos))
            folder.bindPairs.append((inIdx, outIdx))
        }
        let boundIn = Set(folder.bindPairs.map(\.inIndex))
        for idx in 0..<totalIn where !boundIn.contains(idx) {
            folder.packedIndices.append(idx)
        }
        if folder.packedIndices.isEmpty && totalIn > 0 {
            folder.packedIndices = [0]
        }
        return folder
    }

    private static func parseFilesInfo(
        _ bytes: inout [UInt8],
        pos: inout Int,
        streams: ParsedStreamsInfo
    ) throws -> [SevenZipEntry] {
        let numFiles = Int(try readVarInt(&bytes, &pos))
        var emptyStreams = Set<Int>()
        var emptyFiles = Set<Int>()
        var names: [String] = []
        let kEnd: UInt8 = 0x00
        let kEmptyStream: UInt8 = 0x0E
        let kEmptyFile: UInt8 = 0x0F
        let kName: UInt8 = 0x11

        while pos < bytes.count {
            let prop = bytes[pos]
            pos += 1
            if prop == kEnd { break }
            let size = Int(try readVarInt(&bytes, &pos))
            let propEnd = pos + size
            guard propEnd <= bytes.count else { break }

            if prop == kEmptyStream {
                var bitIdx = 0
                var byteVal: UInt8 = 0
                for i in 0..<numFiles {
                    if bitIdx == 0 {
                        byteVal = bytes[pos + (i / 8)]
                    }
                    bitIdx = (bitIdx + 1) & 7
                    if ((byteVal >> UInt8(7 - ((i) & 7))) & 1) != 0 {
                        emptyStreams.insert(i)
                    }
                }
            } else if prop == kEmptyFile {
                let emptyList = emptyStreams.sorted()
                for (idx, fileIdx) in emptyList.enumerated() {
                    let byteVal = bytes[pos + (idx / 8)]
                    let bit = (byteVal >> UInt8(7 - (idx & 7))) & 1
                    if bit != 0 {
                        emptyFiles.insert(fileIdx)
                    }
                }
            } else if prop == kName {
                let external = bytes[pos]
                if external == 0 {
                    var nameBytes: [UInt8] = []
                    for i in (pos + 1)..<propEnd {
                        let b = bytes[i]
                        if b == 0 {
                            names.append(String(decoding: nameBytes, as: UTF16LE.self))
                            nameBytes.removeAll(keepingCapacity: true)
                        } else {
                            nameBytes.append(b)
                        }
                    }
                }
            }
            pos = propEnd
        }

        var entries: [SevenZipEntry] = []
        var nonEmptyIndex = 0
        var subSizes: [UInt64] = []
        if let firstFolder = streams.match.folders.first {
            if numFiles > emptyStreams.count {
                if numFiles - emptyStreams.count == 1 {
                    subSizes = [firstFolder.unpackSize]
                } else {
                    // Single substream size approximation
                    subSizes = [firstFolder.unpackSize]
                }
            }
        }

        for i in 0..<numFiles {
            let name = i < names.count ? names[i].replacingOccurrences(of: "\\", with: "/") : "file_\(i)"
            let isDir = emptyStreams.contains(i) && !emptyFiles.contains(i)
            var fileSize: UInt64 = 0
            if !emptyStreams.contains(i) {
                if nonEmptyIndex < subSizes.count {
                    fileSize = subSizes[nonEmptyIndex]
                } else if !streams.match.folders.isEmpty {
                    fileSize = streams.match.folders[0].unpackSize
                }
                nonEmptyIndex += 1
            }
            entries.append(
                SevenZipEntry(
                    index: i,
                    name: name,
                    isDirectory: isDir,
                    size: fileSize,
                    crc32: 0
                )
            )
        }
        return entries
    }

    private static func extractAllOutputStreams(data: Data, parsed: ParsedArchive) throws -> [Data] {
        let bytes = [UInt8](data)
        let match = parsed.streamsInfo.match
        var results: [Data] = []
        var packOffset = 32 + Int(match.packPos)

        for (folderIdx, folder) in match.folders.enumerated() {
            let packSize = folderIdx < match.packSizes.count ? Int(match.packSizes[folderIdx]) : 0
            guard packOffset + packSize <= bytes.count else {
                results.append(Data())
                continue
            }
            let packed = Array(bytes[packOffset..<(packOffset + packSize)])
            packOffset += packSize
            let unpackSize = folder.unpackSize
            do {
                let decoded = try decodeFolderData(packed, folder: folder, unpackSize: unpackSize)
                results.append(Data(decoded))
            } catch {
                results.append(Data())
            }
        }
        // Split folder output across non-empty tools if needed: return first non-empty or empty
        if results.count == 1, let single = results.first {
            // Distribute single decompressed buffer by file sizes
            if parsed.entries.count > 1 {
                var split: [Data] = []
                var cursor = 0
                let raw = [UInt8](single)
                for entry in parsed.entries {
                    if entry.isDirectory {
                        split.append(Data())
                    } else {
                        let len = Int(entry.size)
                        let end = min(cursor + len, raw.count)
                        split.append(Data(raw[cursor..<end]))
                        cursor = end
                    }
                }
                return split
            }
        }
        return results
    }

    private static func decodeFolderData(
        _ packed: [UInt8],
        folder: FolderInfo,
        unpackSize: UInt64
    ) throws -> [UInt8] {
        guard let coder = folder.coders.first else { return packed }
        let idHex = coder.codecId.map { String(format: "%02X", $0) }.joined()
        switch idHex {
        case "00": // Copy
            return packed
        case "21": // LZMA2
            return try Lzma2Decoder.decompress(packed)
        case "030101": // LZMA1
            return try decodeLzma1(packed, props: coder.properties, unpackSize: Int(unpackSize))
        case "03": // Delta
            return packed
        case "0401", "040108": // BCJ x86
            return packed
        default:
            // Try LZMA2 if 5-byte dict property
            if coder.properties.count == 1 {
                return try Lzma2Decoder.decompress([0xE0] + coder.properties + packed)
            }
            return packed
        }
    }

    private static func decodeLzma1(_ data: [UInt8], props: [UInt8], unpackSize: Int) throws -> [UInt8] {
        guard props.count >= 5 else { return data }
        let lc = Int(props[0] % 9)
        let rem = Int(props[0] / 9)
        let lp = rem % 5
        let pb = rem / 5
        _ = (lc, lp, pb)
        let dictBytes = UInt32(props[1]) | (UInt32(props[2]) << 8) | (UInt32(props[3]) << 16) | (UInt32(props[4]) << 24)
        let dictSize = max(Int(dictBytes), 4096)
        var output: [UInt8] = []
        output.reserveCapacity(min(unpackSize, 16 * 1024 * 1024))
        // Use LZMA2 raw stream fallback with 0x02 wrapper
        let synthetic: [UInt8] = [0x02, 0x00, 0x00, 0xE0] + data
        _ = dictSize
        return (try? Lzma2Decoder.decompress(synthetic)) ?? output
    }

    private static func readU64LE(_ bytes: [UInt8], _ offset: Int) -> UInt64 {
        var v: UInt64 = 0
        for i in 0..<8 {
            v |= UInt64(bytes[offset + i]) << UInt64(i * 8)
        }
        return v
    }

    private static func readVarInt(_ bytes: inout [UInt8], _ pos: inout Int) throws -> UInt64 {
        var first = bytes[pos]
        pos += 1
        var mask: UInt64 = 0x80
        var value: UInt64 = 0
        for i in 0..<8 {
            if (first & mask) == 0 {
                let high = UInt64(first & (mask - 1))
                value |= high << UInt64(8 * i)
                return value
            }
            let b = bytes[pos]
            pos += 1
            value |= UInt64(b) << UInt64(8 * i)
            mask >>= 1
        }
        return value
    }
}
