// SPDX-License-Identifier: AGPL-3.0-only
import SwiftUI
import UIKit
import AreadaCore

private struct PdfZoomablePageView: View {
    let image: UIImage
    let pageKey: Int
    let resetToken: Int
    let initialScale: Float
    let navigationMode: ReaderNavigationMode
    let linkLayer: PdfLinkLayer?
    let onScaleChange: (Float) -> Void
    let onReaderTap: () -> Void
    let onTapPrevious: () -> Void
    let onTapNext: () -> Void
    let onSwipePrevious: () -> Void
    let onSwipeNext: () -> Void
    let onPdfLink: (PdfLinkTarget) -> Void

    @State private var scale: CGFloat
    @State private var offset: CGSize = .zero
    @State private var lastScale: CGFloat = 1
    @State private var lastOffset: CGSize = .zero
    @State private var lastTapTime: TimeInterval = 0
    @State private var lastTapLocation: CGPoint = .zero

    init(
        image: UIImage,
        pageKey: Int,
        resetToken: Int,
        initialScale: Float,
        navigationMode: ReaderNavigationMode,
        linkLayer: PdfLinkLayer?,
        onScaleChange: @escaping (Float) -> Void,
        onReaderTap: @escaping () -> Void,
        onTapPrevious: @escaping () -> Void,
        onTapNext: @escaping () -> Void,
        onSwipePrevious: @escaping () -> Void,
        onSwipeNext: @escaping () -> Void,
        onPdfLink: @escaping (PdfLinkTarget) -> Void
    ) {
        self.image = image
        self.pageKey = pageKey
        self.resetToken = resetToken
        self.initialScale = initialScale
        self.navigationMode = navigationMode
        self.linkLayer = linkLayer
        self.onScaleChange = onScaleChange
        self.onReaderTap = onReaderTap
        self.onTapPrevious = onTapPrevious
        self.onTapNext = onTapNext
        self.onSwipePrevious = onSwipePrevious
        self.onSwipeNext = onSwipeNext
        self.onPdfLink = onPdfLink
        _scale = State(initialValue: CGFloat(min(max(initialScale, 1), 5)))
    }

    private func clampOffset(
        _ nextScale: CGFloat,
        _ proposed: CGSize,
        containerWidth: CGFloat,
        containerHeight: CGFloat,
        baseWidth: CGFloat,
        baseHeight: CGFloat
    ) -> CGSize {
        let maxX = max((baseWidth * nextScale) - containerWidth, 0) / 2
        let maxY = max((baseHeight * nextScale) - containerHeight, 0) / 2
        return CGSize(
            width: min(max(proposed.width, -maxX), maxX),
            height: min(max(proposed.height, -maxY), maxY)
        )
    }

