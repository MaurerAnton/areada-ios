// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

public struct NoteStyledRange: Equatable, Hashable, Sendable, Codable {
    public var start: Int
    public var end: Int

    public init(start: Int, end: Int) {
        self.start = start
        self.end = end
    }
}

public struct NoteHistoryEntry: Equatable, Hashable, Sendable {
    public var text: String
    public var selectionStart: Int
    public var selectionEnd: Int
    public var timestampRanges: [NoteStyledRange]
    public var order: Int64

    public init(
        text: String,
        selectionStart: Int,
        selectionEnd: Int,
        timestampRanges: [NoteStyledRange],
        order: Int64
    ) {
        self.text = text
        self.selectionStart = selectionStart
        self.selectionEnd = selectionEnd
        self.timestampRanges = timestampRanges
        self.order = order
    }
}

public let NoteHistoryMaxDepth = 20
public let NoteHistoryMemoryLimitBytes = 512 * 1024
public let NoteHistorySnapshotMaxBytes = 128 * 1024
public let NoteUndoTypingCoalesceMs: Int64 = 1_200
public let NoteUndoCharacterBatch = 512
public let NoteAutosaveMinIntervalMs: Int64 = 1_200
public let NoteAutosaveDebounceMs: Int64 = 700
public let NoteAutosaveCharacterBatch = 256
public let NoteTimestampMaxPrefixLength = 48
public let NoteInlineStyleMaxChars = 50_000

public func estimateNoteHistoryBytes(text: String) -> Int {
    text.count * 2 + 64
}

public func noteHistoryBytes(_ history: [NoteHistoryEntry]) -> Int {
    history.reduce(0) { $0 + estimateNoteHistoryBytes(text: $1.text) }
}

public func trimNoteHistories(
    undoHistory: inout [NoteHistoryEntry],
    redoHistory: inout [NoteHistoryEntry]
) {
    while undoHistory.count > NoteHistoryMaxDepth {
        undoHistory.removeFirst()
    }
    while redoHistory.count > NoteHistoryMaxDepth {
        redoHistory.removeFirst()
    }
    while noteHistoryBytes(undoHistory) + noteHistoryBytes(redoHistory) > NoteHistoryMemoryLimitBytes {
        guard let oldestUndo = undoHistory.first else {
            if !redoHistory.isEmpty { redoHistory.removeFirst() }
            continue
        }
        guard let oldestRedo = redoHistory.first else {
            undoHistory.removeFirst()
            continue
        }
        if oldestUndo.order <= oldestRedo.order {
            undoHistory.removeFirst()
        } else {
            redoHistory.removeFirst()
        }
    }
}

public func normalizeNoteStyledRanges(
    _ ranges: [NoteStyledRange],
    textLength: Int
) -> [NoteStyledRange] {
    if textLength <= 0 || ranges.isEmpty { return [] }
    let cleaned = ranges.compactMap { range -> NoteStyledRange? in
        let start = min(max(range.start, 0), textLength)
        let end = min(max(range.end, start), textLength)
        return start < end ? NoteStyledRange(start: start, end: end) : nil
    }.sorted { lhs, rhs in
        if lhs.start != rhs.start { return lhs.start < rhs.start }
        return lhs.end < rhs.end
    }
    if cleaned.isEmpty { return [] }
    var merged: [NoteStyledRange] = []
    for range in cleaned {
        if let last = merged.last, range.start <= last.end {
            merged[merged.count - 1] = NoteStyledRange(start: last.start, end: max(last.end, range.end))
        } else {
            merged.append(range)
        }
    }
    return merged
}

public struct NoteTextEditDelta: Equatable, Sendable {
    public var oldStart: Int
    public var oldEnd: Int
    public var newEnd: Int

    public var insertedLength: Int { max(newEnd - oldStart, 0) }
    public var netDelta: Int { insertedLength - max(oldEnd - oldStart, 0) }
}

public func noteTextEditDelta(oldText: String, newText: String) -> NoteTextEditDelta {
    let oldChars = Array(oldText)
    let newChars = Array(newText)
    let maxPrefix = min(oldChars.count, newChars.count)
    var prefix = 0
    while prefix < maxPrefix && oldChars[prefix] == newChars[prefix] {
        prefix += 1
    }
    var oldSuffix = oldChars.count
    var newSuffix = newChars.count
    while oldSuffix > prefix && newSuffix > prefix && oldChars[oldSuffix - 1] == newChars[newSuffix - 1] {
        oldSuffix -= 1
        newSuffix -= 1
    }
    return NoteTextEditDelta(oldStart: prefix, oldEnd: oldSuffix, newEnd: newSuffix)
}

