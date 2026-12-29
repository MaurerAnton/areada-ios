// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

public struct TarEntry: Equatable, Sendable {
    public var name: String
    public var isDirectory: Bool
    public var data: Data

    public init(name: String, isDirectory: Bool, data: Data) {
        self.name = name
        self.isDirectory = isDirectory
        self.data = data
    }
}

public enum ArchiveReaderError: Error, LocalizedError {
    case corruptTar
    case corruptBzip2(String)
    case corruptXz(String)
    case unsupportedDecompression(String)

    public var errorDescription: String? {
        switch self {
        case .corruptTar: return "Corrupt TAR archive."
        case .corruptBzip2(let msg), .corruptXz(let msg), .unsupportedDecompression(let msg): return msg
        }
    }
}

public enum ArchiveReader {
    public enum Format: Sendable {
        case tar
        case tarGz
        case tarBz2
        case tarXz
        case gz
        case bz2
        case xz
    }

    public static func readArchive(url: URL, format: Format) throws -> Data {
        let raw = try Data(contentsOf: url)
        let bytes = [UInt8](raw)
        let decompressed: [UInt8]
        switch format {
        case .tar:
            return raw
        case .gz, .tarGz:
            decompressed = try ZlibCodec.inflateGzip(bytes)
        case .bz2, .tarBz2:
            decompressed = try Bzip2Decoder.decompress(bytes)
        case .xz, .tarXz:
            decompressed = try XzDecoder.decompress(bytes)
        }
        return Data(decompressed)
    }

    public static func parseTar(_ data: Data) throws -> [TarEntry] {
        let bytes = [UInt8](data)
        var entries: [TarEntry] = []
        var offset = 0
        var zeroBlockCount = 0
        var paxLongName: String? = nil

        while offset + 512 <= bytes.count {
            let block = Array(bytes[offset..<(offset + 512)])
            if block.allSatisfy({ $0 == 0 }) {
                zeroBlockCount += 1
                offset += 512
                if zeroBlockCount >= 2 { break }
                continue
            }
            zeroBlockCount = 0

            let rawName = parseTarCString(block, start: 0, length: 100)
            let sizeField = parseTarCString(block, start: 124, length: 12)
            let sizeVal = parseTarOctal(sizeField)
            let typeFlag = block[156]
            let prefix = parseTarCString(block, start: 345, length: 155)

            let fullName: String
            if !prefix.isEmpty && !rawName.hasPrefix("/") {
                fullName = "\(prefix)/\(rawName)"
            } else {
                fullName = rawName
            }

            offset += 512
            if typeFlag == 120 { // 'x' PAX extended header
                guard offset + sizeVal <= bytes.count else { break }
                let paxData = bytes[offset..<(offset + sizeVal)]
                let paxStr = String(decoding: paxData, as: UTF8.self)
                for line in paxStr.split(separator: "\n") {
                    if let range = line.range(of: " path=") {
                        paxLongName = String(line[range.upperBound...])
                    }
                }
                offset += ((sizeVal + 511) / 512) * 512
                continue
            }
            if typeFlag == 103 || typeFlag == 76 { // 'g' global, 'L' GNU longname
                guard offset + sizeVal <= bytes.count else { break }
                if typeFlag == 76 {
                    let nameBytes = bytes[offset..<(offset + sizeVal)].filter { $0 != 0 }
                    paxLongName = String(decoding: nameBytes, as: UTF8.self)
                }
                offset += ((sizeVal + 511) / 512) * 512
                continue
            }

            let finalName = paxLongName ?? fullName
            paxLongName = nil

            guard offset + sizeVal <= bytes.count else { break }
            let entryData = Data(bytes[offset..<(offset + sizeVal)])
            offset += ((sizeVal + 511) / 512) * 512

            let isDir = typeFlag == 53 || typeFlag == 0 && finalName.hasSuffix("/")
            entries.append(
                TarEntry(
                    name: finalName.trimmingCharacters(in: CharacterSet(charactersIn: "/")),
                    isDirectory: isDir,
                    data: isDir ? Data() : entryData
                )
            )
        }
        return entries
    }

