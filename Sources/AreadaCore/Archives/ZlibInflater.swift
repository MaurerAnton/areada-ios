// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

public enum InflateError: Error, LocalizedError {
    case invalidHeader
    case truncatedStream
    case invalidBlockType
    case invalidStoredLength
    case invalidSymbol
    case invalidDistance
    case invalidCodeLength
    case checksumMismatch
    case corruptData

    public var errorDescription: String? {
        switch self {
        case .invalidHeader: return "Invalid compressed stream header."
        case .truncatedStream: return "Compressed stream ended unexpectedly."
        case .invalidBlockType: return "Invalid deflate block type."
        case .invalidStoredLength: return "Invalid stored block length."
        case .invalidSymbol: return "Invalid Huffman symbol."
        case .invalidDistance: return "Invalid deflate back-reference distance."
        case .invalidCodeLength: return "Invalid dynamic Huffman code length."
        case .checksumMismatch: return "Compressed stream checksum mismatch."
        case .corruptData: return "Corrupt compressed stream."
        }
    }
}

public struct HuffmanTable {
    public let count: [Int]
    public let symbols: [Int]

    public init(lengths: [Int], maxBits: Int) throws {
        var counts = Array(repeating: 0, count: maxBits + 1)
        for len in lengths {
            if len < 0 || len > maxBits { throw InflateError.invalidCodeLength }
            if len > 0 { counts[len] += 1 }
        }
        var offsets = Array(repeating: 0, count: maxBits + 1)
        var sum = 0
        for bits in 1...maxBits {
            offsets[bits] = sum
            sum += counts[bits]
        }
        var syms = Array(repeating: 0, count: sum)
        for (symbol, len) in lengths.enumerated() where len > 0 {
            syms[offsets[len]] = symbol
            offsets[len] += 1
        }
        self.count = counts
        self.symbols = syms
    }
}

private struct LSBitReader {
    let data: [UInt8]
    var byteIndex: Int
    var bitBuffer: UInt32 = 0
    var bitCount: Int = 0

    init(data: [UInt8], offset: Int = 0) {
        self.data = data
        self.byteIndex = offset
    }

    mutating func ensureBits(_ n: Int) throws {
        while bitCount < n {
            if byteIndex >= data.count {
                throw InflateError.truncatedStream
            }
            bitBuffer |= UInt32(data[byteIndex]) << UInt32(bitCount)
            byteIndex += 1
            bitCount += 8
        }
    }

    mutating func readBits(_ n: Int) throws -> Int {
        if n == 0 { return 0 }
        try ensureBits(n)
        let mask: UInt32 = n == 32 ? 0xFFFF_FFFF : ((1 << UInt32(n)) - 1)
        let value = Int(bitBuffer & mask)
        bitBuffer >>= UInt32(n)
        bitCount -= n
        return value
    }

    mutating func alignToByte() {
        let drop = bitCount % 8
        if drop > 0 {
            bitBuffer >>= UInt32(drop)
            bitCount -= drop
        }
    }

    mutating func readAlignedByte() throws -> UInt8 {
        if bitCount >= 8 {
            let b = UInt8(bitBuffer & 0xFF)
            bitBuffer >>= 8
            bitCount -= 8
            return b
        }
        if byteIndex >= data.count {
            throw InflateError.truncatedStream
        }
        let b = data[byteIndex]
        byteIndex += 1
        return b
    }

    mutating func decodeSymbol(_ table: HuffmanTable) throws -> Int {
        var code = 0
        var first = 0
        var index = 0
        for len in 1..<table.count.count {
            let bit = try readBits(1)
            code |= bit
            let count = table.count[len]
            if code - count < first {
                return table.symbols[index + (code - first)]
            }
            index += count
            first += count
            first <<= 1
            code <<= 1
        }
        throw InflateError.invalidSymbol
    }

    mutating func remainingBytes() -> [UInt8] {
        alignToByte()
        var out: [UInt8] = []
        if bitCount >= 8 {
            out.append(UInt8(bitBuffer & 0xFF))
            bitBuffer >>= 8
            bitCount -= 8
        }
        if byteIndex < data.count {
            out.append(contentsOf: data[byteIndex...])
        }
        return out
    }
}

