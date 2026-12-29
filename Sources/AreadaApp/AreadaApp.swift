// SPDX-License-Identifier: AGPL-3.0-only
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import AreadaCore

public enum UITestFixtureLibrary {
    public static let fixtureFolderName = "AreadaUITestLibrary"

    public static func seedIfRequested() {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-UITestSeedLibrary") else { return }
        let fm = FileManager.default
        guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let folder = docs.appendingPathComponent(fixtureFolderName, isDirectory: true)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)

        // Create a real subfolder with a book inside for folder filter tests
        let subFolder = folder.appendingPathComponent("Fiction", isDirectory: true)
        try? fm.createDirectory(at: subFolder, withIntermediateDirectories: true)

        // 1. Real TXT note/book
        let txtURL = folder.appendingPathComponent("Welcome Note.txt")
        let txtContent = "# Notes\n\nOffline local reading works completely locally.\n\n# Ideas\n\nKeep the library fast and clean.\n"
        try? txtContent.write(to: txtURL, atomically: true, encoding: .utf8)

        // 2. Real Markdown document
        let mdURL = folder.appendingPathComponent("Guide.md")
        let mdContent = """
        # Areada Guide

        Areada is a minimal offline reader supporting **EPUB**, **PDF**, **TXT**, **FB2**, and **Markdown**.

        > Read offline without ads or tracking.

        - Local folder library
        - Bookmarks and progress
        - Custom themes and reading ruler
        """
        try? mdContent.write(to: mdURL, atomically: true, encoding: .utf8)

        // 3. Real FB2 document
        let fb2URL = folder.appendingPathComponent("Novel.fb2")
        let fb2Content = """
        <?xml version="1.0" encoding="utf-8"?>
        <FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0">
          <description>
            <title-info>
              <book-title>Sample FB2 Book</book-title>
              <author>
                <first-name>Ada</first-name>
                <last-name>Lovelace</last-name>
              </author>
            </title-info>
          </description>
          <body>
            <section>
              <title><p>Chapter One</p></title>
              <p>Hello from the first FB2 chapter.</p>
              <empty-line/>
              <p>Second paragraph of the chapter.</p>
            </section>
            <section>
              <title><p>Chapter Two</p></title>
              <p>Welcome to the second chapter.</p>
            </section>
          </body>
        </FictionBook>
        """
        try? fb2Content.write(to: fb2URL, atomically: true, encoding: .utf8)

        // 4. Real EPUB document (stored ZIP archive with container.xml, content.opf, chapter xhtml)
        let epubURL = folder.appendingPathComponent("Sample Story.epub")
        if let epubData = buildMinimalEpubData() {
            try? epubData.write(to: epubURL, options: .atomic)
        }

        // 5. Real PDF document (minimal valid 2-page PDF)
        let pdfURL = folder.appendingPathComponent("Manual.pdf")
        if let pdfData = buildMinimalPdfData() {
            try? pdfData.write(to: pdfURL, options: .atomic)
        }

        // 6. Nested folder with a book
        let nestedTxt = subFolder.appendingPathComponent("Fiction Story.txt")
        try? "A story inside a subfolder.".write(to: nestedTxt, atomically: true, encoding: .utf8)

