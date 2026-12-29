// SPDX-License-Identifier: AGPL-3.0-only
import XCTest
@testable import AreadaCore

final class ArchivesTests: XCTestCase {

    func testAdler32AndCrc32KnownVectors() {
        let empty = [UInt8]()
        XCTAssertEqual(ZlibCodec.adler32(empty), 1)
        XCTAssertEqual(ZlibCodec.crc32(empty), 0)

        let abc = Array("123456789".utf8)
        XCTAssertEqual(ZlibCodec.crc32(abc), 0xCBF4_3926)
        XCTAssertEqual(ZlibCodec.adler32(Array("Wikipedia".utf8)), 0x11E6_0398)
    }

    func testZlibInflateAndGzipInflateRoundTrip() throws {
        // Fixed stored-block zlib stream for "Hello" (0x78 0x01 0x01 0x05 0x00 0xFA 0xFF Hello + adler32)
        let hello: [UInt8] = Array("Hello".utf8)
        let adler = ZlibCodec.adler32(hello)
        var zlibBytes: [UInt8] = [0x78, 0x01, 0x01, 0x05, 0x00, 0xFA, 0xFF]
        zlibBytes.append(contentsOf: hello)
        zlibBytes.append(UInt8((adler >> 24) & 0xFF))
        zlibBytes.append(UInt8((adler >> 16) & 0xFF))
        zlibBytes.append(UInt8((adler >> 8) & 0xFF))
        zlibBytes.append(UInt8(adler & 0xFF))

        let inflated = try ZlibCodec.inflateZlib(zlibBytes)
        XCTAssertEqual(String(bytes: inflated, encoding: .utf8), "Hello")

        // Bad checksum should fail
        var corrupted = zlibBytes
        corrupted[corrupted.count - 1] ^= 0xFF
        XCTAssertThrowsError(try ZlibCodec.inflateZlib(corrupted))

        // Valid gzip stream wrapping stored block "Hello"
        let crc = ZlibCodec.crc32(hello)
        var gz: [UInt8] = [0x1F, 0x8B, 0x08, 0x00, 0, 0, 0, 0, 0, 0xFF]
        gz.append(contentsOf: [0x01, 0x05, 0x00, 0xFA, 0xFF])
        gz.append(contentsOf: hello)
        gz.append(UInt8(crc & 0xFF))
        gz.append(UInt8((crc >> 8) & 0xFF))
        gz.append(UInt8((crc >> 16) & 0xFF))
        gz.append(UInt8((crc >> 24) & 0xFF))
        gz.append(contentsOf: [0x05, 0, 0, 0]) // ISIZE
        let gunzipped = try ZlibCodec.inflateGzip(gz)
        XCTAssertEqual(String(bytes: gunzipped, encoding: .utf8), "Hello")
    }

    func testZipArchiveListExtractAndBookContainer() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("areada_zip_test_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let zipURL = tmpDir.appendingPathComponent("books.zip")
        let payload = Data("Hello ZIP World".utf8)
        let zipData = TestArchiveHelpers.buildStoredZip([
            ("Folder/", Data()),
            ("Folder/Story.epub", payload),
            ("__MACOSX/Folder/._Story.epub", Data("junk".utf8)),
            ("readme.png", Data([1, 2, 3]))
        ])
        try zipData.write(to: zipURL, options: .atomic)

        let entries = try ZipArchiveReader.listEntries(path: zipURL.path)
        XCTAssertEqual(entries.count, 4)

        let data = try ZipArchiveReader.readEntryData(archiveURL: zipURL, entryName: "Folder/Story.epub")
        XCTAssertEqual(data, payload)

        let supported = try ZipBookContainer.listSupportedEntries(archiveURL: zipURL)
        XCTAssertEqual(supported.count, 1)
        XCTAssertEqual(supported[0].entryName, "Folder/Story.epub")
        XCTAssertEqual(supported[0].type, .epub)

        let cacheDir = tmpDir.appendingPathComponent("cache", isDirectory: true)
        let extracted = try ZipBookContainer.extractEntry(entry: supported[0], cacheDirectory: cacheDir)
        XCTAssertEqual(extracted.uriString, supported[0].uriString)
        XCTAssertEqual(extracted.title, "Story")
        XCTAssertNotNil(extracted.localFilePath)
    }