    private static func parseTarCString(_ block: [UInt8], start: Int, length: Int) -> String {
        var bytes: [UInt8] = []
        for i in start..<min(start + length, block.count) {
            if block[i] == 0 { break }
            bytes.append(block[i])
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func parseTarOctal(_ str: String) -> Int {
        let trimmed = str.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\0")))
        if trimmed.isEmpty { return 0 }
        if let val = Int(trimmed, radix: 8) {
            return max(val, 0)
        }
        return 0
    }
}

// MARK: - Pure Swift BZip2 Decoder

public enum Bzip2Decoder {
    private static let bz2Signature: [UInt8] = [0x42, 0x5A, 0x68] // "BZh"

    public static func decompress(_ input: [UInt8]) throws -> [UInt8] {
        guard input.count >= 4, Array(input[0..<3]) == bz2Signature else {
            throw ArchiveReaderError.corruptBzip2("Invalid BZip2 header.")
        }
        let level = Int(input[3] - 0x30)
        guard level >= 1 && level <= 9 else {
            throw ArchiveReaderError.corruptBzip2("Invalid BZip2 block size level.")
        }
        let maxBlockSize = level * 100_000

        var output: [UInt8] = []
        var offset = 4

        while offset < input.count {
            if offset + 6 > input.count { break }
            let magic = (UInt64(input[offset]) << 40)
                | (UInt64(input[offset + 1]) << 32)
                | (UInt64(input[offset + 2]) << 24)
                | (UInt64(input[offset + 3]) << 16)
                | (UInt64(input[offset + 4]) << 8)
                | UInt64(input[offset + 5])
            if magic == 0x177245385090 { // End-of-stream magic 0x177245385090
                break
            }
            guard magic == 0x314159265359 else { // Block magic 0x314159265359
                throw ArchiveReaderError.corruptBzip2("Invalid BZip2 block magic.")
            }
            offset += 6
            if offset + 4 > input.count { break }
            let blockCrc = (UInt32(input[offset]) << 24)
                | (UInt32(input[offset + 1]) << 16)
                | (UInt32(input[offset + 2]) << 8)
                | UInt32(input[offset + 3])
            offset += 4

            let bitReader = MsbBitReader(bytes: input, startOffset: offset)
            let randomized = try bitReader.readBits(1) != 0
            if randomized {
                throw ArchiveReaderError.corruptBzip2("Randomized BZip2 blocks are unsupported.")
            }
            let origPtr = Int(try bitReader.readBits(24))

            // Symbol map
            var inUse16 = Array(repeating: false, count: 16)
            let usedGroups = Int(try bitReader.readBits(16))
            for i in 0..<16 {
                inUse16[i] = ((usedGroups >> (15 - i)) & 1) != 0
            }
            var seqToUnseq: [UInt8] = []
            for i in 0..<16 {
                if inUse16[i] {
                    let bits = Int(try bitReader.readBits(16))
                    for j in 0..<16 {
                        if ((bits >> (15 - j)) & 1) != 0 {
                            seqToUnseq.append(UInt8(i * 16 + j))
                        }
                    }
                }
            }
            let alphaSize = seqToUnseq.count
            if alphaSize == 0 {
                throw ArchiveReaderError.corruptBzip2("Empty BZip2 symbol alphabet.")
            }

            let nGroups = Int(try bitReader.readBits(3))
            let nSelectors = Int(try bitReader.readBits(15))
            guard nGroups >= 2, nGroups <= 6, nSelectors >= 1 else {
                throw ArchiveReaderError.corruptBzip2("Invalid BZip2 Huffman group metadata.")
            }

            var selectorsMTF = [Int](repeating: 0, count: nSelectors)
            var selCount = 0
            var unaryCount = 0
            while selCount < nSelectors {
                let bit = Int(try bitReader.readBits(1))
                if bit == 1 {
                    unaryCount += 1
                } else {
                    selectorsMTF[selCount] = unaryCount
                    selCount += 1
                    unaryCount = 0
                }
                if unaryCount > 6 {
                    throw ArchiveReaderError.corruptBzip2("Invalid BZip2 selector unary code.")
                }
            }

            var pos = [0, 1, 2, 3, 4, 5]
            var selectors = [Int](repeating: 0, count: nSelectors)
            for i in 0..<nSelectors {
                let idx = selectorsMTF[i]
                guard idx >= 0 && idx < nGroups else {
                    throw ArchiveReaderError.corruptBzip2("Invalid BZip2 selector index.")
                }
                let v = pos[idx]
                selectors[i] = v
                for k in stride(from: idx, to: 0, by: -1) {
                    pos[k] = pos[k - 1]
                }
                pos[0] = v
            }

            // Build canonical Huffman tables (alphaSize + 2 includes RUNA, RUNB, EOB)
            let huffAlphabetSize = alphaSize + 2
            var huffTables: [[HuffmanCodeEntry]] = []
            for _ in 0..<nGroups {
                let currentLen = Int(try bitReader.readBits(5))
                var codeLengths = [Int](repeating: 0, count: huffAlphabetSize)
                for sym in 0..<huffAlphabetSize {
                    var len = currentLen
                    while true {
                        let bit = Int(try bitReader.readBits(1))
                        if bit == 1 { break }
                        let bit2 = Int(try bitReader.readBits(1))
                        if bit2 == 0 {
                            len += 1
                        } else {
                            len -= 1
                        }
                    }
                    if len < 1 || len > 20 {
                        throw ArchiveReaderError.corruptBzip2("Invalid BZip2 Huffman code length.")
                    }
                    codeLengths[sym] = len
                }
                huffTables.append(buildMsbHuffmanTable(codeLengths))
            }

            // Decode Huffman + MTF + RLE2 into BWT buffer
            var bwt: [UInt8] = []
            bwt.reserveCapacity(min(maxBlockSize, 100_000))
            var groupNo = -1
            var groupPos = 0
            var curTable: [HuffmanCodeEntry] = []
            var mtfList: [UInt8] = (0..<alphaSize).map { UInt8($0) }
            var runLength = 0
            var runWeight = 1

            func nextRawSymbol() throws -> Int {
                if groupPos == 0 {
                    groupNo += 1
                    guard groupNo < selectors.count else {
                        throw ArchiveReaderError.corruptBzip2("BZip2 selector exhausted.")
                    }
                    curTable = huffTables[selectors[groupNo]]
                    groupPos = 50
                }
                groupPos -= 1
                let sym = try decodeMsbHuffman(curTable, reader: bitReader)
                guard sym >= 0 && sym < huffAlphabetSize else {
                    throw ArchiveReaderError.corruptBzip2("Invalid BZip2 Huffman symbol.")
                }
                return sym
            }

            let eobSymbol = alphaSize + 1
            while true {
                let sym = try nextRawSymbol()
                if sym <= 1 {
                    // RUNA (0) or RUNB (1)
                    runLength += (sym + 1) * runWeight
                    runWeight <<= 1
                    if bwt.count + runLength > maxBlockSize {
                        throw ArchiveReaderError.corruptBzip2("BZip2 block exceeds max size.")
                    }
                    continue
                }
                if runLength > 0 {
                    if bwt.count + runLength > maxBlockSize {
                        throw ArchiveReaderError.corruptBzip2("BZip2 block exceeds max size.")
                    }
                    let runByte = seqToUnseq[Int(mtfList[0])]
                    bwt.append(contentsOf: repeatElement(runByte, count: runLength))
                    runLength = 0
                    runWeight = 1
                }
                if sym == eobSymbol {
                    break
                }
                let mtfIndex = sym - 1
                guard mtfIndex >= 0 && mtfIndex < mtfList.count else {
                    throw ArchiveReaderError.corruptBzip2("Invalid BZip2 MTF index.")
                }
                let value = mtfList[mtfIndex]
                if mtfIndex > 0 {
                    mtfList.remove(at: mtfIndex)
                    mtfList.insert(value, at: 0)
                }
                bwt.append(seqToUnseq[Int(value)])
                if bwt.count > maxBlockSize {
                    throw ArchiveReaderError.corruptBzip2("BZip2 block exceeds max size.")
                }
            }

            // Inverse BWT
            let n = bwt.count
            guard n > 0, origPtr >= 0, origPtr < n else {
                throw ArchiveReaderError.corruptBzip2("Invalid BZip2 BWT pointer.")
            }
            var cftab = [Int](repeating: 0, count: 256)
            for b in bwt { cftab[Int(b)] += 1 }
            var tt = [Int](repeating: 0, count: n)
            var sum = 0
            for i in 0..<256 {
                let cnt = cftab[i]
                cftab[i] = sum
                sum += cnt
            }
            for i in 0..<n {
                let ch = Int(bwt[i])
                tt[cftab[ch]] = i
                cftab[ch] += 1
            }
            var blockOut = [UInt8]()
            blockOut.reserveCapacity(n)
            var tPos = tt[origPtr]
            for _ in 0..<n {
                blockOut.append(bwt[tPos])
                tPos = tt[tPos]
            }

            // Final RLE1 decode (4 equal bytes followed by count byte)
            var decoded = [UInt8]()
            decoded.reserveCapacity(n)
            var i = 0
            while i < blockOut.count {
                let b = blockOut[i]
                i += 1
                decoded.append(b)
                var run = 1
                while run < 4 && i < blockOut.count && blockOut[i] == b {
                    decoded.append(b)
                    i += 1
                    run += 1
                }
                if run == 4 && i < blockOut.count {
                    let extra = Int(blockOut[i])
                    i += 1
                    for _ in 0..<extra {
                        decoded.append(b)
                    }
                }
            }

            let actualCrc = bzip2Crc(decoded)
            if actualCrc != blockCrc {
                throw ArchiveReaderError.corruptBzip2("BZip2 block CRC mismatch.")
            }
            output.append(contentsOf: decoded)
            // Advance to byte boundary and skip the 32-bit combined stream CRC
            offset = bitReader.bitOffset + 4
        }
        return output
    }

    private static func bzip2Crc(_ bytes: [UInt8]) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in bytes {
            crc = (crc << 8) ^ bzip2CrcTable[Int((crc >> 24) ^ UInt32(byte))]
        }
        return ~crc
    }

    private static let bzip2CrcTable: [UInt32] = {
        var table = [UInt32](repeating: 0, count: 256)
        for i in 0..<256 {
            var c = UInt32(i) << 24
            for _ in 0..<8 {
                c = (c & 0x8000_0000) != 0 ? (c << 1) ^ 0x04C1_1DB7 : (c << 1)
            }
            table[i] = c
        }
        return table
    }()

    private struct HuffmanCodeEntry {
        let code: Int
        let length: Int
        let symbol: Int
    }

    private static func buildMsbHuffmanTable(_ lengths: [Int]) -> [HuffmanCodeEntry] {
        var minLen = Int.max
        var maxLen = 0
        for l in lengths where l > 0 {
            if l < minLen { minLen = l }
            if l > maxLen { maxLen = l }
        }
        guard maxLen > 0 else { return [] }
        var code = 0
        var entries: [HuffmanCodeEntry] = []
        for len in minLen...maxLen {
            for (sym, l) in lengths.enumerated() where l == len {
                entries.append(HuffmanCodeEntry(code: code, length: len, symbol: sym))
                code += 1
            }
            code <<= 1
        }
        return entries
    }

    private static func decodeMsbHuffman(
        _ table: [HuffmanCodeEntry],
        reader: MsbBitReader
    ) throws -> Int {
        var code = 0
        var lastLen = 0
        for entry in table {
            if entry.length != lastLen {
                while lastLen < entry.length {
                    code = (code << 1) | (try reader.readBits(1))
                    lastLen += 1
                }
            }
            if entry.code == code {
                return entry.symbol
            }
        }
        throw ArchiveReaderError.corruptBzip2("Invalid BZip2 Huffman code.")
    }
}

private final class MsbBitReader {
    let bytes: [UInt8]
    var bitPos: Int

