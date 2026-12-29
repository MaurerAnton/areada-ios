// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

public final class XMLNode {
    public var name: String
    public var attributes: [String: String]
    public var children: [XMLNode]
    public var textContent: String

    public init(name: String, attributes: [String: String] = [:], children: [XMLNode] = [], textContent: String = "") {
        self.name = name
        self.attributes = attributes
        self.children = children
        self.textContent = textContent
    }

    public var localName: String {
        let lower = name.lowercased()
        if let colon = lower.lastIndex(of: ":") {
            return String(lower[lower.index(after: colon)...])
        }
        return lower
    }

    public var allTextContent: String {
        if children.isEmpty {
            return textContent
        }
        var out = textContent
        for child in children {
            out += child.allTextContent
        }
        return out
    }

    public func attr(_ key: String) -> String {
        if let exact = attributes[key] { return exact }
        let lowerKey = key.lowercased()
        for (k, v) in attributes where k.lowercased() == lowerKey {
            return v
        }
        return ""
    }

    public func hasAttr(_ key: String) -> Bool {
        if attributes[key] != nil { return true }
        let lowerKey = key.lowercased()
        return attributes.keys.contains { $0.lowercased() == lowerKey }
    }

    public func firstChild(localName target: String) -> XMLNode? {
        children.first { $0.localName == target }
    }

    public func children(localName target: String) -> [XMLNode] {
        children.filter { $0.localName == target }
    }

    public func descendants(localName target: String) -> [XMLNode] {
        var result: [XMLNode] = []
        func walk(_ node: XMLNode) {
            for child in node.children {
                if child.localName == target {
                    result.append(child)
                }
                walk(child)
            }
        }
        walk(self)
        return result
    }

    public func allDescendants() -> [XMLNode] {
        var result: [XMLNode] = []
        for child in children {
            result.append(child)
            result.append(contentsOf: child.allDescendants())
        }
        return result
    }

    public func findAllByLocalName(_ target: String) -> [XMLNode] {
        let want = target.lowercased()
        if children.isEmpty { return localName == want ? [self] : [] }
        var result: [XMLNode] = []
        if localName == want { result.append(self) }
        for child in children {
            result.append(contentsOf: child.findAllByLocalName(want))
        }
        return result
    }
}

public enum XMLParserError: Error, LocalizedError {
    case emptyInput
    case malformedXML(String)

    public var errorDescription: String? {
        switch self {
        case .emptyInput: return "Empty XML document."
        case .malformedXML(let msg): return "Malformed XML: \(msg)"
        }
    }
}

public enum SimpleXMLParser {
    private static let namedEntities: [String: String] = [
        "amp": "&",
        "lt": "<",
        "gt": ">",
        "quot": "\"",
        "apos": "'",
        "nbsp": "\u{00A0}",
        "mdash": "\u{2014}",
        "ndash": "\u{2013}",
        "hellip": "\u{2026}",
        "copy": "\u{00A9}",
        "reg": "\u{00AE}",
        "trade": "\u{2122}",
        "laquo": "\u{00AB}",
        "raquo": "\u{00BB}",
        "lsquo": "\u{2018}",
        "rsquo": "\u{2019}",
        "ldquo": "\u{201C}",
        "rdquo": "\u{201D}",
        "bull": "\u{2022}",
        "middot": "\u{00B7}"
    ]

    public static func decodeEntities(_ raw: String) -> String {
        guard raw.contains("&") else { return raw }
        var result = ""
        result.reserveCapacity(raw.count)
        var index = raw.startIndex
        while index < raw.endIndex {
            let ch = raw[index]
            if ch == "&" {
                if let semi = raw[index...].firstIndex(of: ";") {
                    let entity = String(raw[raw.index(after: index)..<semi])
                    let decoded = decodeEntity(entity)
                    if let decoded {
                        result.append(decoded)
                        index = raw.index(after: semi)
                        continue
                    }
                }
            }
            result.append(ch)
            index = raw.index(after: index)
        }
        return result
    }

    private static func decodeEntity(_ entity: String) -> String? {
        if entity.hasPrefix("#x") || entity.hasPrefix("#X") {
            let hex = String(entity.dropFirst(2))
            guard let val = UInt32(hex, radix: 16), let scalar = UnicodeScalar(val) else { return nil }
            return String(scalar)
        }
        if entity.hasPrefix("#") {
            let dec = String(entity.dropFirst(1))
            guard let val = UInt32(dec), let scalar = UnicodeScalar(val) else { return nil }
            return String(scalar)
        }
        return namedEntities[entity] ?? namedEntities[entity.lowercased()]
    }