    func testTarParsingAndArchiveContainerListing() throws {
        let tarData = TestArchiveHelpers.buildTar([
            ("books/", Data()),
            ("books/Novel.fb2", Data("<FictionBook/>".utf8)),
            ("books/ignore.png", Data([9, 8, 7]))
        ])
        let entries = try ArchiveReader.parseTar(tarData)
        XCTAssertEqual(entries.count, 3)
        XCTAssertTrue(entries[0].isDirectory)
        XCTAssertEqual(entries[1].name, "books/Novel.fb2")

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("areada_tar_test_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let tarURL = tmpDir.appendingPathComponent("pack.tar")
        try tarData.write(to: tarURL, options: .atomic)

        let supported = try ArchiveBookContainer.listSupportedEntries(archiveURL: tarURL)
        XCTAssertEqual(supported.count, 1)
        XCTAssertEqual(supported[0].entryName, "books/Novel.fb2")
        XCTAssertTrue(supported[0].isArchiveEntry)

        let cacheDir = tmpDir.appendingPathComponent("cache", isDirectory: true)
        let extracted = try ArchiveBookContainer.extractEntry(entry: supported[0], cacheDirectory: cacheDir)
        XCTAssertEqual(extracted.type, .fb2)
    }

    func testSingleGzArchiveDecodesTarGz() throws {
        let tarData = TestArchiveHelpers.buildTar([
            ("Single.pdf", Data("%PDF-1.4".utf8))
        ])
        // Wrap tarData in gzip using Python pre-computed header or manual deflate stored blocks
        let gzData = TestArchiveHelpers.wrapStoredGzip(tarData)
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("areada_tgz_test_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let tgzURL = tmpDir.appendingPathComponent("books.tar.gz")
        try gzData.write(to: tgzURL, options: .atomic)

        let supported = try ArchiveBookContainer.listSupportedEntries(archiveURL: tgzURL)
        XCTAssertEqual(supported.count, 1)
        XCTAssertEqual(supported[0].entryName, "Single.pdf")
    }

    func testSevenZipReaderRejectsInvalidArchive() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("areada_7z_test_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let badURL = tmpDir.appendingPathComponent("corrupt.7z")
        try Data("not a 7z archive".utf8).write(to: badURL)
        XCTAssertThrowsError(try SevenZipReader.listEntries(url: badURL))
    }

    func testBzip2RejectsInvalidHeader() {
        XCTAssertThrowsError(try Bzip2Decoder.decompress([0x00, 0x01, 0x02, 0x03]))
    }

    func testXzRejectsInvalidHeader() {
        XCTAssertThrowsError(try XzDecoder.decompress([0x00, 0x01, 0x02]))
    }
}

extension TestArchiveHelpers {
    static func buildTar(_ files: [(String, Data)]) -> Data {
        var out = Data()
        for (name, data) in files {
            var header = [UInt8](repeating: 0, count: 512)
            let nameBytes = Array(name.utf8.prefix(100))
            for (i, b) in nameBytes.enumerated() { header[i] = b }
            let modeStr = "0000644"
            for (i, b) in Array(modeStr.utf8).enumerated() { header[100 + i] = b }
            let sizeStr = String(format: "%011o", data.count)
            for (i, b) in Array(sizeStr.utf8).enumerated() { header[124 + i] = b }
            header[156] = name.hasSuffix("/") ? 53 : 48
            for i in 148..<156 { header[i] = 32 }
            var checksum = header.reduce(0) { $0 + Int($1) }
            let checkStr = String(format: "%06o", checksum)
            for (i, b) in Array(checkStr.utf8).enumerated() { header[148 + i] = b }
            header[154] = 0
            header[155] = 32
            _ = checksum
            out.append(contentsOf: header)
            if !data.isEmpty {
                out.append(data)
                let rem = data.count % 512
                if rem != 0 {
                    out.append(contentsOf: [UInt8](repeating: 0, count: 512 - rem))
                }
            }
        }
        out.append(contentsOf: [UInt8](repeating: 0, count: 1024))
        return out
    }

    static func wrapStoredGzip(_ raw: Data) -> Data {
        let bytes = [UInt8](raw)
        var gz: [UInt8] = [0x1F, 0x8B, 0x08, 0x00, 0, 0, 0, 0, 0, 0xFF]
        var pos = 0
        while pos < bytes.count {
            let chunkLen = min(bytes.count - pos, 65535)
            let isFinal: UInt8 = (pos + chunkLen >= bytes.count) ? 1 : 0
            gz.append(isFinal)
            let len = UInt16(chunkLen)
            let nlen = ~len
            gz.append(UInt8(len & 0xFF))
            gz.append(UInt8((len >> 8) & 0xFF))
            gz.append(UInt8(nlen & 0xFF))
            gz.append(UInt8((nlen >> 8) & 0xFF))
            gz.append(contentsOf: bytes[pos..<(pos + chunkLen)])
            pos += chunkLen
        }
        let crc = ZlibCodec.crc32(bytes)
        gz.append(UInt8(crc & 0xFF))
        gz.append(UInt8((crc >> 8) & 0xFF))
        gz.append(UInt8((crc >> 16) & 0xFF))
        gz.append(UInt8((crc >> 24) & 0xFF))
        let isize = UInt32(bytes.count & 0xFFFF_FFFF)
        gz.append(UInt8(isize & 0xFF))
        gz.append(UInt8((isize >> 8) & 0xFF))
        gz.append(UInt8((isize >> 16) & 0xFF))
        gz.append(UInt8((isize >> 24) & 0xFF))
        return Data(gz)
    }
}
