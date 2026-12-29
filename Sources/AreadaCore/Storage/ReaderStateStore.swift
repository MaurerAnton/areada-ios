// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

public final class ReaderStateStore: @unchecked Sendable {
    public static let shared = ReaderStateStore()

    private static let preferencesName = "areada_reader"

    private static let keyReaderPreferences = "reader_preferences"
    private static let keyReadingProgress = "reading_progress"
    private static let keyLibraryRoots = "library_roots"
    private static let keyLibrarySortMode = "library_sort_mode"
    private static let keyLibraryFileFilter = "library_file_filter"
    private static let keyHomeTab = "home_tab"
    private static let keyPinnedLibraryItems = "pinned_library_items"
    private static let keyLibraryAddedAt = "library_added_at"
    private static let keyBookmarks = "bookmarks"
    private static let keyBookStatuses = "book_statuses"
    private static let keyNoteDocumentIds = "note_document_ids"
    private static let keyBookNoteLinks = "book_note_links"
    private static let keyNoteLastSections = "note_last_sections"
    private static let keyRecents = "recent_documents"

    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(userDefaults: UserDefaults? = nil) {
        self.defaults = userDefaults ?? UserDefaults(suiteName: Self.preferencesName) ?? .standard
    }

    public static func makeEphemeralStore(identifier: String = UUID().uuidString) -> ReaderStateStore {
        let suite = "areada_reader_\(identifier)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        return ReaderStateStore(userDefaults: defaults)
    }

    public func clearAll() {
        lock.lock()
        defer { lock.unlock() }
        let keys = [
            Self.keyReaderPreferences, Self.keyReadingProgress, Self.keyLibraryRoots,
            Self.keyLibrarySortMode, Self.keyLibraryFileFilter, Self.keyHomeTab,
            Self.keyPinnedLibraryItems, Self.keyLibraryAddedAt, Self.keyBookmarks,
            Self.keyBookStatuses, Self.keyNoteDocumentIds, Self.keyBookNoteLinks,
            Self.keyNoteLastSections, Self.keyRecents
        ]
        for key in keys {
            defaults.removeObject(forKey: key)
        }
    }

    // MARK: - Reader Preferences

    public func loadPreferences() -> ReaderPreferences {
        lock.lock()
        let payload = defaults.string(forKey: Self.keyReaderPreferences)
        lock.unlock()

        guard let payload, let data = payload.data(using: .utf8) else {
            return ReaderPreferences()
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return ReaderPreferences()
        }
        let fallback = ReaderPreferences()

        let themeMode = (json["themeMode"] as? String).flatMap(ReaderThemeMode.init(rawValue:)) ?? fallback.themeMode
        let fontChoice = (json["fontChoice"] as? String).flatMap(ReaderFontChoice.init(rawValue:)) ?? fallback.fontChoice
        let languageMode = readerLanguageModeFromName(json["languageMode"] as? String)
        let orientationMode = readerOrientationModeFromName(json["orientationMode"] as? String)
        let navigationMode = readerNavigationModeFromName(json["navigationMode"] as? String)
        let fontSize = (json["fontSizeSp"] as? NSNumber)?.intValue ?? fallback.fontSizeSp
        let lineSpacing = Float((json["lineSpacing"] as? NSNumber)?.doubleValue ?? Double(fallback.lineSpacing))
        let keepScreenOn = (json["keepScreenOn"] as? Bool) ?? fallback.keepScreenOn
        let volumeButtons = (json["volumeButtonsTurnPages"] as? Bool) ?? fallback.volumeButtonsTurnPages
        let invertVolume = (json["invertVolumeButtons"] as? Bool) ?? fallback.invertVolumeButtons
        let legacyRulerStrength = (json["readingRulerStrength"] as? NSNumber)?.doubleValue ?? 0.0
        let readingRuler = (json["readingRuler"] as? Bool) ?? (legacyRulerStrength > 0.0)
        let rulerPosition = Float(
            (json["readingRulerPosition"] as? NSNumber)?.doubleValue
                ?? (json["readingRulerStrength"] as? NSNumber)?.doubleValue
                ?? Double(ReaderRulerPositionDefault)
        )
        let showGuideIcon = (json["showGuideIcon"] as? Bool) ?? fallback.showGuideIcon
        let openPrevAtEnd = (json["openPreviousChapterAtEnd"] as? Bool) ?? fallback.openPreviousChapterAtEnd
        let vibrate = (json["vibrateOnPageTurn"] as? Bool) ?? fallback.vibrateOnPageTurn
        let invertScrolling = (json["invertScrolling"] as? Bool) ?? fallback.invertScrolling
        let buttonLayout = readerButtonLayoutFromName(json["buttonLayout"] as? String)

        return sanitizeReaderPreferences(
            ReaderPreferences(
                themeMode: themeMode,
                fontChoice: fontChoice,
                languageMode: languageMode,
                orientationMode: orientationMode,
                navigationMode: navigationMode,
                fontSizeSp: fontSize,
                lineSpacing: lineSpacing,
                keepScreenOn: keepScreenOn,
                volumeButtonsTurnPages: volumeButtons,
                invertVolumeButtons: invertVolume,
                readingRuler: readingRuler,
                readingRulerPosition: rulerPosition,
                showGuideIcon: showGuideIcon,
                openPreviousChapterAtEnd: openPrevAtEnd,
                vibrateOnPageTurn: vibrate,
                invertScrolling: invertScrolling,
                buttonLayout: buttonLayout
            )
        )
    }

