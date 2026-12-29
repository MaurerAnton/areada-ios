// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

public struct Fb2Chapter: Equatable, Hashable, Sendable, Codable {
    public var title: String
    public var html: String

    public init(title: String, html: String) {
        self.title = title
        self.html = html
    }
}

public struct Fb2Book: Equatable, Hashable, Sendable, Codable {
    public var title: String
    public var author: String?
    public var chapters: [Fb2Chapter]
    public var images: [String: String]

    public init(
        title: String,
        author: String? = nil,
        chapters: [Fb2Chapter],
        images: [String: String] = [:]
    ) {
        self.title = title
        self.author = author
        self.chapters = chapters
        self.images = images
    }
}

public enum Fb2Engine {
    private static let maxExtractedChars = 1_200_000

    public static func parse(
        url: URL,
        fallbackTitle: String
    ) throws -> Fb2Book {
        let raw = try Data(contentsOf: url)
        return try parse(data: raw, fallbackTitle: fallbackTitle)
    }

    public static func parse(
        data: Data,
        fallbackTitle: String
    ) throws -> Fb2Book {
        let doc = try parseXmlOrZip(data)

        let rawTitle = firstElementText(doc, tagName: "book-title")?.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = (rawTitle?.isEmpty == false) ? rawTitle! : fallbackTitle
        let author = firstAuthorName(doc)
        let images = extractBinaryImages(doc)
        let sections = extractSections(doc)

        let chapters: [Fb2Chapter]
        if sections.isEmpty {
            let bodyText = extractAllBodyText(doc)
            if !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                chapters = [Fb2Chapter(title: title, html: textToHtml(bodyText))]
            } else {
                chapters = []
            }
        } else {
            chapters = sections.map { section in
                let cleanTitle = section.title.trimmingCharacters(in: .whitespacesAndNewlines)
                return Fb2Chapter(
                    title: cleanTitle.isEmpty ? "Section" : cleanTitle,
                    html: nodesToHtml(section.contentNodes, images: images)
                )
            }
        }