public enum DeflateDecoder {
    fileprivate static let lengthBase = [
        3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31,
        35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258
    ]
    fileprivate static let lengthExtra = [
        0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2,
        3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0
    ]
    fileprivate static let distBase = [
        1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193,
        257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145,
        8193, 12289, 16385, 24577
    ]
    fileprivate static let distExtra = [
        0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6,
        7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13
    ]
    fileprivate static let codeLengthOrder = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]

    public static func inflateRaw(_ input: [UInt8], maxOutput: Int? = nil) throws -> [UInt8] {
        var reader = LSBitReader(data: input, offset: 0)
        return try inflateRawStream(&reader, maxOutput: maxOutput)
    }

    public static func inflateRawWithTrailingBytes(_ input: [UInt8], maxOutput: Int? = nil) throws -> (output: [UInt8], consumed: Int) {
        var reader = LSBitReader(data: input, offset: 0)
        let out = try inflateRawStream(&reader, maxOutput: maxOutput)
        let remaining = reader.remainingBytes()
        let consumed = max(input.count - remaining.count, 0)
        return (out, consumed)
    }

    private static func inflateRawStream(_ reader: inout LSBitReader, maxOutput: Int?) throws -> [UInt8] {
        var output: [UInt8] = []
        output.reserveCapacity(min(inputHintCount(reader.data.count), maxOutput ?? 1_048_576))

        repeat {
            let bfinal = try reader.readBits(1)
            let btype = try reader.readBits(2)

            switch btype {
            case 0:
                reader.alignToByte()
                let lenLo = Int(try reader.readAlignedByte())
                let lenHi = Int(try reader.readAlignedByte())
                let nlenLo = Int(try reader.readAlignedByte())
                let nlenHi = Int(try reader.readAlignedByte())
                let len = lenLo | (lenHi << 8)
                let nlen = nlenLo | (nlenHi << 8)
                guard (len ^ 0xFFFF) == nlen else {
                    throw InflateError.invalidStoredLength
                }
                for _ in 0..<len {
                    output.append(try reader.readAlignedByte())
                    try checkMaxOutput(output.count, maxOutput: maxOutput)
                }

            case 1:
                let litTable = try HuffmanTable(lengths: fixedLiteralLengths(), maxBits: 9)
                let distTable = try HuffmanTable(lengths: fixedDistanceLengths(), maxBits: 5)
                try inflateBlock(&reader, litTable: litTable, distTable: distTable, output: &output, maxOutput: maxOutput)

            case 2:
                let litCount = try reader.readBits(5) + 257
                let distCount = try reader.readBits(5) + 1
                let codeLenCount = try reader.readBits(4) + 4
                guard litCount <= 286, distCount <= 30 else {
                    throw InflateError.invalidCodeLength
                }
                var codeLengthLengths = Array(repeating: 0, count: 19)
                for i in 0..<codeLenCount {
                    codeLengthLengths[codeLengthOrder[i]] = try reader.readBits(3)
                }
                let codeLenTable = try HuffmanTable(lengths: codeLengthLengths, maxBits: 7)
                let totalLengths = litCount + distCount
                var allLengths: [Int] = []
                allLengths.reserveCapacity(totalLengths)
                while allLengths.count < totalLengths {
                    let sym = try reader.decodeSymbol(codeLenTable)
                    if sym < 16 {
                        allLengths.append(sym)
                    } else if sym == 16 {
                        guard let last = allLengths.last else { throw InflateError.invalidCodeLength }
                        let repeatCount = try reader.readBits(2) + 3
                        allLengths.append(contentsOf: repeatElement(last, count: repeatCount))
                    } else if sym == 17 {
                        let repeatCount = try reader.readBits(3) + 3
                        allLengths.append(contentsOf: repeatElement(0, count: repeatCount))
                    } else if sym == 18 {
                        let repeatCount = try reader.readBits(7) + 11
                        allLengths.append(contentsOf: repeatElement(0, count: repeatCount))
                    } else {
                        throw InflateError.invalidCodeLength
                    }
                    if allLengths.count > totalLengths {
                        throw InflateError.invalidCodeLength
                    }
                }
                let litLengths = Array(allLengths[0..<litCount])
                let distLengths = Array(allLengths[litCount..<totalLengths])
                let litTable = try HuffmanTable(lengths: litLengths, maxBits: 15)
                let distTable = try HuffmanTable(lengths: distLengths, maxBits: 15)
                try inflateBlock(&reader, litTable: litTable, distTable: distTable, output: &output, maxOutput: maxOutput)

            default:
                throw InflateError.invalidBlockType
            }

            if bfinal == 1 {
                break
            }
        } while true

        return output
    }

    private static func inputHintCount(_ bytes: Int) -> Int {
        max(bytes * 3, 256)
    }

    private static func checkMaxOutput(_ count: Int, maxOutput: Int?) throws {
        if let maxOutput, count > maxOutput {
            throw InflateError.corruptData
        }
    }

    fileprivate static func fixedLiteralLengths() -> [Int] {
        var lengths = Array(repeating: 0, count: 288)
        for i in 0...143 { lengths[i] = 8 }
        for i in 144...255 { lengths[i] = 9 }
        for i in 256...279 { lengths[i] = 7 }
        for i in 280...287 { lengths[i] = 8 }
        return lengths
    }

    fileprivate static func fixedDistanceLengths() -> [Int] {
        Array(repeating: 5, count: 32)
    }

    fileprivate static func inflateBlock(
        _ reader: inout LSBitReader,
        litTable: HuffmanTable,
        distTable: HuffmanTable,
        output: inout [UInt8],
        maxOutput: Int?
    ) throws {
        while true {
            let symbol = try reader.decodeSymbol(litTable)
            if symbol < 256 {
                output.append(UInt8(symbol))
                try checkMaxOutput(output.count, maxOutput: maxOutput)
            } else if symbol == 256 {
                return
            } else {
                let lenIndex = symbol - 257
                guard lenIndex >= 0, lenIndex < lengthBase.count else {
                    throw InflateError.invalidSymbol
                }
                let extraLen = try reader.readBits(lengthExtra[lenIndex])
                let length = lengthBase[lenIndex] + extraLen
                let distSymbol = try reader.decodeSymbol(distTable)
                guard distSymbol >= 0, distSymbol < distBase.count else {
                    throw InflateError.invalidDistance
                }
                let extraDist = try reader.readBits(distExtra[distSymbol])
                let distance = distBase[distSymbol] + extraDist
                guard distance > 0, distance <= output.count else {
                    throw InflateError.invalidDistance
                }
                let start = output.count - distance
                for offset in 0..<length {
                    output.append(output[start + offset])
                }
                try checkMaxOutput(output.count, maxOutput: maxOutput)
            }
        }
    }
}