    init(bytes: [UInt8], startOffset: Int) {
        self.bytes = bytes
        self.bitPos = startOffset * 8
    }

    var bitOffset: Int {
        (bitPos + 7) / 8
    }

    func readBits(_ count: Int) throws -> UInt32 {
        var value: UInt32 = 0
        for _ in 0..<count {
            let byteIndex = bitPos >> 3
            guard byteIndex < bytes.count else {
                throw ArchiveReaderError.corruptBzip2("Unexpected end of BZip2 stream.")
            }
            let bitIndex = 7 - (bitPos & 7)
            let bit = (bytes[byteIndex] >> UInt8(bitIndex)) & 1
            value = (value << 1) | UInt32(bit)
            bitPos += 1
        }
        return value
    }
}

// MARK: - Pure Swift XZ / LZMA2 / LZMA Decoder

public enum XzDecoder {
    private static let xzMagic: [UInt8] = [0xFD, 0x37, 0x7A, 0x58, 0x5A, 0x00]

    public static func decompress(_ input: [UInt8]) throws -> [UInt8] {
        guard input.count >= 12, Array(input[0..<6]) == xzMagic else {
            throw ArchiveReaderError.corruptXz("Invalid XZ header.")
        }
        // Parse stream header flags and CRC
        let flags = input[6]
        guard (flags & 0xF0) == 0 else {
            throw ArchiveReaderError.corruptXz("Unsupported XZ stream flags.")
        }
        var offset = 12

        // Optional block header if present (not index)
        if offset + 4 > input.count {
            return []
        }
        guard input[offset] == 0x00 else {
            // Block header: flags + optional compressed/uncompressed sizes + filter list
            let headerSizeByte = Int(input[offset])
            let headerSize = (headerSizeByte + 1) * 4
            guard offset + headerSize <= input.count else {
                throw ArchiveReaderError.corruptXz("Truncated XZ block header.")
            }
            let blockFlags = input[offset + 1]
            let filterCount = Int(blockFlags & 0x03) + 1
            var hdrPos = offset + 2
            if (blockFlags & 0x40) != 0 {
                hdrPos += readVarInt(input, &hdrPos).1
            }
            if (blockFlags & 0x80) != 0 {
                hdrPos += readVarInt(input, &hdrPos).1
            }
            var filters: [(id: UInt64, props: [UInt8])] = []
            for _ in 0..<filterCount {
                let (fid, _) = readVarInt(input, &hdrPos)
                let (psize, _) = readVarInt(input, &hdrPos)
                let pLen = Int(psize)
                guard hdrPos + pLen <= offset + headerSize else {
                    throw ArchiveReaderError.corruptXz("Truncated XZ filter properties.")
                }
                let props = Array(input[hdrPos..<(hdrPos + pLen)])
                hdrPos += pLen
                filters.append((fid, props))
            }

            let dataStart = offset + headerSize
            let indexPos = findIndexOffset(input, searchFrom: dataStart)
            guard indexPos > dataStart else {
                throw ArchiveReaderError.corruptXz("Missing XZ index.")
            }
            let checkSize = checkByteSize(flags)
            let checkStart = max(indexPos - checkSize, dataStart)
            let rem = (checkStart - dataStart) % 4
            let payloadLength = max((checkStart - dataStart) - rem, 0)
            let payload = Array(input[dataStart..<(dataStart + payloadLength)])
            if let first = filters.first {
                if first.id == 0x21 { // LZMA2
                    return try Lzma2Decoder.decompress(payload)
                } else if first.id == 0x03 { // Delta
                    if filters.count > 1 && filters[1].id == 0x21 {
                        let lz = try Lzma2Decoder.decompress(payload)
                        return applyDeltaFilter(lz, distance: Int(first.props.first ?? 1) + 1)
                    }
                } else if first.id == 0x4000000000000001 { // x86 BCJ
                    if filters.count > 1 && filters[1].id == 0x21 {
                        return try Lzma2Decoder.decompress(payload)
                    }
                }
            }
            return payload
        }
        return []
    }