    public func savePreferences(_ preferences: ReaderPreferences) {
        let payload: [String: Any] = [
            "themeMode": preferences.themeMode.rawValue,
            "fontChoice": preferences.fontChoice.rawValue,
            "languageMode": preferences.languageMode.rawValue,
            "orientationMode": preferences.orientationMode.rawValue,
            "navigationMode": preferences.navigationMode.rawValue,
            "fontSizeSp": preferences.fontSizeSp,
            "lineSpacing": Double(preferences.lineSpacing),
            "keepScreenOn": preferences.keepScreenOn,
            "volumeButtonsTurnPages": preferences.volumeButtonsTurnPages,
            "invertVolumeButtons": preferences.invertVolumeButtons,
            "readingRuler": preferences.readingRuler,
            "readingRulerPosition": Double(preferences.readingRulerPosition),
            "showGuideIcon": preferences.showGuideIcon,
            "openPreviousChapterAtEnd": preferences.openPreviousChapterAtEnd,
            "vibrateOnPageTurn": preferences.vibrateOnPageTurn,
            "invertScrolling": preferences.invertScrolling,
            "buttonLayout": preferences.buttonLayout.rawValue
        ]
        writeJSONObject(payload, key: Self.keyReaderPreferences)
    }

    // MARK: - Book Statuses

    public func loadBookStatuses() -> [String: BookStatus] {
        guard let dict = readJSONObject(key: Self.keyBookStatuses) else { return [:] }
        var result: [String: BookStatus] = [:]
        for (uri, value) in dict {
            guard !uri.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let raw = value as? String,
                  let status = bookStatusFromName(raw) else { continue }
            result[uri] = status
        }
        return result
    }

    public func saveBookStatuses(_ statusesByUri: [String: BookStatus]) {
        var payload: [String: Any] = [:]
        for key in statusesByUri.keys.sorted() {
            guard !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let status = statusesByUri[key] else { continue }
            payload[key] = status.rawValue
        }
        writeJSONObject(payload, key: Self.keyBookStatuses)
    }

    // MARK: - Note Document IDs

