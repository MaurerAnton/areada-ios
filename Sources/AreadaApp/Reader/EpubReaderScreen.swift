// SPDX-License-Identifier: AGPL-3.0-only
import SwiftUI
import UIKit
import AreadaCore

public struct EpubRenderCacheKey: Equatable, Hashable, Sendable {
    public let chapterIndex: Int
    public let themeMode: ReaderThemeMode
    public let fontChoice: ReaderFontChoice
    public let fontSizeSp: Int
    public let lineSpacingBucket: Int
    public let scrollToEnd: Bool

    public init(
        chapterIndex: Int,
        themeMode: ReaderThemeMode,
        fontChoice: ReaderFontChoice,
        fontSizeSp: Int,
        lineSpacingBucket: Int,
        scrollToEnd: Bool
    ) {
        self.chapterIndex = chapterIndex
        self.themeMode = themeMode
        self.fontChoice = fontChoice
        self.fontSizeSp = fontSizeSp
        self.lineSpacingBucket = lineSpacingBucket
        self.scrollToEnd = scrollToEnd
    }
}

public func trimEpubRenderCache(
    _ cache: inout [EpubRenderCacheKey: RenderedChapter],
    centerKey: EpubRenderCacheKey
) {
    let keepRange = (centerKey.chapterIndex - 1)...(centerKey.chapterIndex + 1)
    let keysToRemove = cache.keys.filter { key in
        !(key.themeMode == centerKey.themeMode
            && key.fontChoice == centerKey.fontChoice
            && key.fontSizeSp == centerKey.fontSizeSp
            && key.lineSpacingBucket == centerKey.lineSpacingBucket
            && keepRange.contains(key.chapterIndex))
    }
    for key in keysToRemove {
        cache.removeValue(forKey: key)
    }
}

public struct EpubReaderScreen: View {
    @Environment(\.areadaColors) private var colors
    public let screen: ReaderScreen
    public let document: ReaderDocument
    public let book: EpubBook
    public let preferences: ReaderPreferences
    public let bookmarks: [ReadingBookmark]
    public let onBack: () -> Void
    public let onPreferencesChange: (ReaderPreferences) -> Void
    public let onOpenBookNote: () -> Void
    public let onToggleBookmark: (Int, Int, Float, String) -> Void
    public let onSaveProgress: (Int, Int, Float) -> Void

    @State private var chapterIndex: Int
    @State private var scrollFraction: Float
    @State private var sectionScrollable: Bool = false
    @State private var showSettings = false
    @State private var showToc = false
    @State private var showGoToChapter = false
    @State private var showChapterSearch = false
    @State private var chapterSearchQuery = ""
    @State private var chapterSearchCurrent = 0
    @State private var chapterSearchCount = 0
    @State private var chapterSearchRequest = 0
    @State private var chapterSearchBackwards = false
    @State private var immersiveControlsVisible = false
    @State private var noteText: String? = nil
    @State private var pendingExternalLink: String? = nil
    @State private var renderedChapter: RenderedChapter? = nil
    @State private var chapterError: String? = nil
    @State private var renderCache: [EpubRenderCacheKey: RenderedChapter] = [:]
    @State private var scrollRequestId = 0
    @State private var sectionScrollRequest: EpubScrollRequest? = nil
    @State private var ignoreScrollCallbacksUntil: TimeInterval = 0
    @State private var scrollEventCounter = 0
    @State private var scrollEventPixels = 0

    public init(
        document: ReaderDocument,
        book: EpubBook,
        initialChapterIndex: Int,
        initialScrollFraction: Float,
        preferences: ReaderPreferences,
        bookmarks: [ReadingBookmark],
        onBack: @escaping () -> Void,
        onPreferencesChange: @escaping (ReaderPreferences) -> Void,
        onOpenBookNote: @escaping () -> Void,
        onToggleBookmark: @escaping (Int, Int, Float, String) -> Void,
        onSaveProgress: @escaping (Int, Int, Float) -> Void
    ) {
        self.screen = .epub(
            document: document,
            book: book,
            initialChapterIndex: initialChapterIndex,
            initialScrollFraction: initialScrollFraction
        )
        self.document = document
        self.book = book
        self.preferences = preferences
        self.bookmarks = bookmarks
        self.onBack = onBack
        self.onPreferencesChange = onPreferencesChange
        self.onOpenBookNote = onOpenBookNote
        self.onToggleBookmark = onToggleBookmark
        self.onSaveProgress = onSaveProgress

        let clampedIdx = min(max(initialChapterIndex, 0), max(book.chapters.count - 1, 0))
        _chapterIndex = State(initialValue: clampedIdx)
        _scrollFraction = State(initialValue: min(max(initialScrollFraction, 0), 1))
    }

    private var showReaderChrome: Bool {
        immersiveControlsVisible
    }