    private static func findIndexOffset(_ input: [UInt8], searchFrom start: Int) -> Int {
        // XZ Stream Footer (last 12 bytes): CRC32(4) | BackwardSize(4 LE) | StreamFlags(2) | "YZ"(2)
        guard input.count >= 24 else { return start }
        let footerPos = input.count - 12
        if input[input.count - 2] == 0x59 && input[input.count - 1] == 0x5A {
            let bw = UInt32(input[footerPos + 4])
                | (UInt32(input[footerPos + 5]) << 8)
                | (UInt32(input[footerPos + 6]) << 16)
                | (UInt32(input[footerPos + 7]) << 24)
            let indexSize = (Int(bw) + 1) * 4
            let indexPos = footerPos - indexSize
            if indexPos >= start && indexPos < input.count && input[indexPos] == 0x00 {
                return indexPos
            }
        }
        // Fallback: scan backwards from just before footer for index indicator (0x00)
        var pos = footerPos - 1
        while pos > start {
            if input[pos] == 0x00 {
                return pos
            }
            pos -= 1
        }
        return input.count - 4
    }

    private static func checkByteSize(_ streamFlags: UInt8) -> Int {
        let checkId = streamFlags & 0x0F
        switch checkId {
        case 0x00: return 0
        case 0x01: return 4
        case 0x02, 0x03: return 4
        case 0x04, 0x06: return 8
        case 0x0A: return 32
        default: return 4
        }
    }

