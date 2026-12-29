// SPDX-License-Identifier: AGPL-3.0-only
import SwiftUI
import AreadaCore

public struct MarkdownReaderScreen: View {
    @Environment(\.areadaColors) private var colors
    public let document: ReaderDocument
    public let book: MarkdownBook
    public let preferences: ReaderPreferences
    public let bookmarks: [ReadingBookmark]
    public let onBack: () -> Void
    public let onPreferencesChange: (ReaderPreferences) -> Void
    public let onOpenBookNote: () -> Void
    public let onToggleBookmark: (Int, Int, Float, String) -> Void
    public let onSaveProgress: (Int, Int, Float) -> Void

    @State private var scrollFraction: Float
    @State private var sectionScrollable: Bool = false
    @State private var showSettings = false
    @State private var immersiveControlsVisible = false
    @State private var showChapterSearch = false
    @State private var chapterSearchQuery = ""
    @State private var chapterSearchCurrent = 0
    @State private var chapterSearchCount = 0
    @State private var chapterSearchRequest = 0
    @State private var chapterSearchBackwards = false
    @State private var renderedChapter: RenderedChapter? = nil
    @State private var chapterError: String? = nil
    @State private var scrollRequestId = 0
    @State private var sectionScrollRequest: EpubScrollRequest? = nil
    @State private var ignoreScrollCallbacksUntil: TimeInterval = 0
    @State private var scrollEventCounter = 0
    @State private var scrollEventPixels = 0

    public init(
        document: ReaderDocument,
        book: MarkdownBook,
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
        _scrollFraction = State(initialValue: min(max(initialScrollFraction, 0), 1))
    }

    private var showReaderChrome: Bool {
        immersiveControlsVisible
    }

    private var currentBookmarked: Bool {
        let id = epubBookmarkId(uriString: document.uriString, chapterIndex: 0, scrollFraction: scrollFraction)
        return bookmarks.contains { $0.id == id }
    }

    private var baseUrl: String {
        guard let url = URL(string: document.uriString), url.isFileURL else { return "" }
        let parent = url.deletingLastPathComponent()
        return parent.absoluteString.hasSuffix("/") ? parent.absoluteString : parent.absoluteString + "/"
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
                        renderMarkdown()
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
                    searchQuery: chapterSearchQuery,
                    searchRequest: chapterSearchRequest,
                    searchBackwards: chapterSearchBackwards,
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
                    onSwipePrevious: {},
                    onSwipeNext: {},
                    onOpenLocalHref: { _ in false },
                    onOpenExternalLink: { _ in },
                    onNoteOpen: { _ in },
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
                    .frame(width: 8)
                    .padding(.vertical, 48)
                    .padding(.trailing, 4)
                }
                .allowsHitTesting(false)
            }

            if showReaderChrome {
                VStack {
                    ReaderTopBar(
                        title: document.title,
                        subtitle: book.title,
                        onBack: onBack,
                        onSettings: { showSettings = true },
                        onSearch: { showChapterSearch.toggle() },
                        onTableOfContents: nil,
                        onBookmarkToggle: {
                            onToggleBookmark(0, 1, scrollFraction, book.title)
                        },
                        isBookmarked: currentBookmarked
                    )
                    Spacer()
                    ReaderFooter(
                        leftLabel: "Prev",
                        rightLabel: "Next",
                        centerLabel: "Pg 1",
                        leftEnabled: false,
                        rightEnabled: false,
                        onLeft: {},
                        onCenter: nil,
                        onRight: {},
                        progressFraction: scrollFraction,
                        progressPercentFraction: scrollFraction,
                        onProgressScrubbed: { progress in
                            ignoreScrollCallbacksUntil = Date().timeIntervalSince1970 + 0.22
                            scrollFraction = progress
                            scrollRequestId += 1
                            sectionScrollRequest = EpubScrollRequest(id: scrollRequestId, progress: progress)
                        }
                    )
                }
                .zIndex(3)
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
                        onPageNext: {},
                        onPagePrevious: {},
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
        }
        .onAppear {
            renderMarkdown()
        }
        .onChange(of: preferences.themeMode) { _ in renderMarkdown() }
        .onChange(of: preferences.fontChoice) { _ in renderMarkdown() }
        .onChange(of: preferences.fontSizeSp) { _ in renderMarkdown() }
        .onChange(of: preferences.lineSpacing) { _ in renderMarkdown() }
        .onDisappear {
            let eff: Float = sectionScrollable ? scrollFraction : 1.0
            onSaveProgress(0, 1, eff)
        }
    }

    private func renderMarkdown() {
        ignoreScrollCallbacksUntil = Date().timeIntervalSince1970 + 0.65
        renderedChapter = nil
        chapterError = nil
        do {
            renderedChapter = MarkdownEngine.render(
                book: book,
                chapterIndex: 0,
                preferences: preferences,
                paletteOverride: colors.renderPalette(for: preferences.themeMode),
                scrollToEnd: false,
                baseUrl: baseUrl
            )
        } catch {
            chapterError = readableErrorDisplayMessage(error, fallback: "Unable to render this section.")
        }
    }
}