        // Configure ReaderStateStore so the app opens directly into fixture folder
        let suiteName = "areada_reader"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        defaults.removePersistentDomain(forName: suiteName)
        let store = ReaderStateStore(userDefaults: defaults)
        let root = LibraryRoot(
            treeUriString: folder.standardizedFileURL.absoluteString,
            name: fixtureFolderName
        )
        store.saveLibraryRoots([root])
        store.saveHomeTabName("Collection")
        store.saveLibrarySortMode(.nameAsc)
        store.saveLibraryFileFilter(.all)
    }

    private static func buildMinimalEpubData() -> Data? {
        let containerXML = """
        <?xml version="1.0" encoding="utf-8"?>
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
          <rootfiles>
            <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
          </rootfiles>
        </container>
        """
        let contentOPF = """
        <?xml version="1.0" encoding="utf-8"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="2.0">
          <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
            <dc:title>Sample Story</dc:title>
          </metadata>
          <manifest>
            <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
            <item id="ch1" href="chapter1.xhtml" media-type="application/xhtml+xml"/>
            <item id="ch2" href="chapter2.xhtml" media-type="application/xhtml+xml"/>
          </manifest>
          <spine toc="ncx">
            <itemref idref="ch1"/>
            <itemref idref="ch2"/>
          </spine>
        </package>
        """
        let tocNCX = """
        <?xml version="1.0" encoding="utf-8"?>
        <ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
          <navMap>
            <navPoint id="n1" playOrder="1">
              <navLabel><text>Opening Chapter</text></navLabel>
              <content src="chapter1.xhtml"/>
            </navPoint>
            <navPoint id="n2" playOrder="2">
              <navLabel><text>Closing Chapter</text></navLabel>
              <content src="chapter2.xhtml"/>
            </navPoint>
          </navMap>
        </ncx>
        """
        let ch1 = """
        <?xml version="1.0" encoding="utf-8"?>
        <html xmlns="http://www.w3.org/1999/xhtml">
        <head><title>Opening Chapter</title></head>
        <body><h1>Opening Chapter</h1><p>Welcome to the EPUB reader in Areada.</p></body>
        </html>
        """
        let ch2 = """
        <?xml version="1.0" encoding="utf-8"?>
        <html xmlns="http://www.w3.org/1999/xhtml">
        <head><title>Closing Chapter</title></head>
        <body><h1>Closing Chapter</h1><p>Here is the second section.</p></body>
        </html>
        """

        let files: [(String, Data)] = [
            ("mimetype", Data("application/epub+zip".utf8)),
            ("META-INF/container.xml", Data(containerXML.utf8)),
            ("OEBPS/content.opf", Data(contentOPF.utf8)),
            ("OEBPS/toc.ncx", Data(tocNCX.utf8)),
            ("OEBPS/chapter1.xhtml", Data(ch1.utf8)),
            ("OEBPS/chapter2.xhtml", Data(ch2.utf8))
        ]
        return buildStoredZip(files: files)
    }

    private static func buildStoredZip(files: [(String, Data)]) -> Data {
        var out = Data()
        var centralDir = Data()
        var offsets: [Int] = []

        for (name, payload) in files {
            offsets.append(out.count)
            let nameBytes = [UInt8](name.utf8)
            let crc = ZlibCodec.crc32([UInt8](payload))
            let size = UInt32(payload.count)

            // Local file header
            out.append(contentsOf: [0x50, 0x4B, 0x03, 0x04])
            appendU16LE(&out, 20) // version needed
            appendU16LE(&out, 0x0800) // UTF-8 flag
            appendU16LE(&out, 0) // stored
            appendU16LE(&out, 0) // mod time
            appendU16LE(&out, 0) // mod date
            appendU32LE(&out, crc)
            appendU32LE(&out, size)
            appendU32LE(&out, size)
            appendU16LE(&out, UInt16(nameBytes.count))
            appendU16LE(&out, 0)
            out.append(contentsOf: nameBytes)
            out.append(payload)
        }

        let cdStart = out.count
        for (idx, (name, payload)) in files.enumerated() {
            let nameBytes = [UInt8](name.utf8)
            let crc = ZlibCodec.crc32([UInt8](payload))
            let size = UInt32(payload.count)

            centralDir.append(contentsOf: [0x50, 0x4B, 0x01, 0x02])
            appendU16LE(&centralDir, 20)
            appendU16LE(&centralDir, 20)
            appendU16LE(&centralDir, 0x0800)
            appendU16LE(&centralDir, 0)
            appendU16LE(&centralDir, 0)
            appendU16LE(&centralDir, 0)
            appendU32LE(&centralDir, crc)
            appendU32LE(&centralDir, size)
            appendU32LE(&centralDir, size)
            appendU16LE(&centralDir, UInt16(nameBytes.count))
            appendU16LE(&centralDir, 0)
            appendU16LE(&centralDir, 0)
            appendU16LE(&centralDir, 0)
            appendU16LE(&centralDir, 0)
            appendU32LE(&centralDir, 0)
            appendU32LE(&centralDir, UInt32(offsets[idx]))
            centralDir.append(contentsOf: nameBytes)
        }

        out.append(centralDir)
        let cdSize = UInt32(centralDir.count)
        let totalEntries = UInt16(files.count)
        // EOCD
        out.append(contentsOf: [0x50, 0x4B, 0x05, 0x06])
        appendU16LE(&out, 0)
        appendU16LE(&out, 0)
        appendU16LE(&out, totalEntries)
        appendU16LE(&out, totalEntries)
        appendU32LE(&out, cdSize)
        appendU32LE(&out, UInt32(cdStart))
        appendU16LE(&out, 0)
        return out
    }

    private static func appendU16LE(_ data: inout Data, _ val: UInt16) {
        data.append(UInt8(val & 0xFF))
        data.append(UInt8((val >> 8) & 0xFF))
    }

    private static func appendU32LE(_ data: inout Data, _ val: UInt32) {
        data.append(UInt8(val & 0xFF))
        data.append(UInt8((val >> 8) & 0xFF))
        data.append(UInt8((val >> 16) & 0xFF))
        data.append(UInt8((val >> 24) & 0xFF))
    }

    private static func buildMinimalPdfData() -> Data? {
        var objects: [String] = []
        objects.append("1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n")
        objects.append("2 0 obj\n<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>\nendobj\n")
        objects.append("3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 5 0 R /Resources << /Font << /F1 6 0 R >> >> >>\nendobj\n")
        objects.append("4 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 7 0 R /Resources << /Font << /F1 6 0 R >> >> >>\nendobj\n")
        let stream1 = "BT /F1 20 Tf 72 700 Td (Areada PDF Page One) Tj ET"
        objects.append("5 0 obj\n<< /Length \(stream1.utf8.count) >>\nstream\n\(stream1)\nendstream\nendobj\n")
        objects.append("6 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>\nendobj\n")
        let stream2 = "BT /F1 20 Tf 72 700 Td (Areada PDF Page Two) Tj ET"
        objects.append("7 0 obj\n<< /Length \(stream2.utf8.count) >>\nstream\n\(stream2)\nendstream\nendobj\n")

        var pdf = "%PDF-1.4\n"
        var offsets: [Int] = [0]
        for obj in objects {
            offsets.append(pdf.utf8.count)
            pdf += obj
        }
        let xrefPos = pdf.utf8.count
        pdf += "xref\n0 \(objects.count + 1)\n"
        pdf += "0000000000 65535 f \n"
        for i in 1...objects.count {
            pdf += String(format: "%010d 00000 n \n", offsets[i])
        }
        pdf += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(xrefPos)\n%%EOF\n"
        return Data(pdf.utf8)
    }
}

public enum AreadaLocalImporter {
    public static func importFile(from sourceURL: URL, cacheDirectory: URL) -> URL? {
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        let importsDir = docs.appendingPathComponent("Imports", isDirectory: true)
        try? fm.createDirectory(at: importsDir, withIntermediateDirectories: true)
        let targetURL = importsDir.appendingPathComponent(sourceURL.lastPathComponent)
        let accessing = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessing { sourceURL.stopAccessingSecurityScopedResource() }
        }
        do {
            if fm.fileExists(atPath: targetURL.path) {
                try fm.removeItem(at: targetURL)
            }
            try fm.copyItem(at: sourceURL, to: targetURL)
            return targetURL
        } catch {
            return sourceURL
        }
    }
}

@main
public struct AreadaApp: App {
    @StateObject private var viewModel = ReaderViewModel()
    @Environment(\.scenePhase) private var scenePhase

    public init() {
        UITestFixtureLibrary.seedIfRequested()
    }

    public var body: some Scene {
        WindowGroup {
            AreadaRootView(viewModel: viewModel)
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                viewModel.initialize()
            }
        }
    }
}