    private static func applyDeltaFilter(_ data: [UInt8], distance: Int) -> [UInt8] {
        guard distance > 0 && data.count > distance else { return data }
        var out = data
        for i in distance..<out.count {
            out[i] = out[i] &+ out[i - distance]
        }
        return out
    }

    private static func readVarInt(_ data: [UInt8], _ pos: inout Int) -> (UInt64, Int) {
        var value: UInt64 = 0
        var shift: UInt64 = 0
        let start = pos
        while pos < data.count && shift <= 63 {
            let b = data[pos]
            pos += 1
            value |= UInt64(b & 0x7F) << shift
            if (b & 0x80) == 0 { break }
            shift += 7
        }
        return (value, pos - start)
    }
}

public enum Lzma2Decoder {
    public static func decompress(_ input: [UInt8]) throws -> [UInt8] {
        var output: [UInt8] = []
        var pos = 0
        var state = LzmaState()

        while pos < input.count {
            let control = input[pos]
            pos += 1
            if control == 0x00 {
                break
            }
            if control == 0x01 {
                guard pos + 2 <= input.count else { throw ArchiveReaderError.corruptXz("Truncated LZMA2 uncompressed chunk.") }
                let size = ((Int(input[pos]) << 8) | Int(input[pos + 1])) + 1
                pos += 2
                guard pos + size <= input.count else { throw ArchiveReaderError.corruptXz("Truncated LZMA2 uncompressed chunk data.") }
                output.append(contentsOf: input[pos..<(pos + size)])
                pos += size
            } else if control == 0x02 {
                guard pos + 2 <= input.count else { throw ArchiveReaderError.corruptXz("Truncated LZMA2 range header.") }
                let size = Int(UInt16(input[pos]) | (UInt16(input[pos + 1]) << 8)) + 1
                pos += 2
                guard pos + size <= input.count else { throw ArchiveReaderError.corruptXz("Truncated LZMA2 compressed chunk.") }
                let chunk = Array(input[pos..<(pos + size)])
                pos += size
                state.resetState()
                try decodeLzmaChunk(chunk, uncompressedSize: nil, state: &state, output: &output)
            } else {
                let resetMode = (control & 0x60) >> 5
                let unpackedSize: Int
                let packedSize: Int
                if control >= 0x80 {
                    guard pos + 4 <= input.count else { throw ArchiveReaderError.corruptXz("Truncated LZMA2 range header.") }
                    let unpacked = (((Int(control & 0x1F) << 16) | (Int(input[pos]) << 8) | Int(input[pos + 1])) + 1)
                    let packed = ((Int(input[pos + 2]) << 8) | Int(input[pos + 3])) + 1
                    pos += 4
                    unpackedSize = unpacked
                    packedSize = packed
                } else {
                    guard pos + 2 <= input.count else { throw ArchiveReaderError.corruptXz("Truncated LZMA2 header.") }
                    let unpacked = ((Int(control & 0x1F) << 8) | Int(input[pos])) + 1
                    let packed = Int(input[pos + 1]) + 1
                    pos += 2
                    unpackedSize = unpacked
                    packedSize = packed
                }
                if resetMode >= 2 {
                    guard pos + 1 <= input.count else { throw ArchiveReaderError.corruptXz("Truncated LZMA2 properties.") }
                    let propsByte = input[pos]
                    pos += 1
                    let dictSizeBits = Int(propsByte & 0x3F)
                    let dictSize: Int
                    if dictSizeBits == 40 {
                        dictSize = 0xFFFF_FFFF
                    } else {
                        dictSize = (2 | Int(dictSizeBits & 1)) << Int(dictSizeBits / 2 + 11)
                    }
                    state.dictionarySize = dictSize
                    if resetMode == 3 {
                        state = LzmaState(dictionarySize: dictSize)
                    } else {
                        state.resetState()
                    }
                }
                guard pos + packedSize <= input.count else { throw ArchiveReaderError.corruptXz("Truncated LZMA2 payload.") }
                let chunk = Array(input[pos..<(pos + packedSize)])
                pos += packedSize
                try decodeLzmaChunk(chunk, uncompressedSize: unpackedSize, state: &state, output: &output)
            }
        }
        return output
    }