    public func loadNoteDocumentIds() -> Set<String> {
        guard let arr = readJSONArray(key: Self.keyNoteDocumentIds) else { return [] }
        return Set(arr.compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
    }

    public func saveNoteDocumentIds(_ ids: Set<String>) {
        let payload = ids.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .sorted()
        writeJSONObject(payload, key: Self.keyNoteDocumentIds)
    }

    // MARK: - Book Note Links

    public func loadBookNoteLinks() -> [String: BookNoteLink] {
        guard let dict = readJSONObject(key: Self.keyBookNoteLinks) else { return [:] }
        var result: [String: BookNoteLink] = [:]
        for (bookUri, value) in dict {
            guard !bookUri.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let linkDict = value as? [String: Any],
                  let noteUri = linkDict["noteUri"] as? String,
                  !noteUri.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                continue
            }
            let rawTitle = (linkDict["noteTitle"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = (rawTitle?.isEmpty == false) ? rawTitle! : "Book Note"
            result[bookUri] = BookNoteLink(bookUriString: bookUri, noteUriString: noteUri, noteTitle: title)
        }
        return result
    }

    public func saveBookNoteLinks(_ linksByBookUri: [String: BookNoteLink]) {
        var payload: [String: Any] = [:]
        for key in linksByBookUri.keys.sorted() {
            guard !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let link = linksByBookUri[key],
                  !link.noteUriString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                continue
            }
            payload[key] = [
                "noteUri": link.noteUriString,
                "noteTitle": link.noteTitle
            ]
        }
        writeJSONObject(payload, key: Self.keyBookNoteLinks)
    }

    // MARK: - Last Note Sections

    public func loadLastNoteSections() -> [String: String] {
        guard let dict = readJSONObject(key: Self.keyNoteLastSections) else { return [:] }
        var result: [String: String] = [:]
        for (noteUri, value) in dict {
            guard !noteUri.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let title = value as? String,
                  !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                continue
            }
            result[noteUri] = title
        }
        return result
    }