    private var currentBookmarkId: String {
        epubBookmarkId(uriString: document.uriString, chapterIndex: chapterIndex, scrollFraction: scrollFraction)
    }

    private var currentBookmarked: Bool {
        bookmarks.contains { $0.id == currentBookmarkId }
    }

    private var sectionLabel: String {
        "Section \(chapterIndex + 1) / \(max(book.chapters.count, 1))"
    }

    private var topSubtitle: String {
        if let rt = renderedChapter?.title, !rt.isEmpty {
            return rt
        }
        if chapterIndex >= 0 && chapterIndex < book.chapters.count {
            let t = book.chapters[chapterIndex].title
            if !t.isEmpty { return t }
        }
        return sectionLabel
    }

    private var tocEntries: [ReaderTocEntry] {
        book.chapters.enumerated().map { idx, ch in
            ReaderTocEntry(
                index: idx,
                label: ch.title.isEmpty ? "Section \(idx + 1)" : ch.title
            )
        }
    }

    private var renderCacheKey: EpubRenderCacheKey {
        EpubRenderCacheKey(
            chapterIndex: chapterIndex,
            themeMode: preferences.themeMode,
            fontChoice: preferences.fontChoice,
            fontSizeSp: preferences.fontSizeSp,
            lineSpacingBucket: Int((preferences.lineSpacing * 100).rounded()),
            scrollToEnd: preferences.openPreviousChapterAtEnd
        )
    }

    private var overallProgressPercent: Float {
        let total = Float(max(book.chapters.count, 1))
        let add: Float
        if chapterIndex >= book.chapters.count - 1 && !sectionScrollable {
            add = 1
        } else {
            add = min(max(scrollFraction, 0), 1)
        }
        return min(max((Float(chapterIndex) + add) / total, 0), 1)
    }

