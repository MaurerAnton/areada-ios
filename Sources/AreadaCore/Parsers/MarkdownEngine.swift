// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

public struct RenderedChapter: Equatable, Hashable, Sendable, Codable {
    public var title: String
    public var baseUrl: String
    public var html: String

    public init(title: String, baseUrl: String = "", html: String) {
        self.title = title
        self.baseUrl = baseUrl
        self.html = html
    }
}

public struct MarkdownBook: Equatable, Hashable, Sendable, Codable {
    public var title: String
    public var content: String
    public var chapters: [RenderedChapter]

    public init(
        title: String,
        content: String,
        chapters: [RenderedChapter]? = nil
    ) {
        self.title = title
        self.content = content
        self.chapters = chapters ?? [RenderedChapter(title: title, baseUrl: "", html: content)]
    }
}

public enum MarkdownEngine {
    public static func parse(
        text: String,
        fallbackTitle: String
    ) -> MarkdownBook {
        let title = extractTitle(text: text, fallback: fallbackTitle)
        return MarkdownBook(title: title, content: text)
    }

    public static func parse(url: URL, fallbackTitle: String) throws -> MarkdownBook {
        let data = try Data(contentsOf: url)
        let text = decodeLocalText(data)
        return parse(text: text, fallbackTitle: fallbackTitle)
    }

