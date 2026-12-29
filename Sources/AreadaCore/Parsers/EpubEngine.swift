// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

public struct EpubChapter: Equatable, Hashable, Sendable, Codable {
    public var title: String
    public var filePath: String
    public var archivePath: String

    public var fileURL: URL {
        URL(fileURLWithPath: filePath)
    }

    public init(title: String, filePath: String, archivePath: String = "") {
        self.title = title
        self.filePath = filePath
        self.archivePath = archivePath
    }
}

public struct EpubBook: Equatable, Hashable, Sendable, Codable {
    public var title: String
    public var extractedRootPath: String
    public var chapters: [EpubChapter]
    public var archiveFilePath: String?

    public var extractedRoot: URL {
        URL(fileURLWithPath: extractedRootPath, isDirectory: true)
    }

    public var archiveFile: URL? {
        archiveFilePath.map { URL(fileURLWithPath: $0) }
    }

    public init(
        title: String,
        extractedRootPath: String,
        chapters: [EpubChapter],
        archiveFilePath: String? = nil
    ) {
        self.title = title
        self.extractedRootPath = extractedRootPath
        self.chapters = chapters
        self.archiveFilePath = archiveFilePath
    }
}

public enum EpubEngineError: Error, LocalizedError {
    case invalidEpub
    case noReadableChapters
    case unableToRead
    case chapterNotFound
    case unsafePath

    public var errorDescription: String? {
        switch self {
        case .invalidEpub: return "Invalid or unsupported EPUB file."
        case .noReadableChapters: return "This EPUB does not contain readable chapters."
        case .unableToRead: return "Unable to read that EPUB."
        case .chapterNotFound: return "Chapter not found."
        case .unsafePath: return "Unsafe EPUB path detected."
        }
    }
}

public enum EpubEngine {
    private static let readyMarkerName = ".areada_epub_ready_v2"
    private static let archiveFileName = "book.epub"

    private static let cssUrlRegex = try! NSRegularExpression(
        pattern: #"url\(\s*(['"]?)(.*?)\1\s*\)"#,
        options: [.caseInsensitive]
    )
    private static let cssImportRegex = try! NSRegularExpression(
        pattern: #"@import\s+(?:url\(\s*)?['"](.*?)['"](?:\s*\))?\s*;?"#,
        options: [.caseInsensitive]
    )

    private struct ManifestItem {
        let href: String
        let mediaType: String
        let properties: String
    }

    public static func isCacheUsable(_ book: EpubBook) -> Bool {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        let root = book.extractedRoot
        let marker = root.appendingPathComponent(readyMarkerName)
        guard fm.fileExists(atPath: root.path, isDirectory: &isDir), isDir.boolValue,
              fm.fileExists(atPath: marker.path),
              let archiveFile = book.archiveFile,
              fm.fileExists(atPath: archiveFile.path),
              !book.chapters.isEmpty else {
            return false
        }
        return true
    }