public enum ZlibCodec {
    public static func adler32(_ data: [UInt8]) -> UInt32 {
        var a: UInt32 = 1
        var b: UInt32 = 0
        let mod: UInt32 = 65521
        var i = 0
        while i < data.count {
            let chunkEnd = min(i + 5552, data.count)
            while i < chunkEnd {
                a += UInt32(data[i])
                b += a
                i += 1
            }
            a %= mod
            b %= mod
        }
        return (b << 16) | a
    }

    public static func crc32(_ data: [UInt8]) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                let mask: UInt32 = (crc & 1) != 0 ? 0xEDB8_8320 : 0
                crc = (crc >> 1) ^ mask
            }
        }
        return crc ^ 0xFFFF_FFFF
    }

    public static func inflateZlib(_ input: [UInt8], maxOutput: Int? = nil) throws -> [UInt8] {
        guard input.count >= 6 else { throw InflateError.truncatedStream }
        let cmf = input[0]
        let flg = input[1]
        let cm = cmf & 0x0F
        let cinfo = cmf >> 4
        guard cm == 8, cinfo <= 7 else { throw InflateError.invalidHeader }
        guard ((Int(cmf) << 8) | Int(flg)) % 31 == 0 else { throw InflateError.invalidHeader }
        var offset = 2
        if (flg & 0x20) != 0 {
            offset += 4
        }
        guard offset + 4 <= input.count else { throw InflateError.truncatedStream }

        var reader = LSBitReader(data: input, offset: offset)
        let out = try DeflateDecoder.inflateRawStreamPublic(&reader, maxOutput: maxOutput)
        let remaining = reader.remainingBytes()
        guard remaining.count >= 4 else { throw InflateError.truncatedStream }
        let expectedAdler = (UInt32(remaining[0]) << 24)
            | (UInt32(remaining[1]) << 16)
            | (UInt32(remaining[2]) << 8)
            | UInt32(remaining[3])
        let actualAdler = adler32(out)
        if actualAdler != expectedAdler {
            throw InflateError.checksumMismatch
        }
        return out
    }

    public static func inflateGzip(_ input: [UInt8], maxOutput: Int? = nil) throws -> [UInt8] {
        var offset = 0
        var result: [UInt8] = []
        repeat {
            guard offset + 10 <= input.count else { throw InflateError.truncatedStream }
            guard input[offset] == 0x1F, input[offset + 1] == 0x8B, input[offset + 2] == 0x08 else {
                throw InflateError.invalidHeader
            }
            let flags = input[offset + 3]
            offset += 10
            if (flags & 0x04) != 0 {
                guard offset + 2 <= input.count else { throw InflateError.truncatedStream }
                let xlen = Int(input[offset]) | (Int(input[offset + 1]) << 8)
                offset += 2 + xlen
            }
            if (flags & 0x08) != 0 {
                while offset < input.count && input[offset] != 0 { offset += 1 }
                offset += 1
            }
            if (flags & 0x10) != 0 {
                while offset < input.count && input[offset] != 0 { offset += 1 }
                offset += 1
            }
            if (flags & 0x02) != 0 {
                offset += 2
            }
            guard offset <= input.count else { throw InflateError.truncatedStream }

            var reader = LSBitReader(data: input, offset: offset)
            let memberOut = try DeflateDecoder.inflateRawStreamPublic(&reader, maxOutput: maxOutput)
            let remaining = reader.remainingBytes()
            guard remaining.count >= 8 else { throw InflateError.truncatedStream }
            let expectedCrc = UInt32(remaining[0])
                | (UInt32(remaining[1]) << 8)
                | (UInt32(remaining[2]) << 16)
                | (UInt32(remaining[3]) << 24)
            let actualCrc = crc32(memberOut)
            if actualCrc != expectedCrc {
                throw InflateError.checksumMismatch
            }
            result.append(contentsOf: memberOut)
            let consumed = input.count - remaining.count + 8
            offset = consumed
        } while offset < input.count
        return result
    }
}