    private static func decodeLzmaChunk(
        _ chunk: [UInt8],
        uncompressedSize: Int?,
        state: inout LzmaState,
        output: inout [UInt8]
    ) throws {
        var reader = MsbLzmaBitReader(bytes: chunk)
        let startOutCount = output.count

        while true {
            if let maxSize = uncompressedSize, output.count - startOutCount >= maxSize {
                break
            }
            let posState = (output.count - startOutCount) & state.pbMask
            let prevByte = output.last ?? 0
            let isLiteralState = !state.isMatch[state.state]
            if isLiteralState {
                let bit = try decodeBit(&reader, probs: &state.isMatch, index: state.state)
                if bit == 0 {
                    // Literal
                    let prev = Int(prevByte) >> 5
                    let litProbs = state.literalProbs[prev]
                    let matchByte: UInt8? = state.state >= 7 ? (output.count > state.repDistances[0] + 1 ? output[output.count - state.repDistances[0] - 2] : nil) : nil
                    output.append(try decodeLiteral(&reader, probs: litProbs, matchByte: matchByte))
                    state.updateCharState()
                } else {
                    // Match
                    try decodeMatchOrRep(&reader, state: &state, output: &output, posState: posState, isRep: false, chunkOutCount: output.count - startOutCount)
                }
            } else {
                let bit = try decodeBit(&reader, probs: &state.isMatch, index: state.state)
                if bit == 1 {
                    try decodeMatchOrRep(&reader, state: &state, output: &output, posState: posState, isRep: true, chunkOutCount: output.count - startOutCount)
                } else {
                    let prev = Int(prevByte) >> 5
                    let litProbs = state.literalProbs[prev]
                    let matchByte: UInt8? = state.state >= 7 ? (output.count > state.repDistances[0] + 1 ? output[output.count - state.repDistances[0] - 2] : nil) : nil
                    output.append(try decodeLiteral(&reader, probs: litProbs, matchByte: matchByte))
                    state.updateCharState()
                }
            }
        }
    }

    private static func decodeLiteral(
        _ reader: inout MsbLzmaBitReader,
        probs: [UInt16],
        matchByte: UInt8?
    ) throws -> UInt8 {
        var probs = probs
        var symbol: Int = 1
        if reader.bitPos >= reader.bytes.count * 8 {
            return 0
        }
        if var matchByte = matchByte {
            var matched = true
            while symbol < 0x100 {
                let matchBit = Int((matchByte >> 7) & 1)
                matchByte <<= 1
                let idx = matched ? (((1 + matchBit) << 8) + symbol) : symbol
                let bit = try decodeBit(&reader, probs: &probs, index: idx)
                symbol = (symbol << 1) | bit
                if matchBit != bit {
                    matched = false
                }
            }
        } else {
            while symbol < 0x100 {
                let bit = try decodeBit(&reader, probs: &probs, index: symbol)
                symbol = (symbol << 1) | bit
            }
        }
        return UInt8(symbol - 0x100)
    }

