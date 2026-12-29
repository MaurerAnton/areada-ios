// SPDX-License-Identifier: AGPL-3.0-only
import SwiftUI
import UIKit
import AreadaCore

public struct Fb2ReaderScreen: View {
    @Environment(\.areadaColors) private var colors
    public let document: ReaderDocument
    public let book: Fb2Book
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
    @State private var immersiveControlsVisible = false
    @State private var noteText: String? = nil
    @State private var renderedChapter: RenderedChapter? = nil
    @State private var chapterError: String? = nil
    @State private var scrollRequestId = 0
    @State private var sectionScrollRequest: EpubScrollRequest? = nil
    @State private var ignoreScrollCallbacksUntil: TimeInterval = 0
    @State private var scrollEventCounter = 0
    @State private var scrollEventPixels = 0

    public init(
        document: ReaderDocument,
        book: Fb2Book,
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
        if let rt = renderedChapter?.title, !rt.isEmpty { return rt }
        if book.chapters.indices.contains(chapterIndex), !book.chapters[chapterIndex].title.isEmpty {
            return book.chapters[chapterIndex].title
        }
        return sectionLabel
    }

    private var tocEntries: [ReaderTocEntry] {
        book.chapters.enumerated().map { idx, ch in
            ReaderTocEntry(index: idx, label: ch.title.isEmpty ? "Section \(idx + 1)" : ch.title)
        }
    }

    private var overallProgressPercent: Float {
        let total = Float(max(book.chapters.count, 1))
        let add: Float = (chapterIndex >= book.chapters.count - 1 && !sectionScrollable) ? 1 : min(max(scrollFraction, 0), 1)
        return min(max((Float(chapterIndex) + add) / total, 0), 1)
    }

    public var body: some View {
        ZStack {
            colors.background.ignoresSafeArea()

            if let error = chapterError {
                VStack(spacing: 16) {
                    Text(error)
                        .font(.body)
                        .foregroundColor(colors.onBackground)
                        .multilineTextAlignment(.center)
                    PromptChoiceButton(label: "Retry", highlighted: true, onClick: {
                        chapterError = nil
                        renderCurrentChapter()
                    })
                    .frame(width: 160)
                }
                .padding(20)
                .background(colors.surface)
                .overlay(Rectangle().stroke(colors.outline, lineWidth: 1))
            } else if let rendered = renderedChapter {
                ReaderWebView(
                    chapter: rendered,
                    currentChapterFileUrl: "",
                    navigationMode: preferences.navigationMode,
                    initialScrollFraction: scrollFraction,
                    scrollRequest: sectionScrollRequest,
                    scrollEventId: scrollEventCounter,
                    scrollEventPixels: scrollEventPixels,
                    searchQuery: "",
                    searchRequest: 0,
                    searchBackwards: false,
                    backgroundColorHex: preferences.themeMode.renderPalette().backgroundHex,
                    onScrollProgressChange: { progress in
                        if Date().timeIntervalSince1970 >= ignoreScrollCallbacksUntil {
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
                    onOpenLocalHref: { _ in false },
                    onOpenExternalLink: { _ in },
                    onNoteOpen: { note in
                        noteText = note
                    },
                    onSearchResult: { _, _ in }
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
                        onSearch: nil,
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

            if let note = noteText {
                NotePopup(title: "Note", note: note, onClose: { noteText = nil })
                    .zIndex(12)
            }
        }
        .onAppear {
            renderCurrentChapter()
        }
        .onChange(of: chapterIndex) { _ in
            renderCurrentChapter()
        }
        .onChange(of: preferences.themeMode) { _ in renderCurrentChapter() }
        .onChange(of: preferences.fontChoice) { _ in renderCurrentChapter() }
        .onChange(of: preferences.fontSizeSp) { _ in renderCurrentChapter() }
        .onChange(of: preferences.lineSpacing) { _ in renderCurrentChapter() }
        .onChange(of: preferences.openPreviousChapterAtEnd) { _ in renderCurrentChapter() }
        .onDisappear {
            let count = book.chapters.count
            let effFraction: Float = (chapterIndex >= count - 1 && !sectionScrollable) ? 1.0 : scrollFraction
            onSaveProgress(chapterIndex, count, effFraction)
        }
    }

    private func renderCurrentChapter() {
        ignoreScrollCallbacksUntil = Date().timeIntervalSince1970 + 0.65
        renderedChapter = nil
        chapterError = nil
        do {
            renderedChapter = try Fb2Engine.render(
                book: book,
                chapterIndex: chapterIndex,
                preferences: preferences,
                paletteOverride: colors.renderPalette(for: preferences.themeMode),
                scrollToEnd: preferences.openPreviousChapterAtEnd
            )
        } catch {
            chapterError = readableErrorDisplayMessage(error, fallback: "Unable to render this section.")
        }
    }

    private func switchToChapter(_ nextIndex: Int) {
        guard nextIndex >= 0, nextIndex < book.chapters.count, nextIndex != chapterIndex else { return }
        sectionScrollRequest = nil
        sectionScrollable = false
        let targetFraction: Float = (nextIndex < chapterIndex && preferences.openPreviousChapterAtEnd) ? 1.0 : 0.0
        scrollFraction = targetFraction
        chapterIndex = nextIndex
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
}