    public static func parse(
        archiveURL: URL,
        cacheDirectory: URL,
        fallbackTitle: String
    ) throws -> EpubBook {
        let hashString = archiveStableFileName(archiveURL.absoluteString)
        let root = cacheDirectory
            .appendingPathComponent("areada", isDirectory: true)
            .appendingPathComponent("epub", isDirectory: true)
            .appendingPathComponent(hashString, isDirectory: true)
        let fm = FileManager.default

        return try AreadaCacheManager.shared.withCacheLock {
            do {
                let readyMarker = root.appendingPathComponent(readyMarkerName)
                let cachedArchive = root.appendingPathComponent(archiveFileName)

                if (!fm.fileExists(atPath: readyMarker.path) || !fm.fileExists(atPath: cachedArchive.path))
                    && fm.fileExists(atPath: root.path) {
                    try? fm.removeItem(at: root)
                }

                if fm.fileExists(atPath: cachedArchive.path), fm.fileExists(atPath: readyMarker.path) {
                    if let srcAttrs = try? fm.attributesOfItem(atPath: archiveURL.path),
                       let dstAttrs = try? fm.attributesOfItem(atPath: cachedArchive.path),
                       let srcDate = srcAttrs[.modificationDate] as? Date,
                       let dstDate = dstAttrs[.modificationDate] as? Date,
                       srcDate > dstDate {
                        try? fm.removeItem(at: root)
                    }
                }

                if !fm.fileExists(atPath: cachedArchive.path) {
                    try fm.createDirectory(at: root, withIntermediateDirectories: true)
                    try copyArchive(from: archiveURL, to: cachedArchive)
                }

                let zipEntries = try ZipArchiveReader.listEntries(path: cachedArchive.path)
                guard let containerData = readZipEntryData(archiveURL: cachedArchive, archivePath: "META-INF/container.xml", entries: zipEntries) else {
                    throw EpubEngineError.invalidEpub
                }
                let containerDoc = try SimpleXMLParser.parse(containerData)
                guard let rootFile = containerDoc.findAllByLocalName("rootfile").first else {
                    throw EpubEngineError.invalidEpub
                }

                var packagePath = rootFile.attr("full-path")
                    .replacingOccurrences(of: "\\", with: "/")
                while packagePath.hasPrefix("/") {
                    packagePath.removeFirst()
                }
                guard let packageData = readZipEntryData(archiveURL: cachedArchive, archivePath: packagePath, entries: zipEntries) else {
                    throw EpubEngineError.invalidEpub
                }
                let packageDoc = try SimpleXMLParser.parse(packageData)

                let manifest = buildManifest(packageDoc)
                let packageDir = parentDirectory(of: packagePath)
                let titleByHref = buildTitleByHref(
                    archiveURL: cachedArchive,
                    entries: zipEntries,
                    packageDoc: packageDoc,
                    manifest: manifest,
                    packageDirectory: packageDir
                )
                let chapters = buildChapters(
                    root: root,
                    entries: zipEntries,
                    packageDoc: packageDoc,
                    manifest: manifest,
                    packageDirectory: packageDir,
                    titleByHref: titleByHref
                )
                guard !chapters.isEmpty else {
                    throw EpubEngineError.noReadableChapters
                }

                let rawTitle = packageDoc.findAllByLocalName("title").first?.allTextContent
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let title = (rawTitle?.isEmpty == false) ? rawTitle! : fallbackTitle

                try "ready".write(to: readyMarker, atomically: true, encoding: .utf8)
                return EpubBook(
                    title: title,
                    extractedRootPath: root.path,
                    chapters: chapters,
                    archiveFilePath: cachedArchive.path
                )
            } catch {
                try? fm.removeItem(at: root)
                throw cleanEpubError(error)
            }
        }
    }

    public static func parseZipData(
        _ zipData: Data,
        cacheDirectory: URL,
        fallbackTitle: String
    ) throws -> EpubBook {
        let tmpURL = cacheDirectory.appendingPathComponent("epub_import_\(UUID().uuidString).epub")
        try zipData.write(to: tmpURL, options: .atomic)
        defer { try? FileManager.default.removeItem(at: tmpURL) }
        return try parse(archiveURL: tmpURL, cacheDirectory: cacheDirectory, fallbackTitle: fallbackTitle)
    }