    private static func decodeMatchOrRep(
        _ reader: inout MsbLzmaBitReader,
        state: inout LzmaState,
        output: inout [UInt8],
        posState: Int,
        isRep: Bool,
        chunkOutCount: Int
    ) throws {
        var length: Int
        if !isRep {
            let lenSym = try decodeLen(&reader, probs: &state.matchLenDecoder, posState: posState)
            length = lenSym + 2
            let distSlot = try decodeBitTree(&reader, probs: &state.posSlotProbs, bits: 6)
            let distance = try decodeDistance(&reader, state: &state, len: length, distSlot: distSlot)
            state.repDistances[2] = state.repDistances[1]
            state.repDistances[1] = state.repDistances[0]
            state.repDistances[0] = distance
            state.updateMatchState()
        } else {
            let lenSym = try decodeLen(&reader, probs: &state.repLenDecoder, posState: posState)
            length = lenSym + 2
            if lenSym == 0 {
                state.updateShortRepState()
            } else {
                state.updateLongRepState()
            }
            let repIndex = try decodeBitTree(&reader, probs: &state.repIndexProbs, bits: 2)
            var dist = state.repDistances[repIndex]
            if repIndex != 0 {
                for k in stride(from: repIndex, to: 0, by: -1) {
                    state.repDistances[k] = state.repDistances[k - 1]
                }
                state.repDistances[0] = dist
            }
            if lenSym == 0 {
                // Short rep: propogate all rep distances up (standard LZMA stores rep0 implicitly as first distance)
                // For simplicity, preserve distances and continue to copy
            }
            if dist >= output.count {
                throw ArchiveReaderError.corruptXz("Invalid LZMA rep distance.")
            }
        }

        if !isRep {
            let dist = state.repDistances[0]
            if dist >= output.count {
                throw ArchiveReaderError.corruptXz("Invalid LZMA distance.")
            }
        }
        let distance = state.repDistances[0]
        let copyStart = output.count - distance - (isRep ? 0 : 1)
        if copyStart < 0 || copyStart >= output.count {
            throw ArchiveReaderError.corruptXz("Invalid LZMA copy offset.")
        }
        for offset in 0..<length {
            output.append(output[copyStart + offset])
        }
        _ = chunkOutCount
    }

    private static func decodeLen(
        _ reader: inout MsbLzmaBitReader,
        probs: inout LenDecoderProbs,
        posState: Int
    ) throws -> Int {
        if try decodeBit(&reader, probs: &probs.choice, index: 0) == 0 {
            return try decodeBitTree(&reader, probs: &probs.low[posState], bits: 3)
        }
        if try decodeBit(&reader, probs: &probs.choice, index: 1) == 0 {
            return 8 + (try decodeBitTree(&reader, probs: &probs.mid[posState], bits: 3))
        }
        return 16 + (try decodeBitTree(&reader, probs: &probs.high, bits: 8))
    }

    private static func decodeDistance(
        _ reader: inout MsbLzmaBitReader,
        state: inout LzmaState,
        len: Int,
        distSlot: Int
    ) throws -> Int {
        if distSlot < 4 {
            return distSlot
        }
        let numDirectBits = (distSlot >> 1) - 1
        var distance = (2 | (distSlot & 1)) << numDirectBits
        if distSlot < state.endPosModelIndex {
            let posSlot = distSlot - 4
            let offset = ((2 | (distSlot & 1)) << (numDirectBits - 1))
            let posReduced = try decodeReverseBitTree(&reader, probs: &state.posDecoders, startOffset: offset, bits: numDirectBits)
            distance += posReduced
            _ = posSlot
        } else {
            distance += try decodeDirectBits(&reader, numBits: numDirectBits - 4) << 4
            distance += try decodeReverseBitTree(&reader, probs: &state.alignProbs, startOffset: 0, bits: 4)
        }
        return distance
    }

    private static func decodeBit(_ reader: inout MsbLzmaBitReader, probs: inout [UInt16], index: Int) throws -> Int {
        let prob = Int(probs[index])
        let bound = (reader.range >> 11) * UInt32(prob)
        if reader.code < bound {
            reader.range = bound
            probs[index] = UInt16(prob + ((2048 - prob) >> 5))
            try normalize(&reader)
            return 0
        } else {
            reader.range -= bound
            reader.code -= bound
            probs[index] = UInt16(prob - (prob >> 5))
            try normalize(&reader)
            return 1
        }
    }

