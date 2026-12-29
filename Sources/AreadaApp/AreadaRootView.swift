// SPDX-License-Identifier: AGPL-3.0-only
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import AreadaCore

@MainActor
public struct AreadaRootView: View {
    @ObservedObject public var viewModel: ReaderViewModel
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var showFolderImporter = false
    @State private var showFileImporter = false
    @State private var showExitPrompt = false

    public init(viewModel: ReaderViewModel) {
        self.viewModel = viewModel
    }

    private var uiState: ReaderUiState { viewModel.state }

    private var effectiveDark: Bool {
        switch uiState.preferences.themeMode {
        case .dark: return true
        case .light, .sepia, .sage, .blush: return false
        case .system: return systemColorScheme == .dark
        }
    }

    private var themeColors: AreadaColorScheme {
        AreadaColorScheme.forMode(uiState.preferences.themeMode, systemDark: effectiveDark)
    }

    public var body: some View {
        ZStack {
            themeColors.background.ignoresSafeArea()

            switch uiState.currentScreen {
            case .home:
                HomeScreen(
                    viewModel: viewModel,
                    onChooseFolder: initializeAndShowFolderPicker,
                    onOpenFile: { showFileImporter = true },
                    onRequestExit: { showExitPrompt = true }
                )

            case .epub(let document, let book, let chapterIndex, let scrollFraction):
                EpubReaderScreen(
                    document: document,
                    book: book,
                    initialChapterIndex: chapterIndex,
                    initialScrollFraction: scrollFraction,
                    preferences: uiState.preferences,
                    bookmarks: uiState.bookmarks,
                    onBack: { viewModel.closeReader() },
                    onPreferencesChange: { viewModel.updatePreferences($0) },
                    onOpenBookNote: { viewModel.openBookNote(document: document) },
                    onToggleBookmark: { chIdx, chCount, scroll, chTitle in
                        viewModel.toggleEpubBookmark(
                            document: document,
                            chapterIndex: chIdx,
                            chapterCount: chCount,
                            scrollFraction: scroll,
                            chapterTitle: chTitle
                        )
                    },
                    onSaveProgress: { chIdx, chCount, scroll in
                        viewModel.saveEpubProgress(
                            document: document,
                            chapterIndex: chIdx,
                            chapterCount: chCount,
                            scrollFraction: scroll
                        )
                    }
                )

            case .fb2(let document, let book, let chapterIndex, let scrollFraction):
                Fb2ReaderScreen(
                    document: document,
                    book: book,
                    initialChapterIndex: chapterIndex,
                    initialScrollFraction: scrollFraction,
                    preferences: uiState.preferences,
                    bookmarks: uiState.bookmarks,
                    onBack: { viewModel.closeReader() },
                    onPreferencesChange: { viewModel.updatePreferences($0) },
                    onOpenBookNote: { viewModel.openBookNote(document: document) },
                    onToggleBookmark: { chIdx, chCount, scroll, chTitle in
                        viewModel.toggleEpubBookmark(
                            document: document,
                            chapterIndex: chIdx,
                            chapterCount: chCount,
                            scrollFraction: scroll,
                            chapterTitle: chTitle
                        )
                    },
                    onSaveProgress: { chIdx, chCount, scroll in
                        viewModel.saveEpubProgress(
                            document: document,
                            chapterIndex: chIdx,
                            chapterCount: chCount,
                            scrollFraction: scroll
                        )
                    }
                )

            case .markdown(let document, let book, _, let scrollFraction):
                MarkdownReaderScreen(
                    document: document,
                    book: book,
                    initialScrollFraction: scrollFraction,
                    preferences: uiState.preferences,
                    bookmarks: uiState.bookmarks,
                    onBack: { viewModel.closeReader() },
                    onPreferencesChange: { viewModel.updatePreferences($0) },
                    onOpenBookNote: { viewModel.openBookNote(document: document) },
                    onToggleBookmark: { chIdx, chCount, scroll, chTitle in
                        viewModel.toggleEpubBookmark(
                            document: document,
                            chapterIndex: chIdx,
                            chapterCount: chCount,
                            scrollFraction: scroll,
                            chapterTitle: chTitle
                        )
                    },
                    onSaveProgress: { chIdx, chCount, scroll in
                        viewModel.saveEpubProgress(
                            document: document,
                            chapterIndex: chIdx,
                            chapterCount: chCount,
                            scrollFraction: scroll
                        )
                    }
                )

            case .pdf(
                let document,
                let pageIndex,
                let zoomScale,
                let extractedEnabled,
                let extractedPageIndex,
                let extractedScrollMode
            ):
                PdfReaderScreen(
                    document: document,
                    initialPageIndex: pageIndex,
                    initialZoomScale: zoomScale,
                    initialExtractedTextEnabled: extractedEnabled,
                    initialExtractedTextPageIndex: extractedPageIndex,
                    initialExtractedTextScrollMode: extractedScrollMode,
                    preferences: uiState.preferences,
                    bookmarks: uiState.bookmarks,
                    onBack: { viewModel.closeReader() },
                    onPreferencesChange: { viewModel.updatePreferences($0) },
                    onOpenBookNote: { viewModel.openBookNote(document: document) },
                    onToggleBookmark: { pgIdx, pgCount in
                        viewModel.togglePdfBookmark(
                            document: document,
                            pageIndex: pgIdx,
                            pageCount: pgCount
                        )
                    },
                    onToggleExtractedTextBookmark: { secIdx, secCount, scroll in
                        viewModel.togglePdfExtractedTextBookmark(
                            document: document,
                            sectionIndex: secIdx,
                            sectionCount: secCount,
                            scrollFraction: scroll
                        )
                    },
                    onSaveProgress: { pgIdx, pgCount, zoom in
                        viewModel.savePdfProgress(
                            document: document,
                            pageIndex: pgIdx,
                            pageCount: pgCount,
                            zoomScale: zoom
                        )
                    },
                    onSaveExtractedTextState: { enabled, extIdx, scrollMode in
                        viewModel.savePdfExtractedTextState(
                            document: document,
                            extractTextEnabled: enabled,
                            extractedPageIndex: extIdx,
                            extractedScrollMode: scrollMode
                        )
                    }
                )

            case .text(
                let document,
                let initialText,
                let initialScrollFraction,
                let deleteOnDiscard,
                let editable,
                let sectionedNote,
                let initialNoteSectionTitle
            ):
                TextReaderScreen(
                    document: document,
                    initialText: initialText,
                    initialScrollFraction: initialScrollFraction,
                    deleteOnDiscard: deleteOnDiscard,
                    editable: editable,
                    sectionedNote: sectionedNote,
                    initialNoteSectionTitle: initialNoteSectionTitle,
                    preferences: uiState.preferences,
                    bookmarks: uiState.bookmarks,
                    onBack: { viewModel.closeReader() },
                    onPreferencesChange: { viewModel.updatePreferences($0) },
                    onSaveText: { text in
                        viewModel.saveTextDocument(document: document, text: text)
                    },
                    onSaveProgress: { scroll in
                        viewModel.saveTextProgress(document: document, scrollFraction: scroll)
                    },
                    onToggleBookmark: { scroll in
                        viewModel.toggleTextBookmark(document: document, scrollFraction: scroll)
                    },
                    onDiscardText: {
                        viewModel.discardTextDocument(document: document, deleteFile: deleteOnDiscard)
                    },
                    onRenameText: { name, currentText in
                        viewModel.renameTextDocument(document: document, newTitle: name, currentText: currentText)
                    },
                    onNoteSectionSelected: { title in
                        viewModel.updateLastNoteSection(noteUriString: document.uriString, sectionTitle: title)
                    },
                    onOpenBookNote: sectionedNote ? nil : {
                        viewModel.openBookNote(document: document)
                    }
                )
            }

            ReaderComfortOverlay(
                readingRuler: uiState.currentScreen != .home && uiState.preferences.readingRuler,
                readingRulerPosition: uiState.preferences.readingRulerPosition
            )
            .ignoresSafeArea()

            if let error = uiState.errorMessage {
                ZStack {
                    Color.black.opacity(0.25)
                        .ignoresSafeArea()
                        .onTapGesture { viewModel.dismissError() }
                    ErrorBanner(
                        message: error,
                        onDismiss: { viewModel.dismissError() },
                        actionLabel: error == "Please choose the folder again." ? "Choose folder" : nil,
                        onAction: error == "Please choose the folder again." ? {
                            viewModel.dismissError()
                            showFolderImporter = true
                        } : nil
                    )
                    .padding(.horizontal, 16)
                }
                .zIndex(30)
            }

            if uiState.isLoading {
                LoadingOverlay()
                    .zIndex(25)
            }

            if !uiState.zipEntriesToChoose.isEmpty {
                ZipEntryPickerDialog(
                    entries: uiState.zipEntriesToChoose,
                    onDismiss: { viewModel.dismissZipEntries() },
                    onOpenEntry: { entry in viewModel.openZipEntry(entry) }
                )
                .zIndex(26)
            }

            if showExitPrompt {
                ExitPromptDialog(
                    onDismiss: { showExitPrompt = false },
                    onExit: {
                        showExitPrompt = false
                        exit(0)
                    }
                )
                .zIndex(27)
            }
        }
        .environment(\.areadaColors, themeColors)
        .preferredColorScheme(uiState.preferences.themeMode == .dark ? .dark : (uiState.preferences.themeMode == .system ? nil : .light))
        .onAppear {
            viewModel.initialize()
            applyOrientation(uiState.preferences.orientationMode)
            UIApplication.shared.isIdleTimerDisabled = uiState.preferences.keepScreenOn
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                viewModel.initialize()
            }
        }
        .onChange(of: uiState.preferences.orientationMode) { mode in
            applyOrientation(mode)
        }
        .onChange(of: uiState.preferences.keepScreenOn) { keepOn in
            UIApplication.shared.isIdleTimerDisabled = keepOn
        }
        .sheet(isPresented: $showFolderImporter) {
            FolderPickerRepresentable { url in
                showFolderImporter = false
                if let url {
                    viewModel.addLibraryRoot(folderURL: url)
                }
            }
        }
        .sheet(isPresented: $showFileImporter) {
            DocumentPickerRepresentable { url in
                showFileImporter = false
                if let url {
                    let imported = AreadaLocalImporter.importFile(
                        from: url,
                        cacheDirectory: FileManager.default.temporaryDirectory
                    )
                    if let importedURL = imported,
                       let doc = try? DocumentResolver.resolve(fileURL: importedURL) {
                        viewModel.openDocument(document: doc, addToRecents: false)
                    } else {
                        viewModel.dismissError()
                    }
                }
            }
        }
    }

    private func initializeAndShowFolderPicker() {
        viewModel.initialize()
        showFolderImporter = true
    }

    private func applyOrientation(_ mode: ReaderOrientationMode) {
        let mask: UIInterfaceOrientationMask
        switch mode {
        case .portrait: mask = .portrait
        case .landscape: mask = .landscape
        case .followSystem: mask = .allButUpsideDown
        }
        if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
            for window in scene.windows {
                window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
        }
        _ = mask
    }
}

private struct FolderPickerRepresentable: UIViewControllerRepresentable {
    let onPick: (URL?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL?) -> Void

        init(onPick: @escaping (URL?) -> Void) {
            self.onPick = onPick
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls.first)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onPick(nil)
        }
    }
}

private struct DocumentPickerRepresentable: UIViewControllerRepresentable {
    let onPick: (URL?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let types: [UTType] = [
            .pdf, .plainText, .zip, .data,
            UTType(filenameExtension: "epub") ?? .data,
            UTType(filenameExtension: "fb2") ?? .data,
            UTType(filenameExtension: "fbz") ?? .data,
            UTType(filenameExtension: "md") ?? .plainText,
            UTType(filenameExtension: "7z") ?? .data,
            UTType(filenameExtension: "tar") ?? .data,
            UTType(filenameExtension: "gz") ?? .data,
            UTType(filenameExtension: "bz2") ?? .data,
            UTType(filenameExtension: "xz") ?? .data
        ]
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL?) -> Void

        init(onPick: @escaping (URL?) -> Void) {
            self.onPick = onPick
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls.first)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onPick(nil)
        }
    }
}