    public static func render(
        book: EpubBook,
        chapterIndex: Int,
        preferences: ReaderPreferences,
        paletteOverride: ReaderRenderPalette? = nil,
        scrollToEnd: Bool = false
    ) throws -> RenderedChapter {
        guard chapterIndex >= 0, chapterIndex < book.chapters.count else {
            throw EpubEngineError.chapterNotFound
        }
        let chapter = book.chapters[chapterIndex]
        try AreadaCacheManager.shared.withCacheLock {
            try ensureChapterExtracted(book: book, chapter: chapter)
        }
        let chapterFile = chapter.fileURL
        let baseURL = chapterFile.deletingLastPathComponent().absoluteString

        let palette = paletteOverride ?? preferences.themeMode.renderPalette()
        let fontSize = min(max(preferences.fontSizeSp, 14), 30)
        let lineSpacing = min(max(preferences.lineSpacing, 1.2), 2.4)
        let scrollThumbColor = palette.onSurfaceVariantHex

        let rawChapterText = try decodeLocalText(Data(contentsOf: chapterFile))
        let (cleanBodyHtml, headExtraHtml, bodyAttrs, htmlAttrs) = parseAndSanitizeChapterHtml(rawChapterText)
        let referencedAssets = extractReferencedArchivePaths(
            chapterArchivePath: chapter.archivePath,
            htmlBody: cleanBodyHtml,
            htmlHead: headExtraHtml
        )
        try AreadaCacheManager.shared.withCacheLock {
            extractReferencedAssets(
                book: book,
                chapterArchivePath: chapter.archivePath,
                archivePaths: referencedAssets.archivePaths,
                cssPaths: referencedAssets.cssPaths
            )
        }

        let metaTags = """
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=5.0, user-scalable=yes">
        """
        let styleTag = """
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
        }
        p, div, span, li, td, th, blockquote, pre, em, strong, i, b, a, font, small, sup, sub, section, article {
          font-family: inherit !important;
          line-height: inherit !important;
        }
        h1 {
          font-size: \(fontSize + 8)px !important;
        }
        h2 {
          font-size: \(fontSize + 5)px !important;
        }
        h3, h4, h5, h6 {
          font-size: \(fontSize + 3)px !important;
        }
        p, li {
          margin-top: 0;
          margin-bottom: 1em;
        }
        img, svg, video, picture, figure {
          display: block;
          max-width: 100% !important;
          height: auto !important;
          margin: 1.25rem auto;
          image-rendering: auto;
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
        aside {
          display: block;
          margin: 1em 0;
          padding: 12px;
          background: \(palette.surfaceHex);
          border-left: 3px solid \(palette.mutedHex);
        }
        table {
          display: block;
          width: 100% !important;
          overflow-x: auto;
          border-collapse: collapse;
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
        """
        let scrollScript = scrollToEnd
            ? "<script>window.scrollTo(0,document.body.scrollHeight)</script>"
            : ""

        let html = """
        <!DOCTYPE html>
        <html\(htmlAttrs)>
        <head>
        \(metaTags)
        \(headExtraHtml)
        \(styleTag)
        </head>
        <body\(bodyAttrs)>
        \(cleanBodyHtml)
        \(scrollScript)
        </body>
        </html>
        """

        return RenderedChapter(
            title: chapter.title,
            baseUrl: baseURL.isEmpty ? book.extractedRoot.absoluteString : baseURL,
            html: html
        )
    }

    private static func parseAndSanitizeChapterHtml(_ raw: String) -> (body: String, head: String, bodyAttrs: String, htmlAttrs: String) {
        let cleanedSource = stripScriptTags(raw)
        var bodyHtml = cleanedSource
        var headHtml = ""
        var bodyAttrs = ""
        var htmlAttrs = ""

        if let bodyRange = findTagRange(in: cleanedSource, tagName: "body") {
            let openTag = String(cleanedSource[bodyRange.openRange])
            bodyAttrs = extractAttributesFromTag(openTag, excludingXMLNS: false)
            let contentStart = bodyRange.openRange.upperBound
            let contentEnd = bodyRange.closeRange?.lowerBound ?? cleanedSource.endIndex
            if contentStart <= contentEnd {
                bodyHtml = String(cleanedSource[contentStart..<contentEnd])
            } else {
                bodyHtml = ""
            }
        }
        if let htmlRange = findTagRange(in: cleanedSource, tagName: "html") {
            let openTag = String(cleanedSource[htmlRange.openRange])
            htmlAttrs = extractAttributesFromTag(openTag, excludingXMLNS: true)
        }
        if let headRange = findTagRange(in: cleanedSource, tagName: "head") {
            let contentStart = headRange.openRange.upperBound
            let contentEnd = headRange.closeRange?.lowerBound ?? cleanedSource.endIndex
            if contentStart <= contentEnd {
                let rawHead = String(cleanedSource[contentStart..<contentEnd])
                headHtml = filterHeadChildren(rawHead)
            }
        }

        return (bodyHtml, headHtml, bodyAttrs, htmlAttrs)
    }

