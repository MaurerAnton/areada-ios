// SPDX-License-Identifier: AGPL-3.0-only
import XCTest
@testable import AreadaCore

final class ParsersAndEnginesTests: XCTestCase {

    // MARK: - LocalTextExtractorTest

    func testExtractsTitleAndParagraphsFromFb2() {
        let xml = """
        <FictionBook>
            <description>
                <title-info>
                    <book-title> Tiny Book </book-title>
                    <author>
                        <first-name>Ada</first-name>
                        <last-name>Lovelace</last-name>
                    </author>
                </title-info>
            </description>
            <body>
                <section>
                    <title><p>Chapter One</p></title>
                    <p>Hello   world.</p>
                    <empty-line/>
                    <p>Second paragraph.</p>
                </section>
            </body>
        </FictionBook>
        """
        let document = LocalTextExtractor.readFb2Document(data: Data(xml.utf8))
        XCTAssertEqual(document.text, "Tiny Book\n\nChapter One\n\nHello world.\n\nSecond paragraph.")
        XCTAssertEqual(document.title, "Tiny Book")
        XCTAssertEqual(document.author, "Ada Lovelace")
    }

    func testExtractsFb2EntryFromZip() {
        let fb2 = """
        <FictionBook>
            <body>
                <section>
                    <p>Zipped text.</p>
                </section>
            </body>
        </FictionBook>
        """
        let zipData = TestArchiveHelpers.buildStoredZip([
            ("book.fb2", Data(fb2.utf8))
        ])
        let text = LocalTextExtractor.extractFb2Text(data: zipData)
        XCTAssertEqual(text, "Zipped text.")
    }

    func testReturnsEmptyWhenZipHasNoFb2Entry() {
        // Stored zip with valid XML inside non-fb2 file still falls back to first non-dir entry
        let zipData = TestArchiveHelpers.buildStoredZip([
            ("notes.txt", Data("not an fb2 document".utf8))
        ])
        let text = LocalTextExtractor.extractFb2Text(data: zipData)
        XCTAssertEqual(text, "")
    }