    var body: some View {
        GeometryReader { geo in
            let containerWidth = max(geo.size.width, 1)
            let containerHeight = max(geo.size.height, 1)
            let baseWidth = containerWidth
            let ratio = image.size.width > 0 ? image.size.height / image.size.width : 1.4
            let baseHeight = baseWidth * ratio

            ZStack {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: containerWidth)
                    .scaleEffect(scale)
                    .offset(offset)
                    .accessibilityLabel("PDF page")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                MagnificationGesture()
                    .onChanged { value in
                        let nextScale = min(max(lastScale * value, 1), 5)
                        scale = nextScale
                        offset = clampOffset(
                            nextScale,
                            offset,
                            containerWidth: containerWidth,
                            containerHeight: containerHeight,
                            baseWidth: baseWidth,
                            baseHeight: baseHeight
                        )
                        onScaleChange(Float(nextScale))
                    }
                    .onEnded { _ in
                        lastScale = scale
                        lastOffset = offset
                    }
            )
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        if scale > 1.02 {
                            let proposed = CGSize(
                                width: lastOffset.width + value.translation.width,
                                height: lastOffset.height + value.translation.height
                            )
                            offset = clampOffset(
                                scale,
                                proposed,
                                containerWidth: containerWidth,
                                containerHeight: containerHeight,
                                baseWidth: baseWidth,
                                baseHeight: baseHeight
                            )
                        }
                    }
                    .onEnded { value in
                        if scale > 1.02 {
                            lastOffset = offset
                            return
                        }
                        let dx = value.translation.width
                        let dy = value.translation.height
                        if abs(dx) > 64 && abs(dx) > abs(dy) * 1.25 {
                            if navigationMode == .swipe {
                                if dx < 0 { onSwipeNext() } else { onSwipePrevious() }
                            }
                            return
                        }
                        let loc = value.startLocation
                        let now = Date().timeIntervalSince1970
                        if now - lastTapTime < 0.3 && hypot(loc.x - lastTapLocation.x, loc.y - lastTapLocation.y) < 90 {
                            let targetScale: CGFloat = scale < 1.5 ? 2.0 : 1.0
                            scale = targetScale
                            lastScale = targetScale
                            offset = .zero
                            lastOffset = .zero
                            onScaleChange(Float(targetScale))
                            lastTapTime = 0
                            return
                        }
                        lastTapTime = now
                        lastTapLocation = loc

                        if let layer = linkLayer,
                           let pdfPoint = viewPointToPdfPoint(
                                x: loc.x,
                                y: loc.y,
                                containerWidth: containerWidth,
                                containerHeight: containerHeight,
                                baseWidth: baseWidth,
                                baseHeight: baseHeight,
                                scale: scale,
                                offsetX: offset.width,
                                offsetY: offset.height,
                                pageWidth: CGFloat(layer.pageWidth),
                                pageHeight: CGFloat(layer.pageHeight)
                           ),
                           let link = findPdfLinkAt(layer: layer, pagePoint: pdfPoint) {
                            onPdfLink(link)
                            return
                        }

                        if navigationMode == .tap {
                            let xRatio = loc.x / containerWidth
                            if xRatio < 0.33 {
                                onTapPrevious()
                            } else if xRatio > 0.67 {
                                onTapNext()
                            } else {
                                onReaderTap()
                            }
                        } else {
                            onReaderTap()
                        }
                    }
            )
        }
        .id("\(pageKey)-\(resetToken)")
    }
}

public struct PdfReaderScreen: View {
    @Environment(\.areadaColors) private var colors
    public let document: ReaderDocument
    public let preferences: ReaderPreferences
    public let bookmarks: [ReadingBookmark]
    public let onBack: () -> Void
    public let onPreferencesChange: (ReaderPreferences) -> Void
    public let onOpenBookNote: () -> Void
    public let onToggleBookmark: (Int, Int) -> Void
    public let onToggleExtractedTextBookmark: (Int, Int, Float) -> Void
    public let onSaveProgress: (Int, Int, Float) -> Void
    public let onSaveExtractedTextState: (Bool, Int, Bool) -> Void

    @State private var renderer: PdfPageRenderer? = nil
    @State private var rendererError: String? = nil
    @State private var isOpening = true

    @State private var pageCount: Int = 0
    @State private var pageIndex: Int = 0
    @State private var zoomScale: Float = 1.0
    @State private var pdfViewResetToken = 0

    @State private var sections: [PdfSection] = []
    @State private var sectionIndex: Int = 0
    @State private var sectionText: String? = nil
    @State private var sectionParagraphs: [PdfStructuredParagraph]? = nil
    @State private var isExtractingSection = false
    @State private var extractedText: String? = nil
    @State private var extractedParagraphs: [PdfStructuredParagraph]? = nil
    @State private var isExtractingText = false
    @State private var extractedTextError = false
    @State private var isExtractedTextMode: Bool
    @State private var extractedPageIndex: Int
    @State private var extractedScrollFraction: Float = 0
    @State private var extractedScrollRequest: EpubScrollRequest? = nil
    @State private var extractedScrollRequestId = 0
    @State private var extractedScrollEventCounter = 0
    @State private var extractedScrollEventPixels = 0
    @State private var extractedSearchVisible = false
    @State private var extractedSearchQuery = ""
    @State private var extractedSearchCurrent = 0
    @State private var extractedSearchCount = 0
    @State private var extractedSearchRequest = 0
    @State private var extractedSearchBackwards = false
    @State private var ignoreExtractedScrollUntil: TimeInterval = 0