    private static func stripScriptTags(_ html: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"<script\b[^>]*>.*?</script>"#, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return html
        }
        let ns = html as NSString
        return regex.stringByReplacingMatches(in: html, options: [], range: NSRange(location: 0, length: ns.length), withTemplate: "")
    }

    private static func filterHeadChildren(_ head: String) -> String {
        // Remove meta charset / http-equiv and script tags from head, keep link/style/title
        var result = stripScriptTags(head)
        let dropRegex = try? NSRegularExpression(pattern: #"<meta\b[^>]*>"#, options: [.caseInsensitive])
        if let dropRegex {
            let ns = result as NSString
            let matches = dropRegex.matches(in: result, options: [], range: NSRange(location: 0, length: ns.length))
            for match in matches.reversed() {
                let tag = ns.substring(with: match.range)
                let lower = tag.lowercased()
                if lower.contains("charset") || lower.contains("http-equiv") {
                    result = (result as NSString).replacingCharacters(in: match.range, with: "")
                }
            }
        }
        return result
    }

    private static func findTagRange(
        in text: String,
        tagName: String
    ) -> (openRange: Range<String.Index>, closeRange: Range<String.Index>?)? {
        let openPattern = "<\(tagName)\\b[^>]*>"
        guard let openRegex = try? NSRegularExpression(pattern: openPattern, options: [.caseInsensitive]),
              let openMatch = openRegex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: (text as NSString).length)),
              let openRange = Range(openMatch.range, in: text) else {
            return nil
        }
        let closePattern = "</\(tagName)\\s*>"
        var closeRange: Range<String.Index>? = nil
        if let closeRegex = try? NSRegularExpression(pattern: closePattern, options: [.caseInsensitive]) {
            let searchStart = openRange.upperBound
            let searchNS = NSRange(searchStart..<text.endIndex, in: text)
            if let closeMatch = closeRegex.firstMatch(in: text, options: [], range: searchNS),
               let cr = Range(closeMatch.range, in: text) {
                closeRange = cr
            }
        }
        return (openRange, closeRange)
    }

    private static func extractAttributesFromTag(_ tag: String, excludingXMLNS: Bool) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"([A-Za-z_:][\w:.-]*)\s*=\s*(?:"([^"]*)"|'([^']*)')"#, options: []) else {
            return ""
        }
        let ns = tag as NSString
        let matches = regex.matches(in: tag, options: [], range: NSRange(location: 0, length: ns.length))
        var parts: [String] = []
        for match in matches {
            let key = ns.substring(with: match.range(at: 1))
            if excludingXMLNS && key.lowercased() == "xmlns" { continue }
            let val = match.range(at: 2).location != NSNotFound
                ? ns.substring(with: match.range(at: 2))
                : ns.substring(with: match.range(at: 3))
            parts.append("\(key)=\"\(SimpleXMLParser.escapeXMLAttribute(val))\"")
        }
        return parts.isEmpty ? "" : " " + parts.joined(separator: " ")
    }

    private static func extractReferencedArchivePaths(
        chapterArchivePath: String,
        htmlBody: String,
        htmlHead: String
    ) -> (archivePaths: Set<String>, cssPaths: Set<String>) {
        let combined = htmlHead + "\n" + htmlBody
        let chapterDir = parentDirectory(of: chapterArchivePath)
        var archivePaths = Set<String>()
        var cssPaths = Set<String>()

        // Attribute references
        if let attrRegex = try? NSRegularExpression(
            pattern: #"\b(?:src|href|xlink:href|data|poster|background)\s*=\s*(?:"([^"]*)"|'([^']*)')"#,
            options: [.caseInsensitive]
        ) {
            let ns = combined as NSString
            let matches = attrRegex.matches(in: combined, options: [], range: NSRange(location: 0, length: ns.length))
            for match in matches {
                let raw = match.range(at: 1).location != NSNotFound
                    ? ns.substring(with: match.range(at: 1))
                    : (match.range(at: 2).location != NSNotFound ? ns.substring(with: match.range(at: 2)) : "")
                if let archivePath = archiveReferenceFrom(basePath: chapterDir, rawReference: raw) {
                    archivePaths.insert(archivePath)
                    if isCssReference(raw, archivePath: archivePath) {
                        cssPaths.insert(archivePath)
                    }
                }
            }
        }

        // srcset attributes
        if let srcsetRegex = try? NSRegularExpression(
            pattern: #"\bsrcset\s*=\s*(?:"([^"]*)"|'([^']*)')"#,
            options: [.caseInsensitive]
        ) {
            let ns = combined as NSString
            let matches = srcsetRegex.matches(in: combined, options: [], range: NSRange(location: 0, length: ns.length))
            for match in matches {
                let raw = match.range(at: 1).location != NSNotFound
                    ? ns.substring(with: match.range(at: 1))
                    : ns.substring(with: match.range(at: 2))
                for candidate in raw.split(separator: ",") {
                    let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
                        .split(separator: " ").first.map(String.init) ?? ""
                    if let archivePath = archiveReferenceFrom(basePath: chapterDir, rawReference: trimmed) {
                        archivePaths.insert(archivePath)
                    }
                }
            }
        }

        // Inline CSS references
        for ref in cssArchiveReferences(basePath: chapterDir, css: combined) {
            archivePaths.insert(ref)
        }

        return (archivePaths, cssPaths)
    }

    private static func buildManifest(_ document: XMLNode) -> [String: ManifestItem] {
        var map: [String: ManifestItem] = [:]
        for item in document.descendants(localName: "item") {
            let id = item.attr("id").trimmingCharacters(in: .whitespacesAndNewlines)
            let href = item.attr("href").trimmingCharacters(in: .whitespacesAndNewlines)
            let mediaType = item.attr("media-type").trimmingCharacters(in: .whitespacesAndNewlines)
            let properties = item.attr("properties").trimmingCharacters(in: .whitespacesAndNewlines)
            if !id.isEmpty && !href.isEmpty {
                map[id] = ManifestItem(href: href, mediaType: mediaType, properties: properties)
            }
        }
        return map
    }

    private static func buildTitleByHref(
        archiveURL: URL,
        entries: [ZipEntryMetadata],
        packageDoc: XMLNode,
        manifest: [String: ManifestItem],
        packageDirectory: String
    ) -> [String: String] {
        var titles: [String: String] = [:]

        // EPUB3 Nav TOC
        let navItems = navManifestItems(manifest)
        for item in navItems {
            let navPath = normalizeArchivePath(base: packageDirectory, relative: decodeArchivePath(item.href))
            let navDir = parentDirectory(of: navPath)
            guard let navData = readZipEntryData(archiveURL: archiveURL, archivePath: navPath, entries: entries),
                  let navDoc = try? SimpleXMLParser.parse(navData) else {
                continue
            }
            let tocNav = navDoc.descendants(localName: "nav").first(where: { nav in
                let typeAttr = nav.attr("epub:type").lowercased()
                let rawType = nav.attr("type").lowercased()
                let role = nav.attr("role").lowercased()
                return typeAttr.contains("toc") || rawType.contains("toc") || role.contains("doc-toc")
            })
            let scope = tocNav ?? navDoc
            for link in scope.descendants(localName: "a") {
                guard link.hasAttr("href") else { continue }
                let title = cleanTocTitle(link.allTextContent)
                guard let archivePath = archiveReferenceFrom(basePath: navDir, rawReference: link.attr("href")) else {
                    continue
                }
                if !title.isEmpty && titles[archivePath] == nil {
                    titles[archivePath] = title
                }
            }
        }

        // EPUB2 NCX TOC
        let ncxItems = ncxManifestItems(document: packageDoc, manifest: manifest)
        for item in ncxItems {
            let ncxPath = normalizeArchivePath(base: packageDirectory, relative: decodeArchivePath(item.href))
            let ncxDir = parentDirectory(of: ncxPath)
            guard let ncxData = readZipEntryData(archiveURL: archiveURL, archivePath: ncxPath, entries: entries),
                  let ncxDoc = try? SimpleXMLParser.parse(ncxData) else {
                continue
            }
            for navPoint in ncxDoc.descendants(localName: "navPoint") {
                guard let contentNode = navPoint.firstChild(localName: "content"),
                      let archivePath = archiveReferenceFrom(basePath: ncxDir, rawReference: contentNode.attr("src")) else {
                    continue
                }
                let rawTitle = navPoint.children(localName: "navLabel").first?.firstChild(localName: "text")?.allTextContent ?? ""
                let title = cleanTocTitle(rawTitle)
                if !title.isEmpty && titles[archivePath] == nil {
                    titles[archivePath] = title
                }
            }
        }

        return titles
    }

    private static func navManifestItems(_ manifest: [String: ManifestItem]) -> [ManifestItem] {
        manifest.values.filter { item in
            let props = item.properties.split(separator: " ").map { $0.lowercased() }
            return props.contains("nav")
                || item.href.lowercased().hasSuffix("nav.xhtml")
                || item.href.lowercased().hasSuffix("toc.xhtml")
        }
    }

    private static func ncxManifestItems(document: XMLNode, manifest: [String: ManifestItem]) -> [ManifestItem] {
        var seen = Set<String>()
        var items: [ManifestItem] = []
        if let spine = document.descendants(localName: "spine").first {
            let tocId = spine.attr("toc").trimmingCharacters(in: .whitespacesAndNewlines)
            if !tocId.isEmpty, let item = manifest[tocId] {
                items.append(item)
                seen.insert(item.href)
            }
        }
        for item in manifest.values {
            if item.mediaType.caseInsensitiveCompare("application/x-dtbncx+xml") == .orderedSame
                || item.href.lowercased().hasSuffix(".ncx") {
                if seen.insert(item.href).inserted {
                    items.append(item)
                }
            }
        }
        return items
    }

    private static func buildChapters(
        root: URL,
        entries: [ZipEntryMetadata],
        packageDoc: XMLNode,
        manifest: [String: ManifestItem],
        packageDirectory: String,
        titleByHref: [String: String]
    ) -> [EpubChapter] {
        var chapters: [EpubChapter] = []
        let itemRefs = packageDoc.descendants(localName: "itemref")
        for (index, element) in itemRefs.enumerated() {
            let idRef = element.attr("idref").trimmingCharacters(in: .whitespacesAndNewlines)
            guard let item = manifest[idRef], isReadableChapter(item) else {
                continue
            }
            let archivePath = normalizeArchivePath(base: packageDirectory, relative: decodeArchivePath(item.href))
            guard findZipEntry(entries, archivePath: archivePath) != nil else {
                continue
            }
            let fileURL = try? resolveInside(root: root, archivePath: archivePath)
            let filePath = fileURL?.path ?? root.appendingPathComponent(archivePath).path
            chapters.append(
                EpubChapter(
                    title: titleByHref[archivePath] ?? prettyChapterTitle(href: item.href, index: index),
                    filePath: filePath,
                    archivePath: archivePath
                )
            )
        }
        return chapters
    }

    private static func isReadableChapter(_ item: ManifestItem) -> Bool {
        let lowerHref = item.href.lowercased()
        return item.mediaType.lowercased().contains("html")
            || lowerHref.hasSuffix(".xhtml")
            || lowerHref.hasSuffix(".html")
            || lowerHref.hasSuffix(".htm")
    }

    private static func copyArchive(from src: URL, to dst: URL) throws {
        let data = try Data(contentsOf: src)
        try data.write(to: dst, options: .atomic)
    }

    private static func readZipEntryData(
        archiveURL: URL,
        archivePath: String,
        entries: [ZipEntryMetadata]
    ) -> Data? {
        let normalized = normalizeArchivePath(base: "", relative: archivePath)
        guard let entry = findZipEntry(entries, archivePath: normalized) else {
            return nil
        }
        return try? ZipArchiveReader.readEntryData(archiveURL: archiveURL, entryName: entry.name)
    }

    private static func findZipEntry(_ entries: [ZipEntryMetadata], archivePath: String) -> ZipEntryMetadata? {
        let normalized = normalizeArchivePath(base: "", relative: archivePath)
        guard !normalized.isEmpty else { return nil }
        if let exact = entries.first(where: { $0.name == normalized }) {
            return exact
        }
        let lower = normalized.lowercased()
        return entries.first { $0.name.replacingOccurrences(of: "\\", with: "/").lowercased() == lower }
    }

    private static func ensureChapterExtracted(book: EpubBook, chapter: EpubChapter) throws {
        if FileManager.default.fileExists(atPath: chapter.filePath) {
            return
        }
        guard let archiveFile = book.archiveFile else { return }
        let archivePath = chapter.archivePath
        guard !archivePath.isEmpty else { return }
        let entries = try ZipArchiveReader.listEntries(path: archiveFile.path)
        let extracted = extractEntry(book: book, entries: entries, archivePath: archivePath)
        if extracted == nil {
            throw EpubEngineError.invalidEpub
        }
    }

    private static func extractReferencedAssets(
        book: EpubBook,
        chapterArchivePath: String,
        archivePaths: Set<String>,
        cssPaths: Set<String>
    ) {
        guard let archiveFile = book.archiveFile, !archivePaths.isEmpty || !cssPaths.isEmpty else {
            return
        }
        guard let entries = try? ZipArchiveReader.listEntries(path: archiveFile.path) else {
            return
        }
        for path in archivePaths {
            _ = extractEntry(book: book, entries: entries, archivePath: path)
        }
        for cssPath in cssPaths {
            let cssDir = parentDirectory(of: cssPath)
            guard let cssData = readZipEntryData(archiveURL: archiveFile, archivePath: cssPath, entries: entries) else {
                continue
            }
            let css = decodeLocalText(cssData)
            for ref in cssArchiveReferences(basePath: cssDir, css: css) {
                _ = extractEntry(book: book, entries: entries, archivePath: ref)
            }
        }
        _ = chapterArchivePath
    }

    private static func extractEntry(
        book: EpubBook,
        entries: [ZipEntryMetadata],
        archivePath: String
    ) -> URL? {
        guard let archiveFile = book.archiveFile else { return nil }
        let normalized = normalizeArchivePath(base: "", relative: archivePath)
        guard !normalized.isEmpty else { return nil }
        guard let target = try? resolveInside(root: book.extractedRoot, archivePath: normalized) else {
            return nil
        }
        guard let entry = findZipEntry(entries, archivePath: normalized) else { return nil }
        let fm = FileManager.default

        if entry.isDirectory {
            try? fm.createDirectory(at: target, withIntermediateDirectories: true)
            return target
        }
        if fm.fileExists(atPath: target.path) {
            if let attrs = try? fm.attributesOfItem(atPath: target.path),
               let size = (attrs[.size] as? NSNumber)?.int64Value,
               size > 0 && (entry.uncompressedSize == 0 || UInt64(size) == entry.uncompressedSize) {
                return target
            }
        }
        guard let data = try? ZipArchiveReader.readEntryData(archiveURL: archiveFile, entryName: entry.name) else {
            return nil
        }
        try? fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: target, options: .atomic)
        return target
    }

    private static func isCssReference(_ rawReference: String, archivePath: String) -> Bool {
        let clean = rawReference.split(separator: "#").first?.split(separator: "?").first.map(String.init)?.lowercased() ?? ""
        return clean.hasSuffix(".css") || archivePath.lowercased().hasSuffix(".css")
    }

    private static func cssArchiveReferences(basePath: String, css: String) -> [String] {
        var refs: [String] = []
        let ns = css as NSString
        let full = NSRange(location: 0, length: ns.length)
        for match in cssUrlRegex.matches(in: css, options: [], range: full) {
            if match.numberOfRanges > 2 {
                let ref = ns.substring(with: match.range(at: 2))
                if let path = archiveReferenceFrom(basePath: basePath, rawReference: ref) {
                    refs.append(path)
                }
            }
        }
        for match in cssImportRegex.matches(in: css, options: [], range: full) {
            if match.numberOfRanges > 1 {
                let ref = ns.substring(with: match.range(at: 1))
                if let path = archiveReferenceFrom(basePath: basePath, rawReference: ref) {
                    refs.append(path)
                }
            }
        }
        var seen = Set<String>()
        return refs.filter { seen.insert($0).inserted }
    }

    private static func archiveReferenceFrom(basePath: String, rawReference: String) -> String? {
        var reference = rawReference.trimmingCharacters(in: .whitespacesAndNewlines)
        if let hash = reference.firstIndex(of: "#") { reference = String(reference[..<hash]) }
        if let q = reference.firstIndex(of: "?") { reference = String(reference[..<q]) }
        reference = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        if reference.isEmpty || isExternalReference(reference) {
            return nil
        }
        let decoded = decodeArchivePath(reference)
        let normalized = normalizeArchivePath(base: basePath, relative: decoded)
        return normalized.isEmpty ? nil : normalized
    }

    private static func decodeArchivePath(_ reference: String) -> String {
        if reference.contains("%") {
            return reference.removingPercentEncoding ?? reference
        }
        return reference
    }

    private static func isExternalReference(_ reference: String) -> Bool {
        let lower = reference.lowercased()
        return lower.hasPrefix("//")
            || lower.hasPrefix("data:")
            || lower.hasPrefix("http:")
            || lower.hasPrefix("https:")
            || lower.hasPrefix("mailto:")
            || lower.hasPrefix("tel:")
            || lower.hasPrefix("javascript:")
            || lower.hasPrefix("file:")
            || lower.hasPrefix("android.resource:")
    }

    private static func resolveInside(root: URL, archivePath: String) throws -> URL {
        let rootPath = root.standardizedFileURL.path
        let candidate = root.appendingPathComponent(archivePath).standardizedFileURL
        let candidatePath = candidate.path
        guard candidatePath == rootPath || candidatePath.hasPrefix(rootPath + "/") else {
            throw EpubEngineError.unsafePath
        }
        return candidate
    }

    public static func normalizeArchivePath(base: String, relative: String) -> String {
        let normalizedRelative = relative.replacingOccurrences(of: "\\", with: "/")
        let combined: String
        if normalizedRelative.hasPrefix("/") {
            var s = normalizedRelative
            while s.hasPrefix("/") { s.removeFirst() }
            combined = s
        } else {
            combined = [base, normalizedRelative]
                .filter { !$0.isEmpty }
                .joined(separator: "/")
                .replacingOccurrences(of: "\\", with: "/")
        }
        var segments: [String] = []
        for part in combined.split(separator: "/", omittingEmptySubsequences: false) {
            let p = String(part)
            if p.isEmpty || p == "." {
                continue
            } else if p == ".." {
                if !segments.isEmpty { segments.removeLast() }
            } else {
                segments.append(p)
            }
        }
        return segments.joined(separator: "/")
    }

    private static func parentDirectory(of archivePath: String) -> String {
        guard let slash = archivePath.lastIndex(of: "/") else { return "" }
        return String(archivePath[..<slash])
    }

    private static func cleanEpubError(_ error: Error) -> EpubEngineError {
        if let e = error as? EpubEngineError { return e }
        let message = (error as NSError).localizedDescription
        if message.localizedCaseInsensitiveContains("readable chapters") {
            return .noReadableChapters
        }
        if message.localizedCaseInsensitiveContains("unable to read") {
            return .unableToRead
        }
        return .invalidEpub
    }

    private static func prettyChapterTitle(href: String, index: Int) -> String {
        let base = href.split(separator: "/").last.map(String.init) ?? href
        let stem = base.lastIndex(of: ".").map { String(base[..<$0]) } ?? base
        let cleaned = stem
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty || cleaned.caseInsensitiveCompare("index") == .orderedSame {
            return "Section \(index + 1)"
        }
        return cleaned.split(separator: " ").map { token -> String in
            guard let first = token.first else { return "" }
            return first.isLowercase ? first.uppercased() + token.dropFirst() : String(token)
        }.joined(separator: " ")
    }

    private static func cleanTocTitle(_ rawTitle: String) -> String {
        rawTitle.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
