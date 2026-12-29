// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

public struct NoteSection: Equatable, Hashable, Sendable, Codable {
    public var title: String
    public var content: String
    public var pinned: Bool

    public init(title: String, content: String, pinned: Bool = false) {
        self.title = title
        self.content = content
        self.pinned = pinned
    }
}

public struct NoteSectionDocument: Equatable, Sendable {
    public var sections: [NoteSection]
    public var hasExplicitSections: Bool

    public init(sections: [NoteSection], hasExplicitSections: Bool) {
        self.sections = sections
        self.hasExplicitSections = hasExplicitSections
    }
}

public let DefaultNoteSectionTitle = "Note"
public let DefaultRecoveredSectionTitle = "Section"
public let NewNoteSectionTitle = "New section"

private func normalizeNoteLineEndings(_ value: String) -> String {
    value
        .replacingOccurrences(of: "\r\n", with: "\n")
        .replacingOccurrences(of: "\r", with: "\n")
}

private func trimNewlines(_ value: String) -> String {
    var chars = Array(value)
    while let first = chars.first, first == "\n" {
        chars.removeFirst()
    }
    while let last = chars.last, last == "\n" {
        chars.removeLast()
    }
    return String(chars)
}

private func isBlank(_ value: String) -> Bool {
    value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
}

public func parseNoteSections(_ text: String) -> NoteSectionDocument {
    let normalizedText = normalizeNoteLineEndings(text)
    let nsText = normalizedText as NSString
    let fullLength = nsText.length
    let regex = try! NSRegularExpression(pattern: "(?m)^#[ \\t]*(.*?)[ \\t]*$", options: [])

    let matches = regex.matches(in: normalizedText, options: [], range: NSRange(location: 0, length: fullLength))
    if matches.isEmpty {
        return NoteSectionDocument(
            sections: [NoteSection(title: DefaultNoteSectionTitle, content: normalizedText)],
            hasExplicitSections: false
        )
    }

    var sections: [NoteSection] = []
    let firstHeadingStart = matches[0].range.location
    let leadingRaw = nsText.substring(to: firstHeadingStart)
    let leadingText = trimNewlines(leadingRaw)
    if !isBlank(leadingText) {
        sections.append(
            NoteSection(
                title: uniqueNoteSectionTitle(DefaultNoteSectionTitle, sections: sections),
                content: leadingText
            )
        )
    }

    for (index, heading) in matches.enumerated() {
        let nextStart = index + 1 < matches.count ? matches[index + 1].range.location : fullLength
        let headingEnd = heading.range.location + heading.range.length
        let contentStart = min(headingEnd, fullLength)
        let contentRange = NSRange(location: contentStart, length: max(nextStart - contentStart, 0))
        var content = nsText.substring(with: contentRange)
        if content.hasPrefix("\n") {
            content.removeFirst()
        }
        content = trimNewlines(content)

        let rawTitleRange = heading.range(at: 1)
        let rawTitle = rawTitleRange.location != NSNotFound
            ? nsText.substring(with: rawTitleRange)
            : ""

        sections.append(
            NoteSection(
                title: uniqueNoteSectionTitle(
                    rawTitle,
                    sections: sections,
                    fallback: DefaultRecoveredSectionTitle
                ),
                content: content
            )
        )
    }

    return NoteSectionDocument(
        sections: sections.isEmpty ? [NoteSection(title: DefaultNoteSectionTitle, content: "")] : sections,
        hasExplicitSections: true
    )
}

public func serializeNoteSections(_ sections: [NoteSection]) -> String {
    let normalizedSections = sanitizeNoteSections(sections)
    return normalizedSections.map { section in
        let content = trimNewlines(normalizeNoteLineEndings(section.content))
        if isBlank(content) {
            return "# \(section.title)"
        } else {
            return "# \(section.title)\n\n\(content)"
        }
    }.joined(separator: "\n\n")
}

public func addNoteSection(
    _ sections: [NoteSection],
    requestedTitle: String = NewNoteSectionTitle
) -> [NoteSection] {
    let clean = sanitizeNoteSections(sections)
    let title = uniqueNoteSectionTitle(
        requestedTitle,
        sections: sections,
        fallback: NewNoteSectionTitle
    )
    return clean + [NoteSection(title: title, content: "")]
}

public func renameNoteSection(
    _ sections: [NoteSection],
    index: Int,
    requestedTitle: String
) -> [NoteSection] {
    guard index >= 0 && index < sections.count else {
        return sanitizeNoteSections(sections)
    }
    let sanitized = sanitizeNoteSections(sections)
    let newTitle = uniqueNoteSectionTitle(
        requestedTitle,
        sections: sanitized,
        excludingIndex: index,
        fallback: sanitized[index].title
    )
    return sanitized.enumerated().map { idx, section in
        var copy = section
        if idx == index {
            copy.title = newTitle
        }
        return copy
    }
}

public func resolveNoteSectionIndex(
    _ sections: [NoteSection],
    savedTitle: String?
) -> Int {
    guard !sections.isEmpty else {
        return 0
    }
    let cleanTitle = savedTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if cleanTitle.isEmpty {
        return 0
    }
    if let idx = sections.firstIndex(where: { $0.title == cleanTitle }) {
        return idx
    }
    return 0
}

public func sanitizeNoteSections(_ sections: [NoteSection]) -> [NoteSection] {
    var sanitized: [NoteSection] = []
    sanitized.reserveCapacity(sections.count)
    for section in sections {
        sanitized.append(
            NoteSection(
                title: uniqueNoteSectionTitle(section.title, sections: sanitized),
                content: normalizeNoteLineEndings(section.content),
                pinned: section.pinned
            )
        )
    }
    if sanitized.isEmpty {
        return [NoteSection(title: DefaultNoteSectionTitle, content: "")]
    }
    return sanitized
}

public func uniqueNoteSectionTitle(
    _ requestedTitle: String,
    sections: [NoteSection],
    excludingIndex: Int? = nil,
    fallback: String = DefaultNoteSectionTitle
) -> String {
    let collapsed = requestedTitle
        .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    var stripped = collapsed
    if stripped.hasPrefix("#") {
        stripped.removeFirst()
    }
    stripped = stripped.trimmingCharacters(in: .whitespacesAndNewlines)
    var baseTitle = stripped.isEmpty ? fallback : stripped
    if baseTitle.isEmpty {
        baseTitle = DefaultNoteSectionTitle
    }

    var existingTitles = Set<String>()
    for (idx, section) in sections.enumerated() {
        if excludingIndex == nil || idx != excludingIndex {
            existingTitles.insert(section.title.lowercased())
        }
    }

    if !existingTitles.contains(baseTitle.lowercased()) {
        return baseTitle
    }

    var suffix = 2
    while true {
        let candidate = "\(baseTitle) \(suffix)"
        if !existingTitles.contains(candidate.lowercased()) {
            return candidate
        }
        suffix += 1
    }
}

public func moveNoteSectionUp(
    _ sections: [NoteSection],
    index: Int
) -> [NoteSection] {
    guard index > 0 && index < sections.count else {
        return sections
    }
    var copy = sections
    let item = copy.remove(at: index)
    copy.insert(item, at: index - 1)
    return copy
}

public func moveNoteSectionDown(
    _ sections: [NoteSection],
    index: Int
) -> [NoteSection] {
    guard !sections.isEmpty && index >= 0 && index < sections.count - 1 else {
        return sections
    }
    var copy = sections
    let item = copy.remove(at: index)
    copy.insert(item, at: index + 1)
    return copy
}