    @State private var pageImage: UIImage? = nil
    @State private var pageRenderError: String? = nil
    @State private var pdfLinkLayer: PdfLinkLayer? = nil
    @State private var pageBitmapCache: [PdfPageBitmapKey: UIImage] = [:]

    @State private var showSettings = false
    @State private var showToc = false
    @State private var showGoToPage = false
    @State private var immersiveControlsVisible = true
    @State private var pendingExternalLink: String? = nil

    public init(
        document: ReaderDocument,
        initialPageIndex: Int,
        initialZoomScale: Float,
        initialExtractedTextEnabled: Bool,
        initialExtractedTextPageIndex: Int,
        initialExtractedTextScrollMode: Bool,
        preferences: ReaderPreferences,
        bookmarks: [ReadingBookmark],
        onBack: @escaping () -> Void,
        onPreferencesChange: @escaping (ReaderPreferences) -> Void,
        onOpenBookNote: @escaping () -> Void,
        onToggleBookmark: @escaping (Int, Int) -> Void,
        onToggleExtractedTextBookmark: @escaping (Int, Int, Float) -> Void,
        onSaveProgress: @escaping (Int, Int, Float) -> Void,
        onSaveExtractedTextState: @escaping (Bool, Int, Bool) -> Void
    ) {
        self.document = document
        self.preferences = preferences
        self.bookmarks = bookmarks
        self.onBack = onBack
        self.onPreferencesChange = onPreferencesChange
        self.onOpenBookNote = onOpenBookNote
        self.onToggleBookmark = onToggleBookmark
        self.onToggleExtractedTextBookmark = onToggleExtractedTextBookmark
        self.onSaveProgress = onSaveProgress
        self.onSaveExtractedTextState = onSaveExtractedTextState

        _pageIndex = State(initialValue: max(initialPageIndex, 0))
        _zoomScale = State(initialValue: min(max(initialZoomScale, 1), 5))
        _isExtractedTextMode = State(initialValue: initialExtractedTextEnabled)
        _extractedPageIndex = State(initialValue: max(initialExtractedTextPageIndex, 0))
    }

    private var showReaderChrome: Bool {
        immersiveControlsVisible
    }

    private var currentBookmarked: Bool {
        bookmarks.contains { $0.id == pdfBookmarkId(uriString: document.uriString, pageIndex: pageIndex) }
    }

    private var currentExtractedBookmarked: Bool {
        guard !sections.isEmpty else { return false }
        let id = pdfExtractedTextBookmarkId(
            uriString: document.uriString,
            sectionIndex: sectionIndex,
            scrollFraction: extractedScrollFraction
        )
        return bookmarks.contains { $0.id == id }
    }

    private var tocEntries: [ReaderTocEntry] {
        if !sections.isEmpty {
            return sections.enumerated().map { idx, sec in
                ReaderTocEntry(index: idx, label: sec.title)
            }
        }
        return (0..<max(pageCount, 0)).map { idx in
            ReaderTocEntry(index: idx, label: "Page \(idx + 1)")
        }
    }