public func updateStyledRangeForEdit(
    _ range: NoteStyledRange,
    delta: NoteTextEditDelta,
    newTextLength: Int
) -> NoteStyledRange? {
    let start = max(range.start, 0)
    let end = max(range.end, start)
    if start >= end { return nil }

    let isInsertionOnly = delta.oldStart == delta.oldEnd
    let updated: NoteStyledRange
    if isInsertionOnly {
        if delta.oldStart <= start {
            updated = NoteStyledRange(start: start + delta.netDelta, end: end + delta.netDelta)
        } else if delta.oldStart >= end {
            updated = range
        } else {
            updated = NoteStyledRange(start: start, end: end + delta.insertedLength)
        }
    } else {
        if delta.oldEnd <= start {
            updated = NoteStyledRange(start: start + delta.netDelta, end: end + delta.netDelta)
        } else if delta.oldStart >= end {
            updated = range
        } else {
            let newStart = delta.oldStart <= start ? delta.oldStart : start
            let newEnd = delta.oldEnd >= end ? delta.newEnd : end + delta.netDelta
            updated = NoteStyledRange(start: newStart, end: newEnd)
        }
    }

    let safeStart = min(max(updated.start, 0), newTextLength)
    let safeEnd = min(max(updated.end, safeStart), newTextLength)
    return safeStart < safeEnd ? NoteStyledRange(start: safeStart, end: safeEnd) : nil
}

public func updateTimestampRangesAfterEdit(
    activeRanges: inout [NoteStyledRange],
    oldText: String,
    newText: String
) {
    if activeRanges.isEmpty || oldText == newText { return }
    let delta = noteTextEditDelta(oldText: oldText, newText: newText)
    let updated = activeRanges.compactMap { updateStyledRangeForEdit($0, delta: delta, newTextLength: newText.count) }
    activeRanges = normalizeNoteStyledRanges(updated, textLength: newText.count)
}

public func findRecognizableTimestampRanges(in text: String) -> [NoteStyledRange] {
    if !text.contains("|") || text.count < 20 { return [] }
    let chars = Array(text)
    var ranges: [NoteStyledRange] = []
    var lineStart = 0
    while lineStart <= chars.count {
        var lineEnd = lineStart
        while lineEnd < chars.count && chars[lineEnd] != "\n" {
            lineEnd += 1
        }
        if let len = recognizableTimestampPrefixLength(chars: chars, lineStart: lineStart, lineEnd: lineEnd), len > 0 {
            ranges.append(NoteStyledRange(start: lineStart, end: lineStart + len))
        }
        if lineEnd >= chars.count { break }
        lineStart = lineEnd + 1
    }
    return ranges
}

public func recognizableTimestampPrefixLength(
    chars: [Character],
    lineStart: Int,
    lineEnd: Int
) -> Int? {
    if lineEnd - lineStart < 20 { return nil }
    func hasDigit(_ offset: Int) -> Bool {
        let i = lineStart + offset
        return i < lineEnd && chars[i].isNumber
    }
    func hasChar(_ offset: Int, _ expected: Character) -> Bool {
        let i = lineStart + offset
        return i < lineEnd && chars[i] == expected
    }
    let dateLooksRight = hasDigit(0) && hasDigit(1) && hasDigit(2) && hasDigit(3)
        && hasChar(4, "-")
        && hasDigit(5) && hasDigit(6)
        && hasChar(7, "-")
        && hasDigit(8) && hasDigit(9)
    if !dateLooksRight { return nil }

    var cursor = lineStart + 10
    while cursor < lineEnd && chars[cursor].isWhitespace && chars[cursor] != "\n" { cursor += 1 }
    if cursor >= lineEnd || chars[cursor] != "|" { return nil }
    cursor += 1
    while cursor < lineEnd && chars[cursor].isWhitespace && chars[cursor] != "\n" { cursor += 1 }
    for _ in 0..<2 {
        if cursor >= lineEnd || !chars[cursor].isNumber { return nil }
        cursor += 1
    }
    if cursor >= lineEnd || chars[cursor] != ":" { return nil }
    cursor += 1
    for _ in 0..<2 {
        if cursor >= lineEnd || !chars[cursor].isNumber { return nil }
        cursor += 1
    }
    while cursor < lineEnd && chars[cursor].isWhitespace && chars[cursor] != "\n" { cursor += 1 }
    let endPeriod = min(cursor + 2, lineEnd)
    let period = String(chars[cursor..<endPeriod]).uppercased()
    if period != "AM" && period != "PM" { return nil }
    cursor += 2
    while cursor < lineEnd && chars[cursor].isWhitespace && chars[cursor] != "\n" { cursor += 1 }
    if cursor >= lineEnd || chars[cursor] != ":" { return nil }
    cursor += 1
    if cursor < lineEnd && chars[cursor] == " " { cursor += 1 }
    return min(cursor - lineStart, NoteTimestampMaxPrefixLength)
}