    public var body: some View {
        ZStack {
            colors.background.ignoresSafeArea()

            if let error = chapterError {
                readerMessage(error, onRetry: {
                    renderCache.removeValue(forKey: renderCacheKey)
                    chapterError = nil
                    renderCurrentChapter()
                })
            } else if let rendered = renderedChapter {
                ReaderWebView(
                    chapter: rendered,
                    currentChapterFileUrl: book.chapters.indices.contains(chapterIndex) ? book.chapters[chapterIndex].fileURL.absoluteString : "",
                    navigationMode: preferences.navigationMode,
                    initialScrollFraction: scrollFraction,
                    scrollRequest: sectionScrollRequest,
                    scrollEventId: scrollEventCounter,
                    scrollEventPixels: scrollEventPixels,
                    searchQuery: chapterSearchQuery,
                    searchRequest: chapterSearchRequest,
                    searchBackwards: chapterSearchBackwards,
                    backgroundColorHex: preferences.themeMode.renderPalette().backgroundHex,
                    onScrollProgressChange: { progress in
                        let now = Date().timeIntervalSince1970
                        if now >= ignoreScrollCallbacksUntil {
                            scrollFraction = progress
                        }
                    },
                    onScrollabilityChange: { canScroll in
                        sectionScrollable = canScroll
                    },
                    onReaderTap: {
                        immersiveControlsVisible.toggle()
                    },
                    onSwipePrevious: goToPreviousChapter,
                    onSwipeNext: goToNextChapter,
                    onOpenLocalHref: openLocalChapterLink,
                    onOpenExternalLink: { url in
                        pendingExternalLink = url
                    },
                    onNoteOpen: { note in
                        noteText = note
                    },
                    onSearchResult: { current, count in
                        chapterSearchCurrent = current
                        chapterSearchCount = count
                    }
                )
                .ignoresSafeArea()
            } else {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Rendering section")
                        .font(.subheadline)
                        .foregroundColor(colors.onSurfaceVariant)
                }
            }

            if renderedChapter != nil {
                HStack {
                    Spacer()
                    EpubSectionScrollThumb(
                        progressFraction: scrollFraction,
                        thumbColor: Color(hex: preferences.themeMode.renderPalette().onSurfaceVariantHex)
                    )
                    .frame(width: 18)
                    .padding(.top, showReaderChrome ? 86 : 18)
                    .padding(.bottom, showReaderChrome ? 118 : 18)
                    .padding(.trailing, 4)
                }
                .allowsHitTesting(false)
            }

            if showReaderChrome {
                VStack {
                    ReaderTopBar(
                        title: document.title,
                        subtitle: topSubtitle,
                        onBack: onBack,
                        onSettings: { showSettings = true },
                        onSearch: { showChapterSearch.toggle() },
                        onTableOfContents: { showToc.toggle() },
                        onBookmarkToggle: {
                            let title = renderedChapter?.title ?? (book.chapters.indices.contains(chapterIndex) ? book.chapters[chapterIndex].title : "")
                            onToggleBookmark(chapterIndex, book.chapters.count, scrollFraction, title)
                        },
                        isBookmarked: currentBookmarked
                    )
                    Spacer()
                    ReaderFooter(
                        leftLabel: "Prev",
                        rightLabel: "Next",
                        centerLabel: sectionLabel,
                        leftEnabled: chapterIndex > 0,
                        rightEnabled: chapterIndex < book.chapters.count - 1,
                        onLeft: goToPreviousChapter,
                        onCenter: { showGoToChapter = true },
                        onRight: goToNextChapter,
                        progressFraction: scrollFraction,
                        progressPercentFraction: overallProgressPercent,
                        onProgressScrubbed: scrubCurrentSection
                    )
                }
                .zIndex(3)
            }

            if showReaderChrome && showToc {
                ReaderTocOverlay(
                    title: "Table of contents",
                    entries: tocEntries,
                    currentIndex: chapterIndex,
                    onDismiss: { showToc = false },
                    onSelect: { nextIndex in
                        switchToChapter(nextIndex)
                        showToc = false
                    }
                )
                .zIndex(4)
            }

            if showReaderChrome && showChapterSearch {
                VStack {
                    ReaderChapterSearchOverlay(
                        query: chapterSearchQuery,
                        current: chapterSearchCurrent,
                        count: chapterSearchCount,
                        onQueryChange: { query in
                            chapterSearchQuery = String(query.prefix(80))
                            chapterSearchCurrent = 0
                            chapterSearchCount = 0
                        },
                        onPrevious: {
                            chapterSearchBackwards = true
                            chapterSearchRequest += 1
                        },
                        onNext: {
                            chapterSearchBackwards = false
                            chapterSearchRequest += 1
                        },
                        onDismiss: {
                            showChapterSearch = false
                            chapterSearchQuery = ""
                        }
                    )
                    Spacer()
                }
                .zIndex(5)
            }

            if !showReaderChrome && preferences.navigationMode == .buttons {
                VStack {
                    Spacer()
                    DirectionalButtons(
                        onPageNext: goToNextChapter,
                        onPagePrevious: goToPreviousChapter,
                        onScrollChange: { delta in
                            scrollEventPixels = Int((delta * 1000).rounded())
                            scrollEventCounter += 1
                        },
                        invertScrolling: preferences.invertScrolling,
                        buttonLayout: preferences.buttonLayout
                    )
                }
                .zIndex(6)
            }

            if showSettings {
                ZStack(alignment: .bottom) {
                    Color.black.opacity(0.4)
                        .ignoresSafeArea()
                        .onTapGesture { showSettings = false }
                    ReaderSettingsSheet(
                        preferences: preferences,
                        showReadingControls: true,
                        showLanguageSelector: true,
                        showGuideIconToggle: false,
                        showOpenPreviousChapterAtEnd: true,
                        onBookNoteClick: {
                            showSettings = false
                            onOpenBookNote()
                        },
                        onDismiss: { showSettings = false },
                        onPreferencesChange: onPreferencesChange
                    )
                    .frame(maxHeight: UIScreen.main.bounds.height * 0.62)
                    .cornerRadius(0)
                }
                .zIndex(10)
            }

            if showGoToChapter {
                GoToPositionDialog(
                    label: "Section",
                    currentIndex: chapterIndex,
                    total: max(book.chapters.count, 1),
                    title: "Go to section",
                    onDismiss: { showGoToChapter = false },
                    onConfirm: { nextIndex in
                        switchToChapter(nextIndex)
                        showGoToChapter = false
                    }
                )
                .zIndex(11)
            }

            if let link = pendingExternalLink {
                OpenLinkDialog(
                    onDismiss: { pendingExternalLink = nil },
                    onOpen: {
                        pendingExternalLink = nil
                        openExternalURL(link)
                    }
                )
                .zIndex(11)
            }

            if let note = noteText {
                NotePopup(
                    title: "Note",
                    note: note,
                    onClose: { noteText = nil }
                )
                .zIndex(12)
            }
        }
        .onAppear {
            renderCurrentChapter()
        }
        .onChange(of: chapterIndex) { _ in
            renderCurrentChapter()
        }
        .onChange(of: preferences.themeMode) { _ in
            renderCurrentChapter()
        }
        .onChange(of: preferences.fontChoice) { _ in
            renderCurrentChapter()
        }
        .onChange(of: preferences.fontSizeSp) { _ in
            renderCurrentChapter()
        }
        .onChange(of: preferences.lineSpacing) { _ in
            renderCurrentChapter()
        }
        .onChange(of: preferences.openPreviousChapterAtEnd) { _ in
            renderCurrentChapter()
        }
        .onDisappear {
            let count = book.chapters.count
            let effFraction: Float
            if chapterIndex >= count - 1 && !sectionScrollable {
                effFraction = 1.0
            } else {
                effFraction = scrollFraction
            }
            onSaveProgress(chapterIndex, count, effFraction)
        }
    }

    private func renderCurrentChapter() {
        ignoreScrollCallbacksUntil = Date().timeIntervalSince1970 + 0.65
        let key = renderCacheKey
        if let cached = renderCache[key] {
            renderedChapter = cached
            chapterError = nil
            return
        }
        renderedChapter = nil
        chapterError = nil
        do {
            let chapter = try EpubEngine.render(
                book: book,
                chapterIndex: chapterIndex,
                preferences: preferences,
                paletteOverride: colors.renderPalette(for: preferences.themeMode),
                scrollToEnd: preferences.openPreviousChapterAtEnd
            )
            renderCache[key] = chapter
            var mutableCache = renderCache
            trimEpubRenderCache(&mutableCache, centerKey: key)
            renderCache = mutableCache
            renderedChapter = chapter
            prefetchNeighbors(centerKey: key)
        } catch {
            chapterError = readableErrorDisplayMessage(error, fallback: "Unable to render this section.")
        }
    }

    private func prefetchNeighbors(centerKey: EpubRenderCacheKey) {
        for neighborIdx in [chapterIndex + 1, chapterIndex - 1] {
            guard neighborIdx >= 0, neighborIdx < book.chapters.count else { continue }
            var neighborKey = centerKey
            neighborKey = EpubRenderCacheKey(
                chapterIndex: neighborIdx,
                themeMode: centerKey.themeMode,
                fontChoice: centerKey.fontChoice,
                fontSizeSp: centerKey.fontSizeSp,
                lineSpacingBucket: centerKey.lineSpacingBucket,
                scrollToEnd: centerKey.scrollToEnd
            )
            guard renderCache[neighborKey] == nil else { continue }
            if let rendered = try? EpubEngine.render(
                book: book,
                chapterIndex: neighborIdx,
                preferences: preferences,
                paletteOverride: colors.renderPalette(for: preferences.themeMode)
            ) {
                renderCache[neighborKey] = rendered
                var mutableCache = renderCache
                trimEpubRenderCache(&mutableCache, centerKey: neighborKey)
                renderCache = mutableCache
            }
        }
    }

    private func switchToChapter(_ nextIndex: Int) {
        guard nextIndex >= 0, nextIndex < book.chapters.count, nextIndex != chapterIndex else { return }
        sectionScrollRequest = nil
        sectionScrollable = false
        let targetFraction: Float = (nextIndex < chapterIndex && preferences.openPreviousChapterAtEnd) ? 1.0 : 0.0
        scrollFraction = targetFraction
        chapterIndex = nextIndex
        chapterSearchQuery = ""
        chapterSearchCurrent = 0
        chapterSearchCount = 0
        onSaveProgress(nextIndex, book.chapters.count, targetFraction)
    }

    private func goToPreviousChapter() {
        guard chapterIndex > 0 else { return }
        if preferences.vibrateOnPageTurn {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
        switchToChapter(chapterIndex - 1)
    }

    private func goToNextChapter() {
        guard chapterIndex < book.chapters.count - 1 else { return }
        if preferences.vibrateOnPageTurn {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
        switchToChapter(chapterIndex + 1)
    }

    private func scrubCurrentSection(_ progress: Float) {
        let clean = min(max(progress, 0), 1)
        ignoreScrollCallbacksUntil = Date().timeIntervalSince1970 + 0.22
        scrollFraction = clean
        scrollRequestId += 1
        sectionScrollRequest = EpubScrollRequest(id: scrollRequestId, progress: clean)
    }

    private func openLocalChapterLink(_ urlString: String) -> Bool {
        let targetBase = urlString.split(separator: "#").first.map(String.init) ?? urlString
        if let decoded = targetBase.removingPercentEncoding ?? Optional(targetBase),
           let targetURL = URL(string: decoded)?.standardizedFileURL {
            if let idx = book.chapters.firstIndex(where: { $0.fileURL.standardizedFileURL == targetURL }) {
                switchToChapter(idx)
                return true
            }
        }
        return false
    }

    private func openExternalURL(_ urlString: String) {
        if let url = URL(string: urlString) {
            UIApplication.shared.open(url)
        }
    }

    private func readerMessage(_ message: String, onRetry: @escaping () -> Void) -> some View {
        VStack(spacing: 16) {
            Text(message)
                .font(.body)
                .foregroundColor(colors.onBackground)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
            PromptChoiceButton(label: "Retry", highlighted: true, onClick: onRetry)
                .frame(width: 160)
        }
        .padding(20)
        .background(colors.surface)
        .overlay(Rectangle().stroke(colors.outline, lineWidth: 1))
    }
}