    public var body: some View {
        ZStack {
            colors.background.ignoresSafeArea()

            if isOpening {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Opening PDF")
                        .font(.subheadline)
                        .foregroundColor(colors.onSurfaceVariant)
                }
            } else if renderer == nil {
                VStack {
                    ReaderTopBar(title: document.title, subtitle: "PDF", onBack: onBack, onSettings: nil)
                    Spacer()
                    VStack(spacing: 16) {
                        Text(rendererError ?? "Unable to open that PDF.")
                            .font(.body)
                            .foregroundColor(colors.onBackground)
                        PromptChoiceButton(label: "Retry", highlighted: true, onClick: {
                            openRenderer()
                        })
                        .frame(width: 160)
                    }
                    Spacer()
                }
            } else if isExtractedTextMode {
                extractedTextModeBody
            } else {
                pageModeBody
            }

            if extractedTextError {
                ZStack {
                    Color.black.opacity(0.35).ignoresSafeArea()
                    ErrorBanner(message: "Cannot extract text from this PDF", onDismiss: {
                        extractedTextError = false
                    })
                    .padding(.horizontal, 24)
                }
                .zIndex(15)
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
                        showExtractedTextToggle: true,
                        pdfExtractedTextEnabled: isExtractedTextMode,
                        onExtractedTextToggle: { enabled in
                            isExtractedTextMode = enabled
                            if enabled {
                                extractedText = nil
                                extractedParagraphs = nil
                                extractAllTextIfNeeded()
                            } else {
                                extractedText = nil
                                extractedParagraphs = nil
                                extractedTextError = false
                            }
                            onSaveExtractedTextState(isExtractedTextMode, extractedPageIndex, false)
                        },
                        onBookNoteClick: {
                            showSettings = false
                            onOpenBookNote()
                        },
                        onDismiss: { showSettings = false },
                        onPreferencesChange: onPreferencesChange
                    )
                    .frame(maxHeight: UIScreen.main.bounds.height * 0.62)
                }
                .zIndex(12)
            }

            if showGoToPage && !isExtractedTextMode {
                GoToPositionDialog(
                    label: "Page",
                    currentIndex: pageIndex,
                    total: max(pageCount, 1),
                    onDismiss: { showGoToPage = false },
                    onConfirm: { nextIndex in
                        onSaveProgress(pageIndex, pageCount, zoomScale)
                        zoomScale = 1
                        pdfViewResetToken += 1
                        pageIndex = nextIndex
                        showGoToPage = false
                        loadPage(pageIndex)
                    }
                )
                .zIndex(13)
            }

            if let link = pendingExternalLink {
                OpenLinkDialog(
                    onDismiss: { pendingExternalLink = nil },
                    onOpen: {
                        pendingExternalLink = nil
                        if let url = URL(string: link) {
                            UIApplication.shared.open(url)
                        }
                    }
                )
                .zIndex(14)
            }
        }
        .onAppear {
            openRenderer()
        }
        .onDisappear {
            if let renderer {
                onSaveProgress(pageIndex, max(pageCount, 1), zoomScale)
                onSaveExtractedTextState(isExtractedTextMode, extractedPageIndex, false)
                renderer.close()
            }
        }
    }

    private var pageModeBody: some View {
        ZStack {
            if let error = pageRenderError {
                VStack(spacing: 16) {
                    Text(error)
                        .font(.body)
                        .foregroundColor(colors.onBackground)
                    PromptChoiceButton(label: "Retry", highlighted: true, onClick: {
                        loadPage(pageIndex)
                    })
                    .frame(width: 160)
                }
                .padding(20)
                .background(colors.surface)
            } else if let image = pageImage {
                PdfZoomablePageView(
                    image: image,
                    pageKey: pageIndex,
                    resetToken: pdfViewResetToken,
                    initialScale: zoomScale,
                    navigationMode: preferences.navigationMode,
                    linkLayer: pdfLinkLayer,
                    onScaleChange: { scale in
                        zoomScale = min(max(scale, 1), 5)
                    },
                    onReaderTap: {
                        immersiveControlsVisible.toggle()
                    },
                    onTapPrevious: goToPreviousPage,
                    onTapNext: goToNextPage,
                    onSwipePrevious: goToPreviousPage,
                    onSwipeNext: goToNextPage,
                    onPdfLink: { target in
                        if let targetPage = target.pageIndex {
                            let safe = min(max(targetPage, 0), max(pageCount - 1, 0))
                            onSaveProgress(pageIndex, pageCount, zoomScale)
                            zoomScale = 1
                            pdfViewResetToken += 1
                            if safe != pageIndex {
                                pageIndex = safe
                                loadPage(safe)
                            }
                            return
                        }
                        if let uri = target.uri {
                            pendingExternalLink = uri
                        }
                    }
                )
                .padding(.vertical, 18)
            } else {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Rendering page")
                        .font(.subheadline)
                        .foregroundColor(colors.onSurfaceVariant)
                }
            }

            if !showReaderChrome && preferences.navigationMode == .buttons {
                VStack {
                    Spacer()
                    DirectionalButtons(
                        onPageNext: goToNextPage,
                        onPagePrevious: goToPreviousPage,
                        onScrollChange: { _ in },
                        invertScrolling: preferences.invertScrolling,
                        buttonLayout: preferences.buttonLayout
                    )
                }
                .zIndex(6)
            }

            if showReaderChrome {
                VStack {
                    ReaderTopBar(
                        title: document.title,
                        subtitle: "Page \(pageIndex + 1) of \(max(pageCount, 1))",
                        onBack: onBack,
                        onSettings: { showSettings = true },
                        onSearch: nil,
                        onTableOfContents: { showToc.toggle() },
                        onBookmarkToggle: { onToggleBookmark(pageIndex, pageCount) },
                        isBookmarked: currentBookmarked
                    )
                    Spacer()
                    ReaderFooter(
                        leftLabel: "Prev",
                        rightLabel: "Next",
                        centerLabel: "Pg \(pageIndex + 1)",
                        leftEnabled: pageIndex > 0,
                        rightEnabled: pageIndex < pageCount - 1,
                        onLeft: goToPreviousPage,
                        onCenter: { showGoToPage = true },
                        onRight: goToNextPage,
                        progressFraction: Float(pageIndex) / Float(max(pageCount - 1, 1)),
                        onProgressScrubbed: { progress in
                            let target = Int((progress * Float(max(pageCount - 1, 1))).rounded())
                            let clamped = min(max(target, 0), max(pageCount - 1, 0))
                            if clamped != pageIndex {
                                onSaveProgress(pageIndex, pageCount, zoomScale)
                                zoomScale = 1
                                pdfViewResetToken += 1
                                pageIndex = clamped
                                loadPage(clamped)
                            }
                        }
                    )
                }
                .zIndex(3)
            }

            if showReaderChrome && showToc {
                let currentTocIndex: Int
                if !sections.isEmpty {
                    currentTocIndex = max(sections.firstIndex(where: { $0.startPage <= pageIndex }) ?? 0, 0)
                } else {
                    currentTocIndex = pageIndex
                }
                ReaderTocOverlay(
                    title: "Table of contents",
                    entries: tocEntries,
                    currentIndex: currentTocIndex,
                    onDismiss: { showToc = false },
                    onSelect: { nextIndex in
                        onSaveProgress(pageIndex, pageCount, zoomScale)
                        let targetPage: Int
                        if !sections.isEmpty, nextIndex >= 0, nextIndex < sections.count {
                            targetPage = min(max(sections[nextIndex].startPage, 0), max(pageCount - 1, 0))
                        } else {
                            targetPage = min(max(nextIndex, 0), max(pageCount - 1, 0))
                        }
                        zoomScale = 1
                        pdfViewResetToken += 1
                        pageIndex = targetPage
                        showToc = false
                        loadPage(targetPage)
                    }
                )
                .zIndex(4)
            }
        }
    }

    private var extractedSubtitleText: String {
        if !sections.isEmpty, sections.indices.contains(sectionIndex) {
            return sections[sectionIndex].title.isEmpty
                ? "Section \(sectionIndex + 1) / \(sections.count)"
                : sections[sectionIndex].title
        }
        return "Extract text"
    }

    private var extractedTextModeBody: some View {
        let currentText = sections.isEmpty ? extractedText : sectionText
        let currentParagraphs = sections.isEmpty ? extractedParagraphs : sectionParagraphs
        return ZStack {
            if let text = currentText {
                let palette = colors.renderPalette(for: preferences.themeMode)
                let html = buildPdfExtractedHtml(
                    text: text,
                    paragraphs: currentParagraphs,
                    preferences: preferences,
                    palette: palette
                )
                let chapter = RenderedChapter(title: "", baseUrl: "about:blank", html: html)
                ReaderWebView(
                    chapter: chapter,
                    currentChapterFileUrl: "about:blank",
                    navigationMode: preferences.navigationMode,
                    initialScrollFraction: extractedScrollFraction,
                    scrollRequest: extractedScrollRequest,
                    scrollEventId: extractedScrollEventCounter,
                    scrollEventPixels: extractedScrollEventPixels,
                    searchQuery: extractedSearchQuery,
                    searchRequest: extractedSearchRequest,
                    searchBackwards: extractedSearchBackwards,
                    backgroundColorHex: palette.backgroundHex,
                    onScrollProgressChange: { progress in
                        if Date().timeIntervalSince1970 >= ignoreExtractedScrollUntil {
                            extractedScrollFraction = progress
                        }
                    },
                    onScrollabilityChange: { _ in },
                    onReaderTap: {
                        immersiveControlsVisible.toggle()
                    },
                    onSwipePrevious: {
                        if !sections.isEmpty { goToPreviousSection() }
                    },
                    onSwipeNext: {
                        if !sections.isEmpty { goToNextSection() }
                    },
                    onOpenLocalHref: { _ in false },
                    onOpenExternalLink: { url in
                        pendingExternalLink = url
                    },
                    onNoteOpen: { _ in },
                    onSearchResult: { current, count in
                        extractedSearchCurrent = current
                        extractedSearchCount = count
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

            if isExtractingText || isExtractingSection {
                ZStack {
                    colors.background.opacity(0.7).ignoresSafeArea()
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Rendering section")
                            .font(.subheadline)
                            .foregroundColor(colors.onSurfaceVariant)
                    }
                }
            }

            if showReaderChrome {
                VStack {
                    ReaderTopBar(
                        title: document.title,
                        subtitle: extractedSubtitleText,
                        onBack: onBack,
                        onSettings: { showSettings = true },
                        onSearch: { extractedSearchVisible.toggle() },
                        onTableOfContents: sections.isEmpty ? nil : { showToc.toggle() },
                        onBookmarkToggle: {
                            onToggleExtractedTextBookmark(sectionIndex, sections.count, extractedScrollFraction)
                        },
                        isBookmarked: currentExtractedBookmarked
                    )
                    Spacer()
                    if !sections.isEmpty {
                        let overall = min(max((Float(sectionIndex) + min(max(extractedScrollFraction, 0), 1)) / Float(max(sections.count, 1)), 0), 1)
                        ReaderFooter(
                            leftLabel: "Prev",
                            rightLabel: "Next",
                            centerLabel: "Section \(sectionIndex + 1) / \(sections.count)",
                            leftEnabled: sectionIndex > 0,
                            rightEnabled: sectionIndex < sections.count - 1,
                            onLeft: goToPreviousSection,
                            onCenter: { showToc = true },
                            onRight: goToNextSection,
                            progressFraction: overall,
                            onProgressScrubbed: { progress in
                                let total = Float(max(sections.count, 1))
                                let targetSection = min(max(Int(progress * total), 0), max(sections.count - 1, 0))
                                if targetSection != sectionIndex {
                                    switchToSection(targetSection)
                                } else {
                                    let secProgress = min(max((progress * total) - Float(targetSection), 0), 1)
                                    extractedScrollRequestId += 1
                                    extractedScrollRequest = EpubScrollRequest(id: extractedScrollRequestId, progress: secProgress)
                                }
                            }
                        )
                    } else {
                        ReaderFooter(
                            leftLabel: "Prev",
                            rightLabel: "Next",
                            centerLabel: "Extract text",
                            leftEnabled: false,
                            rightEnabled: false,
                            onLeft: {},
                            onCenter: nil,
                            onRight: {},
                            progressFraction: extractedScrollFraction,
                            onProgressScrubbed: { progress in
                                ignoreExtractedScrollUntil = Date().timeIntervalSince1970 + 0.22
                                extractedScrollFraction = progress
                                extractedScrollRequestId += 1
                                extractedScrollRequest = EpubScrollRequest(id: extractedScrollRequestId, progress: progress)
                            }
                        )
                    }
                }
                .zIndex(3)
            }

            if showReaderChrome && extractedSearchVisible {
                VStack {
                    ReaderChapterSearchOverlay(
                        query: extractedSearchQuery,
                        current: extractedSearchCurrent,
                        count: extractedSearchCount,
                        onQueryChange: { query in
                            extractedSearchQuery = String(query.prefix(80))
                            extractedSearchCurrent = 0
                            extractedSearchCount = 0
                        },
                        onPrevious: {
                            extractedSearchBackwards = true
                            extractedSearchRequest += 1
                        },
                        onNext: {
                            extractedSearchBackwards = false
                            extractedSearchRequest += 1
                        },
                        onDismiss: {
                            extractedSearchVisible = false
                            extractedSearchQuery = ""
                        }
                    )
                    Spacer()
                }
                .zIndex(5)
            }

            if showReaderChrome && showToc && !sections.isEmpty {
                ReaderTocOverlay(
                    title: "Table of contents",
                    entries: tocEntries,
                    currentIndex: sectionIndex,
                    onDismiss: { showToc = false },
                    onSelect: { nextIndex in
                        switchToSection(nextIndex)
                        showToc = false
                    }
                )
                .zIndex(4)
            }

            if !showReaderChrome && !sections.isEmpty && preferences.navigationMode == .buttons {
                VStack {
                    Spacer()
                    DirectionalButtons(
                        onPageNext: goToNextSection,
                        onPagePrevious: goToPreviousSection,
                        onScrollChange: { delta in
                            extractedScrollEventPixels = Int((delta * 1000).rounded())
                            extractedScrollEventCounter += 1
                        },
                        invertScrolling: preferences.invertScrolling,
                        buttonLayout: preferences.buttonLayout
                    )
                }
                .zIndex(6)
            }
        }
    }

    private func openRenderer() {
        isOpening = true
        rendererError = nil
        guard let url = document.fileURL else {
            isOpening = false
            rendererError = "Unable to open that PDF."
            return
        }
        do {
            let created = try PdfPageRenderer(url: url)
            renderer = created
            pageCount = created.pageCount
            pageIndex = min(max(pageIndex, 0), max(pageCount - 1, 0))
            isOpening = false
            let outline = created.getOutline()
            sections = flattenPdfOutline(outline, totalCount: pageCount)
            if isExtractedTextMode {
                extractAllTextIfNeeded()
            } else {
                loadPage(pageIndex)
            }
        } catch {
            isOpening = false
            rendererError = readableErrorDisplayMessage(error, fallback: "Unable to open that PDF.")
        }
    }

    private func loadPage(_ targetIndex: Int) {
        guard let renderer, targetIndex >= 0, targetIndex < pageCount else { return }
        pageRenderError = nil
        let widthPx = max(Int((UIScreen.main.bounds.width - 32) * UIScreen.main.scale), 320)
        let desiredScale = pdfRenderScaleForZoom(zoomScale)
        let key = PdfPageBitmapKey(pageIndex: targetIndex, renderScaleBucket: pdfRenderScaleBucket(desiredScale))
        if let cached = pageBitmapCache[key] ?? bestPdfBitmapForPage(pageBitmapCache, pageIndex: targetIndex) {
            pageImage = cached
            pdfLinkLayer = renderer.loadLinkLayer(pageIndex: targetIndex)
            return
        }
        do {
            let rendered = try renderer.renderPage(pageIndex: targetIndex, widthPx: widthPx, renderScale: desiredScale)
            pageBitmapCache[key] = rendered
            var anyCache = pageBitmapCache.mapValues { $0 as AnyObject }
            trimPdfBitmapCache(&anyCache, centerKey: key)
            pageBitmapCache = pageBitmapCache.filter { anyCache[$0.key] != nil }
            pageImage = rendered
            pdfLinkLayer = renderer.loadLinkLayer(pageIndex: targetIndex)
        } catch {
            pageRenderError = readableErrorDisplayMessage(error, fallback: "Unable to render this page.")
        }
    }

    private func goToPreviousPage() {
        guard pageIndex > 0 else { return }
        onSaveProgress(pageIndex, pageCount, zoomScale)
        zoomScale = 1
        pdfViewResetToken += 1
        pageIndex -= 1
        loadPage(pageIndex)
    }

    private func goToNextPage() {
        guard pageIndex < pageCount - 1 else { return }
        onSaveProgress(pageIndex, pageCount, zoomScale)
        zoomScale = 1
        pdfViewResetToken += 1
        pageIndex += 1
        loadPage(pageIndex)
    }

    private func switchToSection(_ nextIndex: Int) {
        guard nextIndex >= 0, nextIndex < sections.count, nextIndex != sectionIndex else { return }
        sectionIndex = nextIndex
        sectionText = nil
        sectionParagraphs = nil
        extractedPageIndex = 0
        extractedScrollFraction = 0
        extractCurrentSection()
    }

    private func goToPreviousSection() {
        guard sectionIndex > 0 else { return }
        switchToSection(sectionIndex - 1)
    }

    private func goToNextSection() {
        guard sectionIndex < sections.count - 1 else { return }
        switchToSection(sectionIndex + 1)
    }

    private func extractAllTextIfNeeded() {
        guard let renderer, extractedText == nil, !isExtractingText else { return }
        isExtractingText = true
        let limitPages = min(pageCount, 120)
        if sections.isEmpty {
            let runs = renderer.extractStructuredTextForPageRange(startPage: 0, endPage: limitPages)
            let processed = processPdfTextRuns(runs)
            var plain = runs.map(\.text).joined(separator: "\n")
            if plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                plain = renderer.extractTextForPageRange(startPage: 0, endPage: limitPages) ?? ""
            }
            if plain.count > 350_000 {
                plain = String(plain.prefix(350_000)) + "\n\n…[truncated for extracted text]"
            }
            if pageCount > limitPages {
                plain += "\n\n[Showing first \(limitPages) of \(pageCount) pages]"
            }
            if !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                extractedText = plain
                extractedParagraphs = processed
                extractedTextError = false
            } else {
                isExtractedTextMode = false
                extractedTextError = true
            }
        }
        isExtractingText = false
    }

    private func extractCurrentSection() {
        guard let renderer, !sections.isEmpty, sections.indices.contains(sectionIndex), !isExtractingSection else {
            return
        }
        isExtractingSection = true
        let section = sections[sectionIndex]
        let runs = renderer.extractStructuredTextForPageRange(startPage: section.startPage, endPage: section.endPage)
        let processed = processPdfTextRuns(runs)
        let plain = runs.map(\.text).joined(separator: "\n")
        sectionText = plain.isEmpty
            ? (renderer.extractTextForPageRange(startPage: section.startPage, endPage: section.endPage) ?? "")
            : plain
        sectionParagraphs = processed
        isExtractingSection = false
    }
}