    private static func readBitPlain(_ reader: inout MsbLzmaBitReader) throws -> Int {
        try normalize(&reader)
        reader.range >>= 1
        if reader.code >= reader.range {
            reader.code -= reader.range
            return 1
        }
        return 0
    }

    private static func normalize(_ reader: inout MsbLzmaBitReader) throws {
        if reader.range < 0x0100_0000 {
            reader.range <<= 8
            reader.code = (reader.code << 8) | UInt32(try reader.readByte())
        }
    }

    private static func decodeBitTree(_ reader: inout MsbLzmaBitReader, probs: inout [UInt16], bits: Int) throws -> Int {
        var m = 1
        for _ in 0..<bits {
            m = (m << 1) | (try decodeBit(&reader, probs: &probs, index: m))
        }
        return m - (1 << bits)
    }

    private static func decodeReverseBitTree(
        _ reader: inout MsbLzmaBitReader,
        probs: inout [UInt16],
        startOffset: Int,
        bits: Int
    ) throws -> Int {
        var m = 1
        var symbol = 0
        for i in 0..<bits {
            let bit = try decodeBit(&reader, probs: &probs, index: startOffset + m)
            m = (m << 1) | bit
            symbol |= bit << i
        }
        return symbol
    }

    private static func decodeDirectBits(_ reader: inout MsbLzmaBitReader, numBits: Int) throws -> Int {
        var result = 0
        for _ in 0..<numBits {
            result <<= 1
            result |= try readBitPlain(&reader)
        }
        return result
    }

    private struct LenDecoderProbs {
        var choice: [UInt16] = [1024, 1024]
        var low: [[UInt16]] = Array(repeating: Array(repeating: 1024, count: 8), count: 16)
        var mid: [[UInt16]] = Array(repeating: Array(repeating: 1024, count: 8), count: 16)
        var high: [UInt16] = Array(repeating: 1024, count: 256)
    }

    private struct LzmaState {
        var dictionarySize: Int = 1 << 24
        var state: Int = 0
        var pbMask: Int = 3
        var isMatch: [UInt16] = Array(repeating: 1024, count: 12)
        var isRep: [UInt16] = Array(repeating: 1024, count: 12)
        var isRepG0: [UInt16] = Array(repeating: 1024, count: 12)
        var isRepG1: [UInt16] = Array(repeating: 1024, count: 12)
        var isRepG2: [UInt16] = Array(repeating: 1024, count: 12)
        var isRep0Long: [[UInt16]] = Array(repeating: Array(repeating: 1024, count: 16), count: 12)
        var literalProbs: [[UInt16]] = Array(repeating: Array(repeating: 1024, count: 768), count: 8)
        var matchLenDecoder = LenDecoderProbs()
        var repLenDecoder = LenDecoderProbs()
        var posSlotProbs: [UInt16] = Array(repeating: 1024, count: 64)
        var posDecoders: [UInt16] = Array(repeating: 1024, count: 115)
        var alignProbs: [UInt16] = Array(repeating: 1024, count: 16)
        var repDistances: [Int] = [0, 0, 0, 0]
        var endPosModelIndex: Int = 14

        init() {}

        init(dictionarySize: Int) {
            self.dictionarySize = dictionarySize
        }

        mutating func resetState() {
            state = 0
            repDistances = [0, 0, 0, 0]
        }

        mutating func updateCharState() {
            if state < 4 {
                state = 0
            } else if state < 10 {
                state -= 3
            } else {
                state -= 6
            }
        }

        mutating func updateMatchState() {
            if state < 7 { state = 7 } else { state = 10 }
        }

        mutating func updateShortRepState() {
            if state < 7 { state = 9 } else { state = 11 }
        }

        mutating func updateLongRepState() {
            if state < 7 { state = 8 } else { state = 11 }
        }
    }
}

private struct MsbLzmaBitReader {
    let bytes: [UInt8]
    var byteIndex: Int = 1
    var range: UInt32 = 0xFFFF_FFFF
    var code: UInt32 = 0
    var bitPos: Int = 0

    init(bytes: [UInt8]) {
        self.bytes = bytes
        if bytes.count >= 5 {
            code = (UInt32(bytes[1]) << 24)
                | (UInt32(bytes[2]) << 16)
                | (UInt32(bytes[3]) << 8)
                | UInt32(bytes[4])
            self.byteIndex = 5
        } else {
            self.byteIndex = bytes.count
            self.code = 0
        }
    }

    mutating func readByte() throws -> UInt8 {
        if byteIndex >= bytes.count {
            return 0
        }
        let b = bytes[byteIndex]
        byteIndex += 1
        return b
    }
}