    public func saveLastNoteSections(_ lastSectionsByNoteUri: [String: String]) {
        var payload: [String: Any] = [:]
        for key in lastSectionsByNoteUri.keys.sorted() {
            guard !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let title = lastSectionsByNoteUri[key],
                  !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                continue
            }
            payload[key] = title
        }
        writeJSONObject(payload, key: Self.keyNoteLastSections)
    }

    // MARK: - Reading Progress

    public func loadProgress() -> [String: ReadingProgress] {
        guard let items = readJSONArray(key: Self.keyReadingProgress) else { return [:] }
        var result: [String: ReadingProgress] = [:]
        for case let item as [String: Any] in items {
            guard let uriString = item["uri"] as? String,
                  !uriString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let typeRaw = item["type"] as? String,
                  let type = DocumentType(rawValue: typeRaw) else {
                continue
            }
            let epubChapterIndex = max((item["epubChapterIndex"] as? NSNumber)?.intValue ?? 0, 0)
            let epubChapterCount = max((item["epubChapterCount"] as? NSNumber)?.intValue ?? 0, 0)
            let epubScrollFraction = min(max(Float((item["epubScrollFraction"] as? NSNumber)?.doubleValue ?? 0.0), 0), 1)
            let pdfPageIndex = max((item["pdfPageIndex"] as? NSNumber)?.intValue ?? 0, 0)
            let pdfPageCount = max((item["pdfPageCount"] as? NSNumber)?.intValue ?? 0, 0)
            let pdfZoomScale = min(max(Float((item["pdfZoomScale"] as? NSNumber)?.doubleValue ?? 1.0), 1), 5)
            let pdfExtractedEnabled = (item["pdfExtractedTextEnabled"] as? Bool) ?? false
            let pdfExtractedPageIndex = max((item["pdfExtractedTextPageIndex"] as? NSNumber)?.intValue ?? 0, 0)
            let pdfExtractedScrollMode = (item["pdfExtractedTextScrollMode"] as? Bool) ?? false
            let pdfExtractedSectionIndex = max((item["pdfExtractedTextSectionIndex"] as? NSNumber)?.intValue ?? 0, 0)
            let pdfExtractedSectionCount = max((item["pdfExtractedTextSectionCount"] as? NSNumber)?.intValue ?? 0, 0)
            let pdfExtractedScrollFraction = min(max(Float((item["pdfExtractedTextScrollFraction"] as? NSNumber)?.doubleValue ?? 0.0), 0), 1)
            let txtScrollFraction = min(max(Float((item["txtScrollFraction"] as? NSNumber)?.doubleValue ?? 0.0), 0), 1)
            let updatedAt = (item["updatedAt"] as? NSNumber)?.int64Value ?? 0

            result[uriString] = ReadingProgress(
                uriString: uriString,
                type: type,
                epubChapterIndex: epubChapterIndex,
                epubChapterCount: epubChapterCount,
                epubScrollFraction: epubScrollFraction,
                pdfPageIndex: pdfPageIndex,
                pdfPageCount: pdfPageCount,
                pdfZoomScale: pdfZoomScale,
                pdfExtractedTextEnabled: pdfExtractedEnabled,
                pdfExtractedTextPageIndex: pdfExtractedPageIndex,
                pdfExtractedTextScrollMode: pdfExtractedScrollMode,
                pdfExtractedTextSectionIndex: pdfExtractedSectionIndex,
                pdfExtractedTextSectionCount: pdfExtractedSectionCount,
                pdfExtractedTextScrollFraction: pdfExtractedScrollFraction,
                txtScrollFraction: txtScrollFraction,
                updatedAt: updatedAt
            )
        }
        return result
    }

    public func saveProgress(_ progressByUri: [String: ReadingProgress]) {
        let sorted = progressByUri.values.sorted {
            if $0.updatedAt != $1.updatedAt { return $0.updatedAt > $1.updatedAt }
            return $0.uriString < $1.uriString
        }
        let payload: [[String: Any]] = sorted.map { p in
            [
                "uri": p.uriString,
                "type": p.type.rawValue,
                "epubChapterIndex": p.epubChapterIndex,
                "epubChapterCount": p.epubChapterCount,
                "epubScrollFraction": Double(p.epubScrollFraction),
                "pdfPageIndex": p.pdfPageIndex,
                "pdfPageCount": p.pdfPageCount,
                "pdfZoomScale": Double(p.pdfZoomScale),
                "pdfExtractedTextEnabled": p.pdfExtractedTextEnabled,
                "pdfExtractedTextPageIndex": p.pdfExtractedTextPageIndex,
                "pdfExtractedTextScrollMode": p.pdfExtractedTextScrollMode,
                "pdfExtractedTextSectionIndex": p.pdfExtractedTextSectionIndex,
                "pdfExtractedTextSectionCount": p.pdfExtractedTextSectionCount,
                "pdfExtractedTextScrollFraction": Double(p.pdfExtractedTextScrollFraction),
                "txtScrollFraction": Double(p.txtScrollFraction),
                "updatedAt": NSNumber(value: p.updatedAt)
            ]
        }
        writeJSONObject(payload, key: Self.keyReadingProgress)
    }

    // MARK: - Library Roots, Sort, Filter, Home Tab, Pins, AddedAt

    public func loadLibraryRoots() -> [LibraryRoot] {
        guard let items = readJSONArray(key: Self.keyLibraryRoots) else { return [] }
        var roots: [LibraryRoot] = []
        for case let item as [String: Any] in items {
            guard let treeUri = item["treeUri"] as? String,
                  let name = item["name"] as? String,
                  !treeUri.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                continue
            }
            roots.append(LibraryRoot(treeUriString: treeUri, name: name))
        }
        return roots
    }

    public func saveLibraryRoots(_ roots: [LibraryRoot]) {
        let payload: [[String: Any]] = roots.map { root in
            ["treeUri": root.treeUriString, "name": root.name]
        }
        writeJSONObject(payload, key: Self.keyLibraryRoots)
    }

    public func loadLibrarySortMode() -> LibrarySortMode {
        lock.lock()
        let saved = defaults.string(forKey: Self.keyLibrarySortMode)
        lock.unlock()
        return saved.flatMap(LibrarySortMode.init(rawValue:)) ?? .nameAsc
    }

    public func saveLibrarySortMode(_ sortMode: LibrarySortMode) {
        lock.lock()
        defaults.set(sortMode.rawValue, forKey: Self.keyLibrarySortMode)
        lock.unlock()
    }

    public func loadLibraryFileFilter() -> LibraryFileFilter {
        lock.lock()
        let saved = defaults.string(forKey: Self.keyLibraryFileFilter)
        lock.unlock()
        return saved.flatMap(LibraryFileFilter.init(rawValue:)) ?? .all
    }

    public func saveLibraryFileFilter(_ filter: LibraryFileFilter) {
        lock.lock()
        defaults.set(filter.rawValue, forKey: Self.keyLibraryFileFilter)
        lock.unlock()
    }

    public func loadHomeTabName() -> String {
        lock.lock()
        let saved = defaults.string(forKey: Self.keyHomeTab)
        lock.unlock()
        guard let saved, !saved.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "Collection"
        }
        return saved
    }

    public func saveHomeTabName(_ tabName: String) {
        lock.lock()
        defaults.set(tabName, forKey: Self.keyHomeTab)
        lock.unlock()
    }

    public func loadPinnedLibraryItemIds() -> Set<String> {
        guard let arr = readJSONArray(key: Self.keyPinnedLibraryItems) else { return [] }
        return Set(arr.compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
    }

    public func savePinnedLibraryItemIds(_ itemIds: Set<String>) {
        let payload = itemIds.sorted()
        writeJSONObject(payload, key: Self.keyPinnedLibraryItems)
    }

    public func loadLibraryAddedAt() -> [String: Int64] {
        guard let dict = readJSONObject(key: Self.keyLibraryAddedAt) else { return [:] }
        var result: [String: Int64] = [:]
        for (id, value) in dict {
            guard !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let ts = (value as? NSNumber)?.int64Value, ts > 0 else {
                continue
            }
            result[id] = ts
        }
        return result
    }

    public func saveLibraryAddedAt(_ addedAtById: [String: Int64]) {
        var payload: [String: Any] = [:]
        for (id, ts) in addedAtById {
            guard !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, ts > 0 else { continue }
            payload[id] = NSNumber(value: ts)
        }
        writeJSONObject(payload, key: Self.keyLibraryAddedAt)
    }

    // MARK: - Bookmarks

    public func loadBookmarks() -> [ReadingBookmark] {
        guard let items = readJSONArray(key: Self.keyBookmarks) else { return [] }
        var result: [ReadingBookmark] = []
        for case let item as [String: Any] in items {
            guard let id = item["id"] as? String, !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let uri = item["uri"] as? String, !uri.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let title = item["title"] as? String, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let typeRaw = item["type"] as? String,
                  let type = DocumentType(rawValue: typeRaw) else {
                continue
            }
            let rawPositionLabel = (item["positionLabel"] as? String) ?? ""
            let positionLabel = rawPositionLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? type.rawValue
                : rawPositionLabel
            let createdAt = (item["createdAt"] as? NSNumber)?.int64Value ?? 0
            let updatedAt = (item["updatedAt"] as? NSNumber)?.int64Value ?? createdAt
            result.append(
                ReadingBookmark(
                    id: id,
                    uriString: uri,
                    title: title,
                    type: type,
                    positionLabel: positionLabel,
                    customName: item["customName"] as? String,
                    epubChapterIndex: max((item["epubChapterIndex"] as? NSNumber)?.intValue ?? 0, 0),
                    epubChapterCount: max((item["epubChapterCount"] as? NSNumber)?.intValue ?? 0, 0),
                    epubChapterTitle: (item["epubChapterTitle"] as? String) ?? "",
                    epubScrollFraction: min(max(Float((item["epubScrollFraction"] as? NSNumber)?.doubleValue ?? 0.0), 0), 1),
                    pdfPageIndex: max((item["pdfPageIndex"] as? NSNumber)?.intValue ?? 0, 0),
                    pdfPageCount: max((item["pdfPageCount"] as? NSNumber)?.intValue ?? 0, 0),
                    pdfExtractedTextSectionIndex: max((item["pdfExtractedTextSectionIndex"] as? NSNumber)?.intValue ?? 0, 0),
                    pdfExtractedTextSectionCount: max((item["pdfExtractedTextSectionCount"] as? NSNumber)?.intValue ?? 0, 0),
                    pdfExtractedTextScrollFraction: min(max(Float((item["pdfExtractedTextScrollFraction"] as? NSNumber)?.doubleValue ?? 0.0), 0), 1),
                    txtScrollFraction: min(max(Float((item["txtScrollFraction"] as? NSNumber)?.doubleValue ?? 0.0), 0), 1),
                    createdAt: createdAt,
                    updatedAt: updatedAt
                )
            )
        }
        return result
    }

    public func saveBookmarks(_ bookmarks: [ReadingBookmark]) {
        let payload: [[String: Any]] = bookmarks.map { bookmark in
            var dict: [String: Any] = [
                "id": bookmark.id,
                "uri": bookmark.uriString,
                "title": bookmark.title,
                "type": bookmark.type.rawValue,
                "positionLabel": bookmark.positionLabel,
                "epubChapterIndex": bookmark.epubChapterIndex,
                "epubChapterCount": bookmark.epubChapterCount,
                "epubChapterTitle": bookmark.epubChapterTitle,
                "epubScrollFraction": Double(bookmark.epubScrollFraction),
                "pdfPageIndex": bookmark.pdfPageIndex,
                "pdfPageCount": bookmark.pdfPageCount,
                "pdfExtractedTextSectionIndex": bookmark.pdfExtractedTextSectionIndex,
                "pdfExtractedTextSectionCount": bookmark.pdfExtractedTextSectionCount,
                "pdfExtractedTextScrollFraction": Double(bookmark.pdfExtractedTextScrollFraction),
                "txtScrollFraction": Double(bookmark.txtScrollFraction),
                "createdAt": NSNumber(value: bookmark.createdAt),
                "updatedAt": NSNumber(value: bookmark.updatedAt)
            ]
            if let customName = bookmark.customName {
                dict["customName"] = customName
            }
            return dict
        }
        writeJSONObject(payload, key: Self.keyBookmarks)
    }

    // MARK: - Recents

    public func loadRecents() -> [RecentDocument] {
        guard let items = readJSONArray(key: Self.keyRecents) else { return [] }
        var docs: [RecentDocument] = []
        for case let item as [String: Any] in items {
            guard let typeRaw = item["type"] as? String,
                  let type = DocumentType(rawValue: typeRaw) else {
                continue
            }
            let uri = (item["uri"] as? String) ?? ""
            let title = (item["title"] as? String) ?? ""
            let lastOpenedAt = (item["lastOpenedAt"] as? NSNumber)?.int64Value ?? 0
            docs.append(
                RecentDocument(
                    uriString: uri,
                    title: title,
                    type: type,
                    lastOpenedAt: lastOpenedAt
                )
            )
        }
        return docs
    }

    public func saveRecents(_ recents: [RecentDocument]) {
        let payload: [[String: Any]] = recents.map { recent in
            [
                "uri": recent.uriString,
                "title": recent.title,
                "type": recent.type.rawValue,
                "lastOpenedAt": NSNumber(value: recent.lastOpenedAt)
            ]
        }
        writeJSONObject(payload, key: Self.keyRecents)
    }

    // MARK: - JSON Helpers

    private func readJSONObject(key: String) -> [String: Any]? {
        lock.lock()
        let payload = defaults.string(forKey: key)
        lock.unlock()
        guard let payload, let data = payload.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private func readJSONArray(key: String) -> [Any]? {
        lock.lock()
        let payload = defaults.string(forKey: key)
        lock.unlock()
        guard let payload, let data = payload.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [Any]
    }

    private func writeJSONObject(_ object: Any, key: String) {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: []),
              let string = String(data: data, encoding: .utf8) else {
            return
        }
        lock.lock()
        defaults.set(string, forKey: key)
        lock.unlock()
    }
}