    func testFb2EngineParsesChaptersImagesAndRendersHtml() throws {
        let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <FictionBook>
            <description><title-info><book-title>Space Opera</book-title></title-info></description>
            <body>
                <section>
                    <title><p>Part I</p></title>
                    <subtitle>Subtitle</subtitle>
                    <p>First <emphasis>italic</emphasis> and <strong>bold</strong>.</p>
                    <poem><stanza><v>Line one</v></stanza></poem>
                    <image l:href="#pic1"/>
                </section>
                <section>
                    <title><p>Part II</p></title>
                    <p>Ending.</p>
                </section>
            </body>
            <binary id="pic1" content-type="image/png">iVBORw0KGgo=</binary>
        </FictionBook>
        """
        let book = try Fb2Engine.parse(data: Data(xml.utf8), fallbackTitle: "Fallback")
        XCTAssertEqual(book.title, "Space Opera")
        XCTAssertEqual(book.chapters.count, 2)
        XCTAssertEqual(book.chapters[0].title, "Part I")
        XCTAssertTrue(book.chapters[0].html.contains("<em>italic</em>"))
        XCTAssertTrue(book.chapters[0].html.contains("<strong>bold</strong>"))
        XCTAssertTrue(book.chapters[0].html.contains("data:image/png;base64,iVBORw0KGgo="))
        XCTAssertEqual(book.images["pic1"], "data:image/png;base64,iVBORw0KGgo=")

        let prefs = ReaderPreferences(themeMode: .sepia, fontChoice: .mono, fontSizeSp: 20, lineSpacing: 1.8)
        let rendered = try Fb2Engine.render(book: book, chapterIndex: 0, preferences: prefs, scrollToEnd: true)
        XCTAssertEqual(rendered.title, "Part I")
        XCTAssertTrue(rendered.html.contains("#F3E7CF"))
        XCTAssertTrue(rendered.html.contains("window.scrollTo(0,document.body.scrollHeight)"))
    }

    // MARK: - MarkdownEngineTests

    func testMarkdownParsingAndRendering() throws {
        let md = """
        # Main Title

        Intro with **bold**, *italic*, `code`, and [link](https://example.com).

        > A quote line

        - Item 1
        - Item 2

        1. First
        2. Second

        ```swift
        let x = 42
        ```

        ---
        """
        let book = MarkdownEngine.parse(text: md, fallbackTitle: "Fallback")
        XCTAssertEqual(book.title, "Main Title")
        let rendered = MarkdownEngine.render(
            book: book,
            preferences: ReaderPreferences(themeMode: .dark, fontChoice: .sans, fontSizeSp: 16, lineSpacing: 1.5)
        )
        XCTAssertTrue(rendered.html.contains("<h1>Main Title</h1>"))
        XCTAssertTrue(rendered.html.contains("<strong>bold</strong>"))
        XCTAssertTrue(rendered.html.contains("<em>italic</em>"))
        XCTAssertTrue(rendered.html.contains("<code>code</code>"))
        XCTAssertTrue(rendered.html.contains("<a href=\"https://example.com\">link</a>"))
        XCTAssertTrue(rendered.html.contains("<blockquote>A quote line</blockquote>"))
        XCTAssertTrue(rendered.html.contains("<ul><li>Item 1</li><li>Item 2</li></ul>"))
        XCTAssertTrue(rendered.html.contains("<ol><li>First</li><li>Second</li></ol>"))
        XCTAssertTrue(rendered.html.contains("language-swift"))
        XCTAssertTrue(rendered.html.contains("<hr>"))
        XCTAssertTrue(rendered.html.contains("#0F0F10"))
    }

    // MARK: - EpubEngineTests

    func testEpubParseAndRenderWithNcxTitles() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("areada_epub_test_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let epubURL = tmpDir.appendingPathComponent("TestBook.epub")
        let epubData = TestArchiveHelpers.buildSampleEpubData()
        try epubData.write(to: epubURL, options: .atomic)

        let cacheDir = tmpDir.appendingPathComponent("cache", isDirectory: true)
        let book = try EpubEngine.parse(archiveURL: epubURL, cacheDirectory: cacheDir, fallbackTitle: "Fallback")
        XCTAssertEqual(book.title, "Test EPUB Title")
        XCTAssertEqual(book.chapters.count, 2)
        XCTAssertEqual(book.chapters[0].title, "First Section")
        XCTAssertEqual(book.chapters[1].title, "Second Section")
        XCTAssertTrue(EpubEngine.isCacheUsable(book))

        let prefs = ReaderPreferences(themeMode: .sage, fontChoice: .serif, fontSizeSp: 22, lineSpacing: 1.9)
        let rendered = try EpubEngine.render(book: book, chapterIndex: 0, preferences: prefs, scrollToEnd: true)
        XCTAssertEqual(rendered.title, "First Section")
        XCTAssertTrue(rendered.html.contains("Welcome EPUB"))
        XCTAssertTrue(rendered.html.contains("#EEF4EA"))
        XCTAssertTrue(rendered.html.contains("window.scrollTo(0,document.body.scrollHeight)"))
        XCTAssertFalse(rendered.html.contains("window.evil"))
    }

    func testEpubNormalizeArchivePath() {
        XCTAssertEqual(EpubEngine.normalizeArchivePath(base: "OEBPS/Text", relative: "../Images/img.png"), "OEBPS/Images/img.png")
        XCTAssertEqual(EpubEngine.normalizeArchivePath(base: "", relative: "/META-INF/container.xml"), "META-INF/container.xml")
        XCTAssertEqual(EpubEngine.normalizeArchivePath(base: "OEBPS", relative: "./chapter1.xhtml"), "OEBPS/chapter1.xhtml")
    }

    // MARK: - PdfModelsAndRendererTests

    func testFlattenPdfOutlineBuildsSections() {
        let entries = [
            PdfOutlineEntry(title: "Part 1", pageNumber: 0, children: [
                PdfOutlineEntry(title: "Chapter A", pageNumber: 2, children: [])
            ]),
            PdfOutlineEntry(title: "", pageNumber: 5, children: [])
        ]
        let sections = flattenPdfOutline(entries, totalCount: 10)
        XCTAssertEqual(sections.count, 3)
        XCTAssertEqual(sections[0].title, "Part 1")
        XCTAssertEqual(sections[0].startPage, 0)
        XCTAssertEqual(sections[0].endPage, 2)
        XCTAssertEqual(sections[1].title, "Chapter A")
        XCTAssertEqual(sections[1].startPage, 2)
        XCTAssertEqual(sections[1].endPage, 5)
        XCTAssertEqual(sections[2].title, "Section 3")
        XCTAssertEqual(sections[2].startPage, 5)
        XCTAssertEqual(sections[2].endPage, 10)
    }

    func testProcessPdfTextRunsGroupsParagraphsAndHeadings() {
        let runs = [
            PdfTextRun(text: "INTRODUCTION", bounds: [PdfRect(left: 0, top: 0, right: 100, bottom: 24)]),
            PdfTextRun(text: "This is a longer paragraph line one.", bounds: [PdfRect(left: 0, top: 40, right: 200, bottom: 52)]),
            PdfTextRun(text: "This is a longer paragraph line two.", bounds: [PdfRect(left: 0, top: 55, right: 200, bottom: 67)]),
            PdfTextRun(text: "Next para after gap", bounds: [PdfRect(left: 0, top: 120, right: 200, bottom: 132)])
        ]
        let paragraphs = processPdfTextRuns(runs)
        XCTAssertGreaterThanOrEqual(paragraphs.count, 2)
        XCTAssertEqual(paragraphs[0].text, "INTRODUCTION")
        XCTAssertTrue(paragraphs[0].isHeading)
    }

    func testPdfRendererRealPdfRenderingAndFallbackOutline() throws {
        let pdfData = TestArchiveHelpers.buildSamplePdfWithOutline()
        let renderer = try PdfPageRenderer(data: pdfData)
        defer { renderer.close() }

        XCTAssertEqual(renderer.pageCount, 2)
        let image = try renderer.renderPage(pageIndex: 0, widthPx: 400, renderScale: 1.0)
        XCTAssertGreaterThan(image.size.width, 0)
        XCTAssertGreaterThan(image.size.height, 0)

        let outline = renderer.getOutline()
        XCTAssertGreaterThanOrEqual(outline.count, 2)
        XCTAssertEqual(outline[0].title, "Chapter One")
        XCTAssertEqual(outline[0].pageNumber, 0)

        let text = renderer.extractText(pageIndex: 0)
        XCTAssertNotNil(text)
        if let text {
            XCTAssertTrue(text.contains("Areada PDF Page One"))
        }
        let rangeText = renderer.extractTextForPageRange(startPage: 0, endPage: 2)
        XCTAssertNotNil(rangeText)
    }

    func testPdfLinkHitTestingAndCoordinateTransform() {
        let layer = PdfLinkLayer(
            pageWidth: 600,
            pageHeight: 800,
            links: [
                PdfLinkTarget(
                    bounds: [PdfRect(left: 100, top: 100, right: 200, bottom: 150)],
                    pageIndex: 1
                )
            ]
        )
        XCTAssertEqual(findPdfLinkAt(layer: layer, pagePoint: CGPoint(x: 150, y: 125))?.pageIndex, 1)
        XCTAssertNil(findPdfLinkAt(layer: layer, pagePoint: CGPoint(x: 10, y: 10)))

        let pdfPoint = viewPointToPdfPoint(
            x: 50,
            y: 50,
            containerWidth: 100,
            containerHeight: 100,
            baseWidth: 100,
            baseHeight: 100,
            scale: 1,
            offsetX: 0,
            offsetY: 0,
            pageWidth: 600,
            pageHeight: 600
        )
        XCTAssertEqual(pdfPoint?.x ?? -1, 300, accuracy: 0.1)
        XCTAssertEqual(pdfPoint?.y ?? -1, 300, accuracy: 0.1)
    }
}

enum TestArchiveHelpers {
    static func buildStoredZip(_ files: [(String, Data)]) -> Data {
        var out = Data()
        var centralDir = Data()
        var offsets: [Int] = []

        for (name, payload) in files {
            offsets.append(out.count)
            let nameBytes = [UInt8](name.utf8)
            let crc = ZlibCodec.crc32([UInt8](payload))
            let size = UInt32(payload.count)

            out.append(contentsOf: [0x50, 0x4B, 0x03, 0x04])
            appendU16LE(&out, 20)
            appendU16LE(&out, 0x0800)
            appendU16LE(&out, 0)
            appendU16LE(&out, 0)
            appendU16LE(&out, 0)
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

    static func buildSampleEpubData() -> Data {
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
            <dc:title>Test EPUB Title</dc:title>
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
              <navLabel><text>First Section</text></navLabel>
              <content src="chapter1.xhtml"/>
            </navPoint>
            <navPoint id="n2" playOrder="2">
              <navLabel><text>Second Section</text></navLabel>
              <content src="chapter2.xhtml"/>
            </navPoint>
          </navMap>
        </ncx>
        """
        let ch1 = """
        <?xml version="1.0" encoding="utf-8"?>
        <html xmlns="http://www.w3.org/1999/xhtml">
        <head><title>First Section</title><script>window.evil=true;</script></head>
        <body><h1>First Section</h1><p>Welcome EPUB reader test.</p></body>
        </html>
        """
        let ch2 = """
        <?xml version="1.0" encoding="utf-8"?>
        <html xmlns="http://www.w3.org/1999/xhtml">
        <head><title>Second Section</title></head>
        <body><h1>Second Section</h1><p>Second chapter content.</p></body>
        </html>
        """
        return buildStoredZip([
            ("mimetype", Data("application/epub+zip".utf8)),
            ("META-INF/container.xml", Data(containerXML.utf8)),
            ("OEBPS/content.opf", Data(contentOPF.utf8)),
            ("OEBPS/toc.ncx", Data(tocNCX.utf8)),
            ("OEBPS/chapter1.xhtml", Data(ch1.utf8)),
            ("OEBPS/chapter2.xhtml", Data(ch2.utf8))
        ])
    }

    static func buildSamplePdfWithOutline() -> Data {
        let stream1 = "BT /F1 20 Tf 72 700 Td (Areada PDF Page One) Tj ET"
        let stream2 = "BT /F1 20 Tf 72 700 Td (Areada PDF Page Two) Tj ET"
        let objects: [String] = [
            "1 0 obj\n<< /Type /Catalog /Pages 2 0 R /Outlines 8 0 R >>\nendobj\n",
            "2 0 obj\n<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>\nendobj\n",
            "3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 5 0 R /Resources << /Font << /F1 6 0 R >> >> >>\nendobj\n",
            "4 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 7 0 R /Resources << /Font << /F1 6 0 R >> >> >>\nendobj\n",
            "5 0 obj\n<< /Length \(stream1.utf8.count) >>\nstream\n\(stream1)\nendstream\nendobj\n",
            "6 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>\nendobj\n",
            "7 0 obj\n<< /Length \(stream2.utf8.count) >>\nstream\n\(stream2)\nendstream\nendobj\n",
            "8 0 obj\n<< /Type /Outlines /First 9 0 R >>\nendobj\n",
            "9 0 obj\n<< /Title (Chapter One) /Dest [3 0 R /Fit] /Next 10 0 R >>\nendobj\n",
            "10 0 obj\n<< /Title (Chapter Two) /Dest [4 0 R /Fit] >>\nendobj\n"
        ]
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

    static func appendU16LE(_ data: inout Data, _ val: UInt16) {
        data.append(UInt8(val & 0xFF))
        data.append(UInt8((val >> 8) & 0xFF))
    }

    static func appendU32LE(_ data: inout Data, _ val: UInt32) {
        data.append(UInt8(val & 0xFF))
        data.append(UInt8((val >> 8) & 0xFF))
        data.append(UInt8((val >> 16) & 0xFF))
        data.append(UInt8((val >> 24) & 0xFF))
    }
}