    public static func escapeXMLText(_ raw: String) -> String {
        raw.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    public static func escapeXMLAttribute(_ raw: String) -> String {
        escapeXMLText(raw)
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    public static func parse(_ data: Data) throws -> XMLNode {
        let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .utf16)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
        return try parse(text)
    }

    public static func parse(_ xml: String) throws -> XMLNode {
        let chars = Array(xml)
        if chars.isEmpty {
            throw XMLParserError.emptyInput
        }
        var index = 0
        let root = XMLNode(name: "#document")
        let stack: [XMLNode] = [root]
        var current = root

        while index < chars.count {
            if chars[index] == "<" {
                // Comment
                if index + 3 < chars.count && chars[index + 1] == "!" && chars[index + 2] == "-" && chars[index + 3] == "-" {
                    index += 4
                    while index + 2 < chars.count {
                        if chars[index] == "-" && chars[index + 1] == "-" && chars[index + 2] == ">" {
                            index += 3
                            break
                        }
                        index += 1
                    }
                    if index + 2 >= chars.count { break }
                    continue
                }
                // CDATA
                if index + 8 < chars.count && String(chars[index..<(index + 9)]) == "<![CDATA[" {
                    index += 9
                    var cdata = ""
                    while index < chars.count {
                        if index + 2 < chars.count && chars[index] == "]" && chars[index + 1] == "]" && chars[index + 2] == ">" {
                            index += 3
                            break
                        }
                        cdata.append(chars[index])
                        index += 1
                    }
                    current.textContent.append(cdata)
                    continue
                }
                // Processing instruction or DOCTYPE
                if index + 1 < chars.count && (chars[index + 1] == "?" || chars[index + 1] == "!") {
                    if index + 1 < chars.count && chars[index + 1] == "?" {
                        index += 2
                        while index + 1 < chars.count {
                            if chars[index] == "?" && chars[index + 1] == ">" {
                                index += 2
                                break
                            }
                            index += 1
                        }
                        continue
                    } else {
                        // DOCTYPE - skip handling internal subset [...]
                        index += 2
                        var bracketDepth = 0
                        while index < chars.count {
                            let c = chars[index]
                            if c == "[" { bracketDepth += 1 }
                            else if c == "]" { bracketDepth = max(bracketDepth - 1, 0) }
                            else if c == ">" && bracketDepth == 0 {
                                index += 1
                                break
                            }
                            index += 1
                        }
                        continue
                    }
                }
                // Closing tag
                if index + 1 < chars.count && chars[index + 1] == "/" {
                    index += 2
                    var tagName = ""
                    while index < chars.count && chars[index] != ">" {
                        tagName.append(chars[index])
                        index += 1
                    }
                    if index < chars.count { index += 1 }
                    let closeName = tagName.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let matchIdx = stack.lastIndex(where: { $0.localName == normalizeTagName(closeName).localName }) {
                        let node = stack[matchIdx]
                        stack.removeSubrange((matchIdx + 1)..<stack.count)
                        current = stack.last ?? root
                        _ = node
                    }
                    continue
                }
                // Opening tag
                index += 1
                var tagName = ""
                while index < chars.count && !chars[index].isWhitespace && chars[index] != ">" && chars[index] != "/" {
                    tagName.append(chars[index])
                    index += 1
                }
                var attrs: [String: String] = [:]
                var selfClosing = false
                while index < chars.count {
                    while index < chars.count && chars[index].isWhitespace { index += 1 }
                    if index >= chars.count { break }
                    if chars[index] == ">" {
                        index += 1
                        break
                    }
                    if chars[index] == "/" {
                        selfClosing = true
                        index += 1
                        if index < chars.count && chars[index] == ">" {
                            index += 1
                        }
                        break
                    }
                    var attrName = ""
                    while index < chars.count && chars[index] != "=" && !chars[index].isWhitespace && chars[index] != ">" && chars[index] != "/" {
                        attrName.append(chars[index])
                        index += 1
                    }
                    while index < chars.count && chars[index].isWhitespace { index += 1 }
                    var attrValue = ""
                    if index < chars.count && chars[index] == "=" {
                        index += 1
                        while index < chars.count && chars[index].isWhitespace { index += 1 }
                        if index < chars.count && (chars[index] == "\"" || chars[index] == "'") {
                            let quote = chars[index]
                            index += 1
                            while index < chars.count && chars[index] != quote {
                                attrValue.append(chars[index])
                                index += 1
                            }
                            if index < chars.count { index += 1 }
                        } else {
                            while index < chars.count && !chars[index].isWhitespace && chars[index] != ">" && chars[index] != "/" {
                                attrValue.append(chars[index])
                                index += 1
                            }
                        }
                    }
                    if !attrName.isEmpty {
                        attrs[normalizeTagName(attrName)] = decodeEntities(attrValue)
                    }
                }

                let node = XMLNode(name: normalizeTagName(tagName), attributes: attrs)
                current.children.append(node)
                if !selfClosing {
                    stack.append(node)
                    current = node
                }
            } else {
                var chunk = ""
                while index < chars.count && chars[index] != "<" {
                    chunk.append(chars[index])
                    index += 1
                }
                let decoded = decodeEntities(chunk)
                if !decoded.isEmpty {
                    current.textContent.append(decoded)
                }
            }
        }

        // Return first element child of document wrapper, or wrapper itself
        if let first = root.children.first {
            return first
        }
        return root
    }

    private static func normalizeTagName(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private extension String {
    var localName: String {
        let lower = lowercased()
        if let colon = lower.lastIndex(of: ":") {
            return String(lower[lower.index(after: colon)...])
        }
        return lower
    }
}