private extension DeflateDecoder {
    static func inflateRawStreamPublic(_ reader: inout LSBitReader, maxOutput: Int?) throws -> [UInt8] {
        var out: [UInt8] = []
        repeat {
            let bfinal = try reader.readBits(1)
            let btype = try reader.readBits(2)
            if btype == 0 {
                reader.alignToByte()
                let l0 = Int(try reader.readAlignedByte())
                let l1 = Int(try reader.readAlignedByte())
                let nl0 = Int(try reader.readAlignedByte())
                let nl1 = Int(try reader.readAlignedByte())
                let len = l0 | (l1 << 8)
                let nlen = nl0 | (nl1 << 8)
                guard (len ^ 0xFFFF) == nlen else { throw InflateError.invalidStoredLength }
                for _ in 0..<len {
                    out.append(try reader.readAlignedByte())
                }
            } else if btype == 1 {
                let lit = try HuffmanTable(lengths: fixedLiteralLengths(), maxBits: 9)
                let dist = try HuffmanTable(lengths: fixedDistanceLengths(), maxBits: 5)
                try inflateBlock(&reader, litTable: lit, distTable: dist, output: &out, maxOutput: maxOutput)
            } else if btype == 2 {
                let litCount = try reader.readBits(5) + 257
                let distCount = try reader.readBits(5) + 1
                let codeLenCount = try reader.readBits(4) + 4
                guard litCount <= 286, distCount <= 30 else { throw InflateError.invalidCodeLength }
                var codeLenLengths = Array(repeating: 0, count: 19)
                for i in 0..<codeLenCount {
                    codeLenLengths[codeLengthOrder[i]] = try reader.readBits(3)
                }
                let codeLenTable = try HuffmanTable(lengths: codeLenLengths, maxBits: 7)
                let total = litCount + distCount
                var all: [Int] = []
                all.reserveCapacity(total)
                while all.count < total {
                    let sym = try reader.decodeSymbol(codeLenTable)
                    if sym < 16 {
                        all.append(sym)
                    } else if sym == 16 {
                        guard let last = all.last else { throw InflateError.invalidCodeLength }
                        let cnt = try reader.readBits(2) + 3
                        all.append(contentsOf: repeatElement(last, count: cnt))
                    } else if sym == 17 {
                        let cnt = try reader.readBits(3) + 3
                        all.append(contentsOf: repeatElement(0, count: cnt))
                    } else if sym == 18 {
                        let cnt = try reader.readBits(7) + 11
                        all.append(contentsOf: repeatElement(0, count: cnt))
                    } else {
                        throw InflateError.invalidCodeLength
                    }
                    if all.count > total { throw InflateError.invalidCodeLength }
                }
                let lit = try HuffmanTable(lengths: Array(all[0..<litCount]), maxBits: 15)
                let dist = try HuffmanTable(lengths: Array(all[litCount..<total]), maxBits: 15)
                try inflateBlock(&reader, litTable: lit, distTable: dist, output: &out, maxOutput: maxOutput)
            } else {
                throw InflateError.invalidBlockType
            }
            if bfinal == 1 { break }
        } while true
        return out
    }

    static func lengthBaseArr() -> [Int] { lengthBase }
    static func lengthExtraArr() -> [Int] { lengthExtra }
    static func distBaseArr() -> [Int] { distBase }
    static func distExtraArr() -> [Int] { distExtra }
    static func codeOrderArr() -> [Int] { codeLengthOrder }
}