        return Fb2Book(title: title, author: author, chapters: chapters, images: images)
    }

    public static func render(
        book: Fb2Book,
        chapterIndex: Int,
        preferences: ReaderPreferences,
        paletteOverride: ReaderRenderPalette? = nil,
        scrollToEnd: Bool = false
    ) throws -> RenderedChapter {
        guard chapterIndex >= 0, chapterIndex < book.chapters.count else {
            throw Fb2EngineError.chapterNotFound
        }
        let chapter = book.chapters[chapterIndex]
        let palette = paletteOverride ?? preferences.themeMode.renderPalette()
        let fontSize = min(max(preferences.fontSizeSp, 14), 30)
        let lineSpacing = min(max(preferences.lineSpacing, 1.2), 2.4)
        let scrollThumbColor = palette.onSurfaceVariantHex

        let bodyContent = chapter.html
        let scrollScript = scrollToEnd
            ? "<script>window.scrollTo(0,document.body.scrollHeight)</script>"
            : ""

        let html = """
        <!DOCTYPE html>
        <html>
        <head>
            <meta charset="utf-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=5.0, user-scalable=yes">
            <style>
                html {
                    -webkit-text-size-adjust: none !important;
                    text-size-adjust: none !important;
                }
                html, body {
                    margin: 0;
                    padding: 0;
                    background: \(palette.backgroundHex);
                    color: \(palette.textHex);
                    font-family: \(preferences.fontChoice.cssFamily);
                    font-size: \(fontSize)px !important;
                    line-height: \(lineSpacing) !important;
                }
                body {
                    padding: 76px max(18px, 5vw) 132px;
                    word-break: break-word;
                    overflow-wrap: break-word;
                    overflow-wrap: anywhere;
                    word-wrap: break-word;
                }
                ::-webkit-scrollbar {
                    width: 6px;
                    height: 6px;
                }
                ::-webkit-scrollbar-track {
                    background: transparent;
                }
                ::-webkit-scrollbar-thumb {
                    background-color: \(scrollThumbColor);
                    border-radius: 999px;
                }
                body img, body table, body video, body picture, body figure {
                    box-sizing: border-box;
                    max-width: 100%;
                    height: auto;
                }
                body * {
                    text-decoration: none !important;
                    text-decoration-line: none !important;
                }
                p, div, span, li, td, th, blockquote, pre, em, strong, i, b, u, a, font, small, sup, sub, ins, section, article {
                    font-family: inherit !important;
                    font-size: inherit !important;
                    line-height: inherit !important;
                    text-decoration: none !important;
                    text-decoration-line: none !important;
                }
                h1 {
                    font-size: \(fontSize + 8)px !important;
                    margin-top: 1.5em;
                }
                h2 {
                    font-size: \(fontSize + 5)px !important;
                    margin-top: 1.2em;
                }
                h3, h4, h5, h6 {
                    font-size: \(fontSize + 3)px !important;
                    margin-top: 1em;
                }
                p, li {
                    margin-top: 0;
                    margin-bottom: 1em;
                }
                a, a:link, a:visited {
                    color: \(palette.accentHex);
                    text-decoration: none !important;
                    text-decoration-line: none !important;
                    border-bottom: 0 !important;
                }
                a * {
                    color: inherit !important;
                }
                blockquote, pre {
                    background: \(palette.surfaceHex);
                    color: \(palette.textHex);
                    border-radius: 0;
                    padding: 16px;
                    overflow: auto;
                }
                hr {
                    border: 0;
                    border-top: 1px solid \(palette.mutedHex);
                    margin: 1.5rem 0;
                }
            </style>
        </head>
        <body>
            \(bodyContent)
            \(scrollScript)
        </body>
        </html>
        """

        return RenderedChapter(title: chapter.title, baseUrl: "", html: html)
    }

    private static func parseXmlOrZip(_ data: Data) throws -> XMLNode {
        if data.count >= 2 && data[0] == 0x50 && data[1] == 0x4B {
            return try parseZipForFb2(data)
        }
        return try SimpleXMLParser.parse(data)
    }

    private static func parseZipForFb2(_ data: Data) throws -> XMLNode {
        let entries = try ZipArchiveReader.listEntries(data: data)
        // Prefer an .fb2 / .fb2.xml / .fbz / *fb2*.xml entry
        if let fb2Entry = entries.first(where: { entry in
            guard !entry.isDirectory else { return false }
            let lower = entry.name.lowercased()
            return lower.hasSuffix(".fb2")
                || lower.hasSuffix(".fb2.xml")
                || lower.hasSuffix(".fbz")
                || (lower.contains("fb2") && lower.hasSuffix(".xml"))
        }) {
            let entryData = try ZipArchiveReader.readEntryData(zipData: data, entryName: fb2Entry.name)
            return try SimpleXMLParser.parse(entryData)
        }
        throw Fb2EngineError.zipContainsNoFb2
    }

    private static func extractBinaryImages(_ doc: XMLNode) -> [String: String] {
        var result: [String: String] = [:]
        for node in doc.allDescendants() where node.localName == "binary" {
            let id = node.attr("id").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty else { continue }
            let contentType = node.attr("content-type").trimmingCharacters(in: .whitespacesAndNewlines)
            let base64 = node.allTextContent.replacingOccurrences(of: "\\s+", with: "", options: .regularExpression)
            guard !base64.isEmpty else { continue }
            let mime = contentType.isEmpty ? "image/png" : contentType
            result[id.lowercased()] = "data:\(mime);base64,\(base64)"
        }
        return result
    }

    private struct Fb2Section {
        let title: String
        let contentNodes: [XMLNode]
    }

    private static func extractSections(_ doc: XMLNode) -> [Fb2Section] {
        let bodies = doc.descendants(localName: "body")
        var sections: [Fb2Section] = []
        for body in bodies {
            collectSections(body, into: &sections)
        }
        return sections
    }

    private static func collectSections(_ node: XMLNode, into sections: inout [Fb2Section]) {
        for child in node.children where child.localName == "section" {
            let sectionTitle = extractSectionTitle(child)
            let contentNodes = child.children.filter { $0.localName != "title" && $0.localName != "section" }
            if !contentNodes.isEmpty {
                sections.append(Fb2Section(title: sectionTitle, contentNodes: contentNodes))
            }
            for grandchild in child.children where grandchild.localName == "section" {
                collectSections(grandchild, into: &sections)
            }
        }
    }

    private static func extractSectionTitle(_ sectionNode: XMLNode) -> String {
        for child in sectionNode.children where child.localName == "title" {
            return compactWhitespace(child.allTextContent)
        }
        return ""
    }

    private static func extractAllBodyText(_ doc: XMLNode) -> String {
        var builder = ""
        let bodies = doc.descendants(localName: "body")
        for body in bodies {
            extractTextContent(body, builder: &builder)
        }
        return builder.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func extractTextContent(_ node: XMLNode, builder: inout String) {
        for child in node.children {
            switch child.localName {
            case "binary", "description", "stylesheet":
                continue
            case "title", "subtitle", "p", "v", "strong", "emphasis", "a", "style":
                let text = compactWhitespace(child.allTextContent)
                if !text.isEmpty {
                    if !builder.isEmpty && !builder.hasSuffix("\n\n") {
                        builder += "\n\n"
                    }
                    builder += text
                }
            case "empty-line":
                if !builder.isEmpty && !builder.hasSuffix("\n\n") {
                    builder += "\n\n"
                }
            default:
                extractTextContent(child, builder: &builder)
            }
        }
    }

    private static func nodesToHtml(_ nodes: [XMLNode], images: [String: String]) -> String {
        var sb = ""
        for node in nodes {
            nodeToHtml(node, sb: &sb, images: images)
        }
        return sb
    }

    private static func nodeToHtml(_ node: XMLNode, sb: inout String, images: [String: String]) {
        switch node.localName {
        case "binary", "description", "stylesheet",
             "isbn", "id", "version", "output",
             "program-used", "sequence", "lang", "src-lang",
             "translator", "annotation", "keywords", "genre",
             "first-name", "middle-name", "last-name", "nickname":
            return
        case "p":
            sb += "<p>"
            appendChildContent(node, sb: &sb, images: images)
            sb += "</p>"
        case "title":
            sb += "<h2>"
            appendChildContent(node, sb: &sb, images: images)
            sb += "</h2>"
        case "subtitle":
            sb += "<h3>"
            appendChildContent(node, sb: &sb, images: images)
            sb += "</h3>"
        case "v":
            sb += "<p><em>"
            appendChildContent(node, sb: &sb, images: images)
            sb += "</em></p>"
        case "empty-line":
            sb += "<br><br>"
        case "strong", "b":
            sb += "<strong>"
            appendChildContent(node, sb: &sb, images: images)
            sb += "</strong>"
        case "emphasis", "i":
            sb += "<em>"
            appendChildContent(node, sb: &sb, images: images)
            sb += "</em>"
        case "a":
            sb += "<span>"
            appendChildContent(node, sb: &sb, images: images)
            sb += "</span>"
        case "epigraph", "cite":
            sb += "<blockquote>"
            appendChildContent(node, sb: &sb, images: images)
            sb += "</blockquote>"
        case "poem":
            sb += "<div>"
            appendChildContent(node, sb: &sb, images: images)
            sb += "</div>"
        case "stanza":
            sb += "<div style='margin-bottom:1em'>"
            appendChildContent(node, sb: &sb, images: images)
            sb += "</div>"
        case "text-author":
            sb += "<p><em>"
            appendChildContent(node, sb: &sb, images: images)
            sb += "</em></p>"
        case "date":
            sb += "<p><small>"
            appendChildContent(node, sb: &sb, images: images)
            sb += "</small></p>"
        case "image":
            let href = node.hasAttr("href")
                ? node.attr("href")
                : (node.hasAttr("l:href") ? node.attr("l:href") : node.attr("xlink:href"))
            let id: String
            if href.hasPrefix("#") {
                id = String(href.dropFirst()).lowercased()
            } else {
                id = href.lowercased()
            }
            if let dataUri = images[id] {
                sb += "<img src=\"\(htmlEscape(dataUri))\" alt=\"\" style=\"max-width:100%;height:auto;\">"
            }
        case "section":
            sb += "<div>"
            appendChildContent(node, sb: &sb, images: images)
            sb += "</div>"
        default:
            let text = node.textContent
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && node.children.isEmpty {
                sb += htmlEscape(text)
            } else {
                appendChildContent(node, sb: &sb, images: images)
            }
        }
    }

    private static func appendChildContent(_ node: XMLNode, sb: inout String, images: [String: String]) {
        if !node.textContent.isEmpty {
            sb += htmlEscape(node.textContent)
        }
        for child in node.children {
            nodeToHtml(child, sb: &sb, images: images)
        }
    }

    private static func textToHtml(_ text: String) -> String {
        text.components(separatedBy: "\n\n").compactMap { para in
            let trimmed = para.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : "<p>\(htmlEscape(trimmed))</p>"
        }.joined(separator: "\n")
    }

    public static func htmlEscape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private static func firstElementText(_ document: XMLNode, tagName: String) -> String? {
        for node in document.findAllByLocalName(tagName) {
            let text = compactWhitespace(node.allTextContent)
            if !text.isEmpty {
                return text
            }
        }
        return nil
    }

    private static func firstAuthorName(_ document: XMLNode) -> String? {
        for authorNode in document.descendants(localName: "author") {
            let parts = ["first-name", "middle-name", "last-name"].compactMap { tagName -> String? in
                childElementText(authorNode, tagName: tagName)
            }
            let fullName = compactWhitespace(parts.joined(separator: " "))
            if !fullName.isEmpty {
                return fullName
            }
            if let nickname = childElementText(authorNode, tagName: "nickname"), !nickname.isEmpty {
                return nickname
            }
        }
        return nil
    }

    private static func childElementText(_ parent: XMLNode, tagName: String) -> String? {
        for child in parent.children where child.localName == tagName.lowercased() {
            let text = compactWhitespace(child.allTextContent)
            if !text.isEmpty {
                return text
            }
        }
        return nil
    }

    private static func compactWhitespace(_ text: String) -> String {
        text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public enum Fb2EngineError: Error, LocalizedError {
    case chapterNotFound
    case zipContainsNoFb2
    case unreadable

    public var errorDescription: String? {
        switch self {
        case .chapterNotFound: return "Chapter not found."
        case .zipContainsNoFb2: return "ZIP does not contain a readable FB2 file."
        case .unreadable: return "Unable to read that FB2."
        }
    }
}

public enum LocalTextExtractor {
    private static let maxExtractedChars = 1_200_000

    public static func readFb2Document(data: Data) -> LocalFb2Document {
        parseFb2OrZip(data)
    }

    public static func readFb2Document(url: URL) throws -> LocalFb2Document {
        let data = try Data(contentsOf: url)
        return parseFb2OrZip(data)
    }

    public static func extractFb2Text(data: Data) -> String {
        parseFb2OrZip(data).text
    }

    public static func extractFb2Document(data: Data) -> LocalFb2Document {
        parseFb2OrZip(data)
    }

    private static func parseFb2OrZip(_ data: Data) -> LocalFb2Document {
        guard data.count >= 2 else { return LocalFb2Document() }
        if data[0] == 0x50 && data[1] == 0x4B {
            guard let entries = try? ZipArchiveReader.listEntries(data: data) else {
                return LocalFb2Document()
            }
            let nonDirs = entries.filter { !$0.isDirectory }
            let fb2Entry = nonDirs.first(where: { entry in
                let lower = entry.name.lowercased()
                return lower.hasSuffix(".fb2")
                    || lower.hasSuffix(".fb2.xml")
                    || lower.hasSuffix(".fbz")
                    || (lower.contains("fb2") && lower.hasSuffix(".xml"))
            }) ?? nonDirs.first
            guard let chosen = fb2Entry,
                  let entryData = try? ZipArchiveReader.readEntryData(zipData: data, entryName: chosen.name) else {
                return LocalFb2Document()
            }
            return (try? parseFb2(entryData)) ?? LocalFb2Document()
        }
        return (try? parseFb2(data)) ?? LocalFb2Document()
    }

    private static func parseFb2(_ data: Data) throws -> LocalFb2Document {
        let doc = try SimpleXMLParser.parse(data)
        var builder = ""
        let title = firstElementText(doc, tagName: "book-title")
        let author = firstAuthorName(doc)

        if let title, !title.isEmpty {
            appendBlock(&builder, title)
        }
        let bodies = doc.descendants(localName: "body")
        if bodies.isEmpty {
            appendBlock(&builder, doc.allTextContent)
        } else {
            for body in bodies {
                appendFb2Children(body, builder: &builder)
            }
        }

        let final = String(builder.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxExtractedChars))
        return LocalFb2Document(text: final, title: title, author: author)
    }

    private static let ignoredTags: Set<String> = [
        "binary", "description", "stylesheet",
        "coverpage", "isbn", "id", "version", "output",
        "program-used", "sequence", "lang", "src-lang",
        "translator", "annotation", "keywords", "genre",
        "first-name", "middle-name", "last-name",
        "nickname", "image"
    ]

    private static let blockTags: Set<String> = [
        "title", "subtitle", "p", "v",
        "strong", "emphasis", "a", "style"
    ]

    private static func appendFb2Children(_ node: XMLNode, builder: inout String) {
        for child in node.children {
            if builder.count >= maxExtractedChars { return }
            let tag = child.localName
            if ignoredTags.contains(tag) {
                continue
            }
            if blockTags.contains(tag) {
                appendBlock(&builder, child.allTextContent)
            } else if tag == "empty-line" {
                appendNewline(&builder)
            } else {
                appendFb2Children(child, builder: &builder)
            }
        }
    }

    private static func firstElementText(_ document: XMLNode, tagName: String) -> String? {
        for node in document.descendants(localName: tagName.lowercased()) {
            let text = compactWhitespace(node.allTextContent)
            if !text.isEmpty {
                return text
            }
        }
        return nil
    }

    private static func firstAuthorName(_ document: XMLNode) -> String? {
        for authorNode in document.descendants(localName: "author") {
            let parts = ["first-name", "middle-name", "last-name"].compactMap { tagName -> String? in
                firstChildElementText(authorNode, tagName: tagName)
            }
            let fullName = compactWhitespace(parts.joined(separator: " "))
            if !fullName.isEmpty {
                return fullName
            }
            if let nick = firstChildElementText(authorNode, tagName: "nickname"), !nick.isEmpty {
                return nick
            }
            let fallback = compactWhitespace(authorNode.allTextContent)
            if !fallback.isEmpty {
                return fallback
            }
        }
        return nil
    }

    private static func firstChildElementText(_ node: XMLNode, tagName: String) -> String? {
        for child in node.children where child.localName == tagName.lowercased() {
            let text = compactWhitespace(child.allTextContent)
            if !text.isEmpty {
                return text
            }
        }
        return nil
    }

    private static func appendBlock(_ builder: inout String, _ rawText: String) {
        let text = compactWhitespace(rawText)
        if text.isEmpty { return }
        if !builder.isEmpty && !builder.hasSuffix("\n\n") {
            builder += "\n\n"
        }
        builder += text
    }

    private static func appendNewline(_ builder: inout String) {
        if !builder.isEmpty && !builder.hasSuffix("\n\n") {
            builder += "\n\n"
        }
    }

    private static func compactWhitespace(_ text: String) -> String {
        text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