public func findTextMatches(text: String, query: String) -> [Range<Int>] {
    if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || text.isEmpty {
        return []
    }
    var matches: [Range<Int>] = []
    let nsText = text as NSString
    let nsQuery = query as NSString
    var searchLoc = 0
    while searchLoc + nsQuery.length <= nsText.length {
        let found = nsText.range(of: query, options: [.caseInsensitive], range: NSRange(location: searchLoc, length: nsText.length - searchLoc))
        if found.location == NSNotFound || found.length == 0 {
            break
        }
        matches.append(found.location..<(found.location + found.length))
        searchLoc = found.location + found.length
    }
    return matches
}

public func buildPdfExtractedHtml(
    text: String,
    paragraphs: [PdfStructuredParagraph]?,
    preferences: ReaderPreferences,
    palette: ReaderRenderPalette
) -> String {
    let fontSize = min(max(preferences.fontSizeSp, 14), 30)
    let lineSpacing = min(max(preferences.lineSpacing, 1.2), 2.4)
    var body = ""
    if let paragraphs, !paragraphs.isEmpty {
        for para in paragraphs {
            let content = escapePdfHtml(para.text).replacingOccurrences(of: "\n", with: "<br/>")
            let inner = content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "&nbsp;" : content
            if para.isHeading {
                body += "<h2>\(inner)</h2>"
            } else {
                body += "<p>\(inner)</p>"
            }
        }
    } else {
        for part in text.components(separatedBy: "\n\n") where !part.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            body += "<p>\(escapePdfHtml(part).replacingOccurrences(of: "\n", with: "<br/>"))</p>"
        }
        if body.isEmpty {
            body = "<p>\(escapePdfHtml(text).replacingOccurrences(of: "\n", with: "<br/>"))</p>"
        }
    }

    return """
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
    a, a:link, a:visited {
      color: \(palette.accentHex);
      text-decoration: none !important;
      text-decoration-line: none !important;
      border-bottom: 0 !important;
    }
    </style>
    </head>
    <body>\(body)</body>
    </html>
    """
}

private func escapePdfHtml(_ raw: String) -> String {
    raw.replacingOccurrences(of: "&", with: "&amp;")
        .replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: ">", with: "&gt;")
        .replacingOccurrences(of: "\"", with: "&quot;")
}

public func formatBookInfoDateTime(_ timestampMs: Int64, fallback: String = "") -> String {
    guard timestampMs > 0 else { return fallback }
    let date = Date(timeIntervalSince1970: Double(timestampMs) / 1000.0)
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd HH:mm"
    return formatter.string(from: date)
}

public func formatNoteTimestamp(date: Date = Date()) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd | hh:mm a :"
    return formatter.string(from: date)
}

public func readableErrorDisplayMessage(
    _ error: Error,
    fallback: String
) -> String {
    if let localized = error as? LocalizedError, let desc = localized.errorDescription, !desc.isEmpty {
        return desc
    }
    let message = (error as NSError).localizedDescription
    if message.localizedCaseInsensitiveContains("Invalid or unsupported EPUB") {
        return "Invalid or unsupported EPUB file."
    }
    if message.localizedCaseInsensitiveContains("readable chapters") {
        return "This EPUB does not contain readable chapters."
    }
    if message.isEmpty {
        return fallback
    }
    return message
}