    public static func extractTitle(text: String, fallback: String) -> String {
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("# ") {
                let extracted = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                if !extracted.isEmpty {
                    return extracted
                }
            }
        }
        return fallback
    }

    public static func render(
        book: MarkdownBook,
        chapterIndex: Int = 0,
        preferences: ReaderPreferences,
        paletteOverride: ReaderRenderPalette? = nil,
        scrollToEnd: Bool = false,
        baseUrl: String = ""
    ) -> RenderedChapter {
        let palette = paletteOverride ?? preferences.themeMode.renderPalette()
        let fontSize = min(max(preferences.fontSizeSp, 14), 30)
        let lineSpacing = min(max(preferences.lineSpacing, 1.2), 2.4)
        let scrollThumbColor = palette.onSurfaceVariantHex
        let content = convertMarkdownToHtml(book.content)
        let scrollScript = scrollToEnd
            ? "<script>window.scrollTo(0,document.body.scrollHeight)</script>"
            : ""
        let codeFontSize = Int(Double(fontSize) * 0.9)

        let html = """
        <!DOCTYPE html>
        <html>
        <head>
            <meta charset="utf-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=5.0, user-scalable=yes">
            <style>
                html { -webkit-text-size-adjust: none !important; text-size-adjust: none !important; }
                html, body {
                    margin: 0; padding: 0;
                    background: \(palette.backgroundHex);
                    color: \(palette.textHex);
                    font-family: \(preferences.fontChoice.cssFamily);
                    font-size: \(fontSize)px !important;
                    line-height: \(lineSpacing) !important;
                }
                body { padding: 0 max(18px,5vw) 132px; text-align: justify; word-break: break-word; overflow-wrap: break-word; }
                ::-webkit-scrollbar { width: 6px; height: 6px; }
                ::-webkit-scrollbar-track { background: transparent; }
                ::-webkit-scrollbar-thumb { background-color: \(scrollThumbColor); border-radius: 999px; }
                img, table, video, picture, figure { box-sizing: border-box; max-width: 100%; height: auto; }
                body * { text-decoration: none !important; }
                p, div, span, li, td, th, blockquote, pre, em, strong, i, b, u, a, font, small, sup, sub, ins, section, article {
                    font-family: inherit !important; font-size: inherit !important;
                    line-height: inherit !important; text-decoration: none !important;
                }
                h1 { font-size: \(fontSize + 8)px !important; margin-top: 1.5em; border-top: 1px solid \(palette.mutedHex); padding-top: 0.75em; }
                h2 { font-size: \(fontSize + 5)px !important; margin-top: 1.2em; border-top: 1px solid \(palette.mutedHex); padding-top: 0.75em; }
                h3, h4, h5, h6 { font-size: \(fontSize + 3)px !important; margin-top: 1em; }
                p, li { margin-top: 0; margin-bottom: 1em; }
                a, a:link, a:visited { color: \(palette.accentHex); text-decoration: none !important; border-bottom: 0 !important; }
                blockquote { border-left: 3px solid \(palette.mutedHex); margin-left: 0; padding-left: 1em; color: \(palette.mutedHex); }
                pre, code { background: \(palette.surfaceHex); border-radius: 4px; padding: 2px 4px; font-family: monospace !important; font-size: \(codeFontSize)px !important; overflow-x: auto; }
                pre { padding: 0.75em 1em; white-space: pre-wrap; word-break: break-all; }
                hr { border: none; border-top: 1px solid \(palette.mutedHex); margin: 1.5em 0; }
                img { display: block; max-width: 100%; margin: 0.5em auto; }
                ul, ol { padding-left: 1.5em; margin-bottom: 1em; }
                li { margin-bottom: 0.25em; }
            </style>
        </head>
        <body>\(content)\(scrollScript)</body>
        </html>
        """

        return RenderedChapter(title: book.title, baseUrl: baseUrl, html: html)
    }

    public static func convertMarkdownToHtml(_ markdown: String) -> String {
        let lines = markdown.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        var result = ""
        var i = 0

        let htmlStartPrefixes = [
            "<p", "</p", "<br", "<img", "<a ", "</a", "<b>", "</b>", "<i>", "</i>",
            "<div", "</div", "<span", "</span", "<table", "</table", "<tr", "</tr",
            "<td", "</td", "<th", "</th", "<ul", "</ul", "<ol", "</ol", "<li", "</li",
            "<h", "<pre", "</pre", "<code", "</code", "<hr", "<sup", "<sub", "<ins",
            "<del", "<details", "<summary", "<blockquote", "<dl", "<dt", "<dd"
        ]

        let orderedListRegex = try! NSRegularExpression(pattern: #"^\d+\.\s+.*"#, options: [])

        func matchesOrdered(_ line: String) -> Bool {
            let ns = line as NSString
            return orderedListRegex.firstMatch(in: line, options: [], range: NSRange(location: 0, length: ns.length)) != nil
        }

        while i < lines.count {
            let line = lines[i]

            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                i += 1
                continue
            }

            if line.hasPrefix("```") {
                let lang = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var codeLines: [String] = []
                i += 1
                while i < lines.count && !lines[i].hasPrefix("```") {
                    codeLines.append(escapeHtml(lines[i]))
                    i += 1
                }
                i += 1
                let joined = codeLines.joined(separator: "<br>")
                if !lang.isEmpty {
                    result += "<pre><code class=\"language-\(escapeHtml(lang))\">\(joined)</code></pre>"
                } else {
                    result += "<pre><code>\(joined)</code></pre>"
                }
                continue
            }

            let trimmedStart = line.drop(while: { $0 == " " || $0 == "\t" })
            if trimmedStart.hasPrefix("<") && line.contains(">") {
                let lowered = String(trimmedStart).lowercased()
                let isHtmlFragment = htmlStartPrefixes.contains { lowered.hasPrefix($0) }
                if isHtmlFragment {
                    result += line
                    i += 1
                    continue
                }
            }

            if line.hasPrefix("---") || line.hasPrefix("***") || line.hasPrefix("___") {
                result += "<hr>"
                i += 1
                continue
            }

            if line.hasPrefix("# ") {
                result += "<h1>\(convertInline(String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)))</h1>"
                i += 1
                continue
            }
            if line.hasPrefix("## ") {
                result += "<h2>\(convertInline(String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)))</h2>"
                i += 1
                continue
            }
            if line.hasPrefix("### ") {
                result += "<h3>\(convertInline(String(line.dropFirst(4)).trimmingCharacters(in: .whitespaces)))</h3>"
                i += 1
                continue
            }
            if line.hasPrefix("#### ") {
                result += "<h4>\(convertInline(String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)))</h4>"
                i += 1
                continue
            }
            if line.hasPrefix("##### ") {
                result += "<h5>\(convertInline(String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)))</h5>"
                i += 1
                continue
            }
            if line.hasPrefix("###### ") {
                result += "<h6>\(convertInline(String(line.dropFirst(7)).trimmingCharacters(in: .whitespaces)))</h6>"
                i += 1
                continue
            }

            if line.hasPrefix("> ") {
                var quoteLines: [String] = []
                while i < lines.count && (lines[i].hasPrefix("> ") || lines[i].trimmingCharacters(in: .whitespaces).isEmpty) {
                    if lines[i].hasPrefix("> ") {
                        quoteLines.append(convertInline(String(lines[i].dropFirst(2)).trimmingCharacters(in: .whitespaces)))
                    }
                    i += 1
                }
                result += "<blockquote>\(quoteLines.joined(separator: "<br>"))</blockquote>"
                continue
            }

            if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("+ ") {
                var items: [String] = []
                while i < lines.count && (lines[i].hasPrefix("- ") || lines[i].hasPrefix("* ") || lines[i].hasPrefix("+ ")) {
                    let body = String(lines[i].dropFirst(1)).drop(while: { $0 == " " })
                    items.append("<li>\(convertInline(String(body)))</li>")
                    i += 1
                }
                if !items.isEmpty {
                    result += "<ul>\(items.joined())</ul>"
                }
                continue
            }

            if matchesOrdered(line) {
                var items: [String] = []
                while i < lines.count && matchesOrdered(lines[i]) {
                    let raw = lines[i]
                    if let dotSpace = raw.range(of: ". ") {
                        let content = String(raw[dotSpace.upperBound...])
                        items.append("<li>\(convertInline(content))</li>")
                    }
                    i += 1
                }
                if !items.isEmpty {
                    result += "<ol>\(items.joined())</ol>"
                }
                continue
            }

            if line.hasPrefix("    ") || line.hasPrefix("\t") {
                var codeLines: [String] = []
                while i < lines.count && (lines[i].hasPrefix("    ") || lines[i].hasPrefix("\t")) {
                    let stripped: String
                    if lines[i].hasPrefix("    ") {
                        stripped = String(lines[i].dropFirst(4))
                    } else {
                        stripped = String(lines[i].dropFirst(1))
                    }
                    codeLines.append(escapeHtml(stripped))
                    i += 1
                }
                result += "<pre><code>\(codeLines.joined(separator: "<br>"))</code></pre>"
                continue
            }

            result += "<p>\(convertInline(line))</p>"
            i += 1
        }

        return result
    }

    public static func convertInline(_ text: String) -> String {
        var result = escapeHtml(text)

        let replacements: [(String, String, NSRegularExpression.Options)] = [
            (#"\*\*\*(.+?)\*\*\*"#, "<strong><em>$1</em></strong>", []),
            (#"___([^_]+)___"#, "<strong><em>$1</em></strong>", []),
            (#"\*\*(.+?)\*\*"#, "<strong>$1</strong>", []),
            (#"__([^_]+)__"#, "<strong>$1</strong>", []),
            (#"(?<!\*)\*([^*]+?)\*(?!\*)"#, "<em>$1</em>", []),
            (#"(?<!_)_([^_]+?)_(?!_)"#, "<em>$1</em>", []),
            (#"`([^`]+)`"#, "<code>$1</code>", []),
            (#"!\[(.*?)]\((.*?)\)"#, #"<img src="$2" alt="$1" loading="lazy">"#, []),
            (#"\[([^*`\n]+?)]\((.*?)\)"#, #"<a href="$2">$1</a>"#, [])
        ]

        for (pattern, template, opts) in replacements {
            if let regex = try? NSRegularExpression(pattern: pattern, options: opts) {
                let range = NSRange(location: 0, length: (result as NSString).length)
                result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: template)
            }
        }
        return result
    }

    public static func escapeHtml(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
