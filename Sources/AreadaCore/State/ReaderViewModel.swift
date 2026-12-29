// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import Combine

@MainActor
public final class ReaderViewModel: ObservableObject {
    @Published public private(set) var state = ReaderUiState()
    public var onStateChange: ((ReaderUiState) -> Void)?

    private let store: ReaderStateStore
    private let cacheDirectory: URL
    private let repository: LibraryRepository

    private var initialized = false
    private var epubBookCache: [String: EpubBook] = [:]
    private var searchIndex: [LibrarySearchIndexEntry] = []
    private var searchIndexSignature: String = ""
    private var requestedSearchIndexSignature: String = ""
    private var searchIndexGeneration: Int = 0
    private var libraryAddedAtCache: [String: Int64] = [:]
    private var noteDocumentIdsCache: Set<String> = []
    private var bookNoteLinksCache: [String: BookNoteLink] = [:]
    private var lastNoteSectionCache: [String: String] = [:]
    private var bookNoteReturnScreen: ReaderScreen? = nil
    private var pendingZipAddToRecents: Bool = true
    private var textSaveSequenceByUri: [String: Int64] = [:]
    private var lastTextSaveAtByUri: [String: Int64] = [:]
    private var searchDebounceTask: Task<Void, Never>?
    private var searchIndexTask: Task<Void, Never>?
    private var folderStateCache: [String: (state: LibraryFolderState, loadedAt: Int64)] = [:]
    private var folderStateCacheOrder: [String] = []
    private let folderCacheFreshMillis: Int64 = 60_000

    public init(
        store: ReaderStateStore = .shared,
        cacheDirectory: URL? = nil,
        repository: LibraryRepository = .shared
    ) {
        self.store = store
        self.repository = repository
        if let cacheDirectory {
            self.cacheDirectory = cacheDirectory
        } else {
            let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.cacheDirectory = base
        }
    }

    private func updateState(_ mutate: (inout ReaderUiState) -> Void) {
        var copy = state
        mutate(&copy)
        state = copy
        onStateChange?(state)
    }

    // MARK: - Initialize

    public func initialize() {
        if initialized { return }
        initialized = true

        let recents = store.loadRecents()
        let preferences = store.loadPreferences()
        let progressByUri = store.loadProgress()
        let bookStatusByUri = store.loadBookStatuses()
        let bookmarks = store.loadBookmarks()
        let libraryRoots = store.loadLibraryRoots()
        let sortMode = store.loadLibrarySortMode()
        let fileFilter = store.loadLibraryFileFilter()
        let selectedHomeTabName = store.loadHomeTabName()
        let pinnedIds = store.loadPinnedLibraryItemIds()
        let addedAtById = store.loadLibraryAddedAt()
        noteDocumentIdsCache = store.loadNoteDocumentIds()
        bookNoteLinksCache = store.loadBookNoteLinks()
        lastNoteSectionCache = store.loadLastNoteSections()
        libraryAddedAtCache = addedAtById
        let pickerEntries = rootPickerEntries(roots: libraryRoots)

        if libraryRoots.isEmpty {
            clearSearchIndex()
            updateState { s in
                s.recents = recents
                s.bookmarks = bookmarks
                s.preferences = preferences
                s.progressByUri = progressByUri
                s.bookStatusByUri = bookStatusByUri
                s.bookNoteLinksByUri = bookNoteLinksCache
                s.lastNoteSectionByUri = lastNoteSectionCache
                s.libraryRoots = []
                s.libraryFolderPickerEntries = []
                s.librarySortMode = sortMode
                s.libraryFileFilter = fileFilter
                s.selectedHomeTabName = selectedHomeTabName
                s.pinnedLibraryItemIds = pinnedIds
                s.libraryAddedAtById = addedAtById
            }
            scheduleCacheCleanup()
            return
        }

        let initialRoot = libraryRoots[0]
        do {
            let loaded = try repository.loadFolder(root: initialRoot, relativePath: "")
            let prepared = prepareFolderState(
                folderState: loaded,
                sortMode: sortMode,
                pinnedIds: pinnedIds,
                addedAtById: addedAtById,
                progressByUri: progressByUri,
                recents: recents,
                bookStatusByUri: bookStatusByUri
            )
            cacheFolderState(root: initialRoot, folderState: prepared)
            updateState { s in
                s.recents = recents
                s.bookmarks = bookmarks
                s.preferences = preferences
                s.progressByUri = progressByUri
                s.bookStatusByUri = bookStatusByUri
                s.bookNoteLinksByUri = bookNoteLinksCache
                s.lastNoteSectionByUri = lastNoteSectionCache
                s.libraryRoots = libraryRoots
                s.libraryFolderPickerEntries = rootPickerEntries(roots: libraryRoots)
                s.selectedRootUriString = initialRoot.treeUriString
                s.currentRelativePath = prepared.currentRelativePath
                s.currentPathSegments = prepared.pathSegments
                s.currentFolders = prepared.folders
                s.currentBooks = prepared.books
                s.librarySortMode = sortMode
                s.libraryFileFilter = fileFilter
                s.selectedHomeTabName = selectedHomeTabName
                s.pinnedLibraryItemIds = pinnedIds
                s.libraryAddedAtById = libraryAddedAtCache
            }
            rebuildSearchIndex(roots: libraryRoots)
            scheduleCacheCleanup()
        } catch {
            updateState { s in
                s.recents = recents
                s.bookmarks = bookmarks
                s.preferences = preferences
                s.progressByUri = progressByUri
                s.bookStatusByUri = bookStatusByUri
                s.bookNoteLinksByUri = bookNoteLinksCache
                s.lastNoteSectionByUri = lastNoteSectionCache
                s.libraryRoots = libraryRoots
                s.libraryFolderPickerEntries = pickerEntries
                s.selectedRootUriString = initialRoot.treeUriString
                s.librarySortMode = sortMode
                s.libraryFileFilter = fileFilter
                s.selectedHomeTabName = selectedHomeTabName
                s.pinnedLibraryItemIds = pinnedIds
                s.libraryAddedAtById = addedAtById
                s.errorMessage = "Please choose the folder again."
            }
            rebuildSearchIndex(roots: libraryRoots)
            scheduleCacheCleanup()
            cleanupOrphanedEntries()
        }
    }

    // MARK: - Library Root & Folder Navigation

    public func addLibraryRoot(folderURL: URL) {
        updateState { s in
            s.isLoading = true
            s.errorMessage = nil
        }
        do {
            let resolvedRoot = try repository.resolveRoot(folderURL: folderURL)
            let existingRoots = state.libraryRoots
            let updatedRoots = [resolvedRoot] + existingRoots.filter { $0.treeUriString != resolvedRoot.treeUriString }
            store.saveLibraryRoots(updatedRoots)
            let loaded = try repository.loadFolder(root: resolvedRoot, relativePath: "")
            let prepared = prepareFolderState(
                folderState: loaded,
                sortMode: state.librarySortMode,
                pinnedIds: state.pinnedLibraryItemIds,
                addedAtById: state.libraryAddedAtById
            )
            cacheFolderState(root: resolvedRoot, folderState: prepared)
            updateState { s in
                s.isLoading = false
                s.libraryRoots = updatedRoots
                s.libraryFolderPickerEntries = rootPickerEntries(roots: updatedRoots)
                s.selectedRootUriString = resolvedRoot.treeUriString
                s.currentRelativePath = prepared.currentRelativePath
                s.currentPathSegments = prepared.pathSegments
                s.currentFolders = prepared.folders
                s.currentBooks = prepared.books
                s.libraryAddedAtById = libraryAddedAtCache
                s.errorMessage = nil
            }
            markSearchIndexDirty(roots: updatedRoots)
        } catch {
            updateState { s in
                s.isLoading = false
                s.errorMessage = readableErrorDisplayMessage(error, fallback: "Unable to open that folder.")
            }
        }
    }

    public func selectLibraryRoot(_ root: LibraryRoot) {
        loadLibraryFolder(root: root, relativePath: "")
    }

    public func openLibraryFolder(_ relativePath: String) {
        guard let root = currentRoot() else { return }
        if state.currentRelativePath == relativePath { return }
        loadLibraryFolder(root: root, relativePath: relativePath)
    }

    public func openLibraryPickerEntry(_ entry: LibraryFolderPickerEntry) {
        if entry.rootUriString == state.selectedRootUriString && entry.relativePath == state.currentRelativePath {
            return
        }
        guard let root = state.libraryRoots.first(where: { $0.treeUriString == entry.rootUriString }) else {
            updateState { $0.errorMessage = "That folder is no longer available." }
            return
        }
        loadLibraryFolder(root: root, relativePath: entry.relativePath)
    }

    public func refreshCurrentFolder(showLoading: Bool = false) {
        guard initialized, !state.isLoading, state.currentScreen == .home, !state.libraryRoots.isEmpty else {
            return
        }
        guard let root = currentRoot() else { return }
        if showLoading {
            clearFolderStateCache()
        }
        loadLibraryFolder(
            root: root,
            relativePath: state.currentRelativePath,
            showLoading: showLoading,
            useCache: !showLoading
        )
        markSearchIndexDirty(roots: state.libraryRoots)
        cleanupOrphanedEntries()
    }

    private func loadLibraryFolder(
        root: LibraryRoot,
        relativePath: String,
        showLoading: Bool = true,
        useCache: Bool = true
    ) {
        let cachedEntry = useCache ? cachedFolderState(root: root, relativePath: relativePath) : nil
        let cachedFolder = cachedEntry?.state
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000.0)
        let shouldRefresh = cachedEntry.map { nowMs - $0.loadedAt > folderCacheFreshMillis } ?? false

        if let cachedFolder {
            updateState { s in
                s.isLoading = false
                s.selectedRootUriString = root.treeUriString
                s.currentRelativePath = cachedFolder.currentRelativePath
                s.currentPathSegments = cachedFolder.pathSegments
                s.currentFolders = cachedFolder.folders
                s.currentBooks = cachedFolder.books
                s.libraryFolderPickerEntries = rootPickerEntries(roots: s.libraryRoots)
                s.libraryAddedAtById = libraryAddedAtCache
                s.errorMessage = nil
            }
            if !shouldRefresh { return }
        }

        if showLoading && cachedFolder == nil {
            updateState { s in
                s.isLoading = true
                s.errorMessage = nil
            }
        }

        do {
            let loaded = try repository.loadFolder(root: root, relativePath: relativePath)
            let prepared = prepareFolderState(
                folderState: loaded,
                sortMode: state.librarySortMode,
                pinnedIds: state.pinnedLibraryItemIds,
                addedAtById: state.libraryAddedAtById
            )
            cacheFolderState(root: root, folderState: prepared)
            updateState { s in
                if (cachedFolder != nil || !showLoading)
                    && s.selectedRootUriString == root.treeUriString
                    && s.currentRelativePath == prepared.currentRelativePath
                    && sameLibraryFolders(s.currentFolders, prepared.folders)
                    && sameLibraryBooks(s.currentBooks, prepared.books) {
                    s.isLoading = false
                    return
                }
                s.isLoading = false
                s.selectedRootUriString = root.treeUriString
                s.currentRelativePath = prepared.currentRelativePath
                s.currentPathSegments = prepared.pathSegments
                s.currentFolders = prepared.folders
                s.currentBooks = prepared.books
                s.libraryFolderPickerEntries = rootPickerEntries(roots: s.libraryRoots)
                s.libraryAddedAtById = libraryAddedAtCache
                s.errorMessage = nil
            }
        } catch {
            updateState { s in
                s.isLoading = false
                s.errorMessage = readableErrorDisplayMessage(error, fallback: "Unable to open that folder.")
            }
        }
    }

    public func goBackInLibrary() -> Bool {
        guard let root = currentRoot() else { return false }
        if state.currentRelativePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return false
        }
        let parentPath: String
        if let slash = state.currentRelativePath.lastIndex(of: "/") {
            parentPath = String(state.currentRelativePath[..<slash])
        } else {
            parentPath = ""
        }
        loadLibraryFolder(root: root, relativePath: parentPath)
        return true
    }

    public func removeLibraryRoot(_ root: LibraryRoot) {
        let previousState = state
        let updatedRoots = previousState.libraryRoots.filter { $0.treeUriString != root.treeUriString }
        let removedPrefix = "\(root.treeUriString)::"
        let updatedPinnedIds = previousState.pinnedLibraryItemIds.filter { id in
            id != root.treeUriString && !id.hasPrefix(removedPrefix) && !id.hasPrefix(root.treeUriString)
        }
        let updatedAddedAt = previousState.libraryAddedAtById.filter { key, _ in
            key != root.treeUriString && !key.hasPrefix(removedPrefix) && !key.hasPrefix(root.treeUriString)
        }

        updateState { s in
            s.isLoading = true
            s.errorMessage = nil
        }
        store.saveLibraryRoots(updatedRoots)
        store.savePinnedLibraryItemIds(Set(updatedPinnedIds))
        store.saveLibraryAddedAt(updatedAddedAt)
        removeCachedRoot(root.treeUriString)

        if updatedRoots.isEmpty {
            clearSearchIndex()
            updateState { s in
                s.isLoading = false
                s.libraryRoots = []
                s.libraryFolderPickerEntries = []
                s.selectedRootUriString = nil
                s.currentRelativePath = ""
                s.currentPathSegments = []
                s.currentFolders = []
                s.currentBooks = []
                s.pinnedLibraryItemIds = Set(updatedPinnedIds)
                s.libraryAddedAtById = updatedAddedAt
                s.errorMessage = nil
            }
            return
        }

        let nextRoot: LibraryRoot
        if let kept = updatedRoots.first(where: { $0.treeUriString == previousState.selectedRootUriString }) {
            nextRoot = kept
        } else {
            nextRoot = updatedRoots[0]
        }
        let nextRelativePath = nextRoot.treeUriString == previousState.selectedRootUriString
            ? previousState.currentRelativePath
            : ""

        do {
            let loaded = try repository.loadFolder(root: nextRoot, relativePath: nextRelativePath)
            let prepared = prepareFolderState(
                folderState: loaded,
                sortMode: previousState.librarySortMode,
                pinnedIds: Set(updatedPinnedIds),
                addedAtById: updatedAddedAt
            )
            cacheFolderState(root: nextRoot, folderState: prepared)
            updateState { s in
                s.isLoading = false
                s.libraryRoots = updatedRoots
                s.libraryFolderPickerEntries = rootPickerEntries(roots: updatedRoots)
                s.selectedRootUriString = nextRoot.treeUriString
                s.currentRelativePath = prepared.currentRelativePath
                s.currentPathSegments = prepared.pathSegments
                s.currentFolders = prepared.folders
                s.currentBooks = prepared.books
                s.pinnedLibraryItemIds = Set(updatedPinnedIds)
                s.libraryAddedAtById = libraryAddedAtCache
                s.errorMessage = nil
            }
            markSearchIndexDirty(roots: updatedRoots)
        } catch {
            updateState { s in
                s.isLoading = false
                s.libraryRoots = updatedRoots
                s.libraryFolderPickerEntries = rootPickerEntries(roots: updatedRoots)
                s.selectedRootUriString = nextRoot.treeUriString
                s.currentRelativePath = ""
                s.currentPathSegments = []
                s.currentFolders = []
                s.currentBooks = []
                s.pinnedLibraryItemIds = Set(updatedPinnedIds)
                s.libraryAddedAtById = updatedAddedAt
                s.errorMessage = readableErrorDisplayMessage(error, fallback: "Unable to open that folder.")
            }
            markSearchIndexDirty(roots: updatedRoots)
        }
    }

    // MARK: - Library CRUD & Pin Operations

    public func deleteLibraryFolder(_ folder: LibraryFolderEntry) {
        guard let root = currentRoot() else { return }
        updateState { s in
            s.isLoading = true
            s.errorMessage = nil
        }
        let deleted = repository.deleteFolder(root: root, relativePath: folder.relativePath)
        if !deleted {
            updateState { s in
                s.isLoading = false
                s.errorMessage = "Unable to delete that folder."
            }
            return
        }
        clearFolderStateCache()
        reloadCurrentLibraryFolder()
        markSearchIndexDirty(roots: state.libraryRoots)
    }

    public func deleteLibraryBook(_ book: LibraryBookEntry) {
        updateState { s in
            s.isLoading = true
            s.errorMessage = nil
        }
        let deleted = repository.deleteBook(uriString: book.uriString)
        if !deleted {
            updateState { s in
                s.isLoading = false
                s.errorMessage = "Unable to delete that book."
            }
            return
        }
        let updatedRecents = state.recents.filter { $0.uriString != book.uriString }
        let updatedProgress = state.progressByUri.filter { $0.key != book.uriString }
        let updatedBookmarks = state.bookmarks.filter { $0.uriString != book.uriString }
        let updatedNoteDocIds = noteDocumentIdsCache.filter { $0 != book.uriString }
        let updatedBookNoteLinks = state.bookNoteLinksByUri.filter { key, value in
            key != book.uriString && value.noteUriString != book.uriString
        }
        let updatedLastSections = state.lastNoteSectionByUri.filter { $0.key != book.uriString }
        noteDocumentIdsCache = updatedNoteDocIds
        bookNoteLinksCache = updatedBookNoteLinks
        lastNoteSectionCache = updatedLastSections

        store.saveRecents(updatedRecents)
        store.saveProgress(updatedProgress)
        store.saveBookmarks(updatedBookmarks)
        store.saveNoteDocumentIds(updatedNoteDocIds)
        store.saveBookNoteLinks(updatedBookNoteLinks)
        store.saveLastNoteSections(updatedLastSections)

        updateState { s in
            s.isLoading = false
            s.recents = updatedRecents
            s.progressByUri = updatedProgress
            s.bookmarks = updatedBookmarks
            s.bookNoteLinksByUri = updatedBookNoteLinks
            s.lastNoteSectionByUri = updatedLastSections
        }
        clearFolderStateCache()
        reloadCurrentLibraryFolder()
        markSearchIndexDirty(roots: state.libraryRoots)
    }

    public func renameLibraryFolder(_ folder: LibraryFolderEntry, newName: String) {
        guard let root = currentRoot() else { return }
        updateState { s in
            s.isLoading = true
            s.errorMessage = nil
        }
        let renamed = repository.renameFolder(root: root, relativePath: folder.relativePath, newName: newName)
        if !renamed {
            updateState { s in
                s.isLoading = false
                s.errorMessage = "Unable to rename that folder."
            }
            return
        }
        clearFolderStateCache()
        reloadCurrentLibraryFolder()
        markSearchIndexDirty(roots: state.libraryRoots)
    }

    public func renameLibraryBook(_ book: LibraryBookEntry, newTitle: String) {
        let root = currentRoot()
        let relPath = state.currentRelativePath
        updateState { s in
            s.isLoading = true
            s.errorMessage = nil
        }
        let renamed = repository.renameBook(root: root, relativePath: relPath, book: book, newTitle: newTitle)
        if !renamed {
            updateState { s in
                s.isLoading = false
                s.errorMessage = "Unable to rename that book."
            }
            return
        }
        clearFolderStateCache()
        reloadCurrentLibraryFolder()
        markSearchIndexDirty(roots: state.libraryRoots)
    }

    public func togglePinFolder(_ folder: LibraryFolderEntry) {
        togglePinnedItem(folder.id)
    }

    public func togglePinBook(_ book: LibraryBookEntry) {
        togglePinnedItem(book.id)
    }

    public func togglePinDocument(_ uriString: String) {
        guard !uriString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        togglePinnedItem(uriString)
    }

    private func togglePinnedItem(_ itemId: String) {
        let updatedPinnedIds: Set<String>
        if state.pinnedLibraryItemIds.contains(itemId) {
            updatedPinnedIds = state.pinnedLibraryItemIds.subtracting([itemId])
        } else {
            updatedPinnedIds = state.pinnedLibraryItemIds.union([itemId])
        }
        updateState { s in
            s.pinnedLibraryItemIds = updatedPinnedIds
        }
        store.savePinnedLibraryItemIds(updatedPinnedIds)
        clearFolderStateCache()
        reloadCurrentLibraryFolder()
    }

    // MARK: - Sort, Filter, Search, Tabs, Status

    public func updateLibrarySortMode(_ sortMode: LibrarySortMode) {
        clearFolderStateCache()
        updateState { s in
            s.librarySortMode = sortMode
        }
        store.saveLibrarySortMode(sortMode)
        reloadCurrentLibraryFolder()
    }

    public func updateLibraryFileFilter(_ filter: LibraryFileFilter) {
        let roots = state.libraryRoots
        updateState { s in
            s.libraryFileFilter = filter
        }
        store.saveLibraryFileFilter(filter)
        if filter.documentTypes != nil
            && !roots.isEmpty
            && (searchIndex.isEmpty || searchIndexSignature != roots.libraryRootSignature()) {
            rebuildSearchIndex(roots: roots)
        }
    }

    public func updateHomeTab(_ tabName: String) {
        guard !tabName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        updateState { s in
            s.selectedHomeTabName = tabName
        }
        store.saveHomeTabName(tabName)
        if tabName == "Reading" {
            cleanupOrphanedEntries()
        }
    }

    public func updateBookStatus(uriString: String, status: BookStatus) {
        guard !uriString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        var updated = state.bookStatusByUri
        updated[uriString] = status
        updateState { s in
            s.bookStatusByUri = updated
        }
        store.saveBookStatuses(updated)
    }

    public func updatePreferences(_ preferences: ReaderPreferences) {
        let sanitized = sanitizeReaderPreferences(preferences)
        updateState { s in
            s.preferences = sanitized
        }
        store.savePreferences(sanitized)
    }

    public func updateLastNoteSection(noteUriString: String, sectionTitle: String) {
        guard !noteUriString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !sectionTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        var updated = state.lastNoteSectionByUri
        updated[noteUriString] = sectionTitle
        lastNoteSectionCache = updated
        updateState { s in
            s.lastNoteSectionByUri = updated
        }
        store.saveLastNoteSections(updated)
    }

    // MARK: - Search

    public func updateSearchQuery(_ query: String) {
        let cleanQuery = String(query.prefix(80))
        searchDebounceTask?.cancel()

        if cleanQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            updateState { s in
                s.searchQuery = ""
                s.searchResults = []
                s.isSearching = false
            }
            return
        }

        let roots = state.libraryRoots
        let freshIndex = searchIndexSignature == roots.libraryRootSignature()
        if !freshIndex && searchIndex.isEmpty {
            rebuildSearchIndex(roots: roots)
        }

        updateState { s in
            s.searchQuery = cleanQuery
            s.isSearching = !freshIndex && searchIndex.isEmpty
        }

        searchDebounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 35_000_000)
            guard !Task.isCancelled, let self else { return }
            let results = LibrarySearch.filterSearchIndex(self.searchIndex, query: cleanQuery)
            if self.state.searchQuery == cleanQuery {
                self.updateState { s in
                    s.searchResults = results
                    s.isSearching = self.searchIndex.isEmpty && results.isEmpty
                }
            }
        }
    }

    private func rebuildSearchIndex(roots: [LibraryRoot], force: Bool = false) {
        let signature = roots.libraryRootSignature()
        if roots.isEmpty {
            clearSearchIndex()
            updateState { s in
                s.searchResults = []
                s.isSearching = false
            }
            return
        }
        if !force && searchIndexSignature == signature && !searchIndex.isEmpty {
            let currentQuery = state.searchQuery
            let currentResults = LibrarySearch.filterSearchIndex(searchIndex, query: currentQuery)
            let folderTypes = folderDocumentTypesById(searchIndex)
            updateState { s in
                s.folderDocumentTypesById = folderTypes
                if s.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    s.isSearching = false
                } else {
                    s.searchResults = currentResults
                    s.isSearching = false
                }
            }
            return
        }
        let generation = searchIndexGeneration + 1
        searchIndexGeneration = generation
        requestedSearchIndexSignature = signature
        searchIndexTask?.cancel()
        let rebuilt = LibrarySearch.buildSearchIndex(roots: roots)
        guard searchIndexGeneration == generation, requestedSearchIndexSignature == signature else { return }
        let folderTypes = folderDocumentTypesById(rebuilt)
        searchIndex = rebuilt
        searchIndexSignature = signature
        let currentQuery = state.searchQuery
        let currentResults = LibrarySearch.filterSearchIndex(rebuilt, query: currentQuery)
        updateState { s in
            s.folderDocumentTypesById = folderTypes
            if s.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                s.isSearching = false
            } else {
                s.searchResults = currentResults
                s.isSearching = false
            }
        }
    }

    private func clearSearchIndex() {
        searchIndexTask?.cancel()
        searchIndexGeneration += 1
        searchIndex = []
        searchIndexSignature = ""
        requestedSearchIndexSignature = ""
        updateState { s in
            s.folderDocumentTypesById = [:]
        }
    }

    private func markSearchIndexDirty(roots: [LibraryRoot]) {
        rebuildSearchIndex(roots: roots, force: true)
    }

    public func openSearchResult(_ result: LibrarySearchResult) {
        updateState { s in
            s.searchQuery = ""
            s.searchResults = []
            s.isSearching = false
        }
        switch result.type {
        case .folder:
            guard let root = state.libraryRoots.first(where: { $0.treeUriString == result.rootUriString }) else {
                return
            }
            loadLibraryFolder(root: root, relativePath: result.relativePath)
        case .book:
            guard let uriString = result.uriString, let type = result.documentType else { return }
            let doc = ReaderDocument(uriString: uriString, title: result.title, type: type)
            openDocument(document: doc)
        }
    }

    // MARK: - Opening Documents

    public func openLibraryBook(_ book: LibraryBookEntry) {
        let doc = ReaderDocument(uriString: book.uriString, title: book.title, type: book.type)
        openDocument(document: doc)
    }

    public func openDocument(
        document initialDocument: ReaderDocument,
        addToRecents: Bool = true,
        initialProgressOverride: ReadingProgress? = nil
    ) {
        updateState { s in
            s.isLoading = true
            s.errorMessage = nil
        }

        do {
            let document: ReaderDocument
            if parseZipBookUriString(initialDocument.uriString) != nil {
                guard let ref = parseZipBookUriString(initialDocument.uriString),
                      let archiveURL = URL(string: ref.archiveUriString) else {
                    throw DocumentResolverError.unsupportedFileType
                }
                let entries = try ZipBookContainer.listSupportedEntries(archiveURL: archiveURL)
                guard let entry = entries.first(where: { $0.entryName == ref.entryName }) else {
                    throw ArchiveContainerError.extractFailed("Could not open selected file from ZIP.")
                }
                document = try ZipBookContainer.extractEntry(entry: entry, cacheDirectory: cacheDirectory)
            } else if parseArchiveBookUriString(initialDocument.uriString) != nil {
                guard let ref = parseArchiveBookUriString(initialDocument.uriString),
                      let archiveURL = URL(string: ref.archiveUriString) else {
                    throw DocumentResolverError.unsupportedFileType
                }
                let entries = try ArchiveBookContainer.listSupportedEntries(archiveURL: archiveURL)
                guard let entry = entries.first(where: { $0.entryName == ref.entryName }) else {
                    throw ArchiveContainerError.extractFailed("Could not open selected file from archive.")
                }
                document = try ArchiveBookContainer.extractEntry(entry: entry, cacheDirectory: cacheDirectory)
            } else if initialDocument.type == .zip {
                guard let url = initialDocument.fileURL else {
                    throw ArchiveContainerError.openFailed("Could not open ZIP file.")
                }
                let entries = try ZipBookContainer.listSupportedEntries(archiveURL: url)
                if entries.isEmpty {
                    throw ArchiveContainerError.extractFailed("No supported books found in this archive.")
                } else if entries.count == 1 {
                    document = try ZipBookContainer.extractEntry(entry: entries[0], cacheDirectory: cacheDirectory)
                } else {
                    pendingZipAddToRecents = addToRecents
                    updateState { s in
                        s.isLoading = false
                        s.zipEntriesToChoose = entries
                        s.errorMessage = nil
                    }
                    return
                }
            } else if initialDocument.type == .archive {
                guard let url = initialDocument.fileURL else {
                    throw ArchiveContainerError.openFailed("Could not open archive file.")
                }
                let entries = try ArchiveBookContainer.listSupportedEntries(archiveURL: url)
                if entries.isEmpty {
                    throw ArchiveContainerError.extractFailed("No supported books found in this archive.")
                } else if entries.count == 1 {
                    document = try ArchiveBookContainer.extractEntry(entry: entries[0], cacheDirectory: cacheDirectory)
                } else {
                    pendingZipAddToRecents = addToRecents
                    updateState { s in
                        s.isLoading = false
                        s.zipEntriesToChoose = entries
                        s.errorMessage = nil
                    }
                    return
                }
            } else {
                document = initialDocument
            }

            let savedProgress = initialProgressOverride ?? state.progressByUri[document.uriString]

            let screen: ReaderScreen
            switch document.type {
            case .epub:
                guard let url = document.fileURL else { throw EpubEngineError.unableToRead }
                let book: EpubBook
                if let cached = epubBookCache[document.uriString], EpubEngine.isCacheUsable(cached) {
                    book = cached
                } else {
                    let parsed = try EpubEngine.parse(archiveURL: url, cacheDirectory: cacheDirectory, fallbackTitle: document.title)
                    epubBookCache[document.uriString] = parsed
                    trimEpubCache()
                    book = parsed
                }
                let maxIdx = max(book.chapters.count - 1, 0)
                let chIdx = savedProgress.map { min(max($0.epubChapterIndex, 0), maxIdx) } ?? 0
                let scroll = savedProgress.map { min(max($0.epubScrollFraction, 0), 1) } ?? 0
                screen = .epub(document: document, book: book, initialChapterIndex: chIdx, initialScrollFraction: scroll)

            case .pdf:
                screen = .pdf(
                    document: document,
                    initialPageIndex: max(savedProgress?.pdfPageIndex ?? 0, 0),
                    initialZoomScale: min(max(savedProgress?.pdfZoomScale ?? 1, 1), 5),
                    initialExtractedTextEnabled: savedProgress?.pdfExtractedTextEnabled ?? false,
                    initialExtractedTextPageIndex: max(savedProgress?.pdfExtractedTextPageIndex ?? 0, 0),
                    initialExtractedTextScrollMode: savedProgress?.pdfExtractedTextScrollMode ?? false
                )

            case .txt:
                let content = repository.readTextLikeDocumentContent(document)
                var titledDoc = document
                if let title = content.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
                    titledDoc.title = title
                }
                screen = .text(
                    document: titledDoc,
                    initialText: content.text,
                    initialScrollFraction: min(max(savedProgress?.txtScrollFraction ?? 0, 0), 1),
                    deleteOnDiscard: false,
                    editable: true,
                    sectionedNote: noteDocumentIdsCache.contains(document.uriString),
                    initialNoteSectionTitle: lastNoteSectionCache[document.uriString]
                )

            case .fb2:
                guard let url = document.fileURL else { throw Fb2EngineError.unreadable }
                let fb2Book = try Fb2Engine.parse(url: url, fallbackTitle: document.title)
                var titledDoc = document
                if let author = fb2Book.author?.trimmingCharacters(in: .whitespacesAndNewlines), !author.isEmpty {
                    titledDoc.title = "\(author) - \(fb2Book.title)"
                } else if !fb2Book.title.isEmpty && fb2Book.title != document.title {
                    titledDoc.title = fb2Book.title
                }
                let maxIdx = max(fb2Book.chapters.count - 1, 0)
                let chIdx = savedProgress.map { min(max($0.epubChapterIndex, 0), maxIdx) } ?? 0
                let scroll = savedProgress.map { min(max($0.epubScrollFraction, 0), 1) } ?? 0
                screen = .fb2(document: titledDoc, book: fb2Book, initialChapterIndex: chIdx, initialScrollFraction: scroll)

            case .markdown:
                guard let url = document.fileURL else { throw EpubEngineError.unableToRead }
                let mdBook = try MarkdownEngine.parse(url: url, fallbackTitle: document.title)
                screen = .markdown(
                    document: document,
                    book: mdBook,
                    initialChapterIndex: 0,
                    initialScrollFraction: min(max(savedProgress?.epubScrollFraction ?? 0, 0), 1)
                )

            case .zip, .archive:
                throw ArchiveContainerError.openFailed("Could not open ZIP file.")
            }

            let updatedRecents: [RecentDocument]
            if addToRecents {
                updatedRecents = RecentReadingActions.updatedForOpen(recents: state.recents, document: document)
                store.saveRecents(updatedRecents)
            } else {
                updatedRecents = state.recents
            }

            updateState { s in
                s.isLoading = false
                s.recents = updatedRecents
                s.currentScreen = screen
                s.zipEntriesToChoose = []
                s.errorMessage = nil
            }
        } catch {
            let currentUri = initialDocument.uriString
            let prev = state
            let updatedRecents = prev.recents.filter { $0.uriString != currentUri }
            let updatedProgress = prev.progressByUri.filter { $0.key != currentUri }
            let updatedBookmarks = prev.bookmarks.filter { $0.uriString != currentUri }
            let updatedStatuses = prev.bookStatusByUri.filter { $0.key != currentUri }
            if updatedRecents.count != prev.recents.count
                || updatedBookmarks.count != prev.bookmarks.count
                || updatedProgress.count != prev.progressByUri.count {
                store.saveRecents(updatedRecents)
                store.saveProgress(updatedProgress)
                store.saveBookmarks(updatedBookmarks)
                store.saveBookStatuses(updatedStatuses)
                updateState { s in
                    s.recents = updatedRecents
                    s.progressByUri = updatedProgress
                    s.bookmarks = updatedBookmarks
                    s.bookStatusByUri = updatedStatuses
                }
            }
            updateState { s in
                s.isLoading = false
                s.errorMessage = readableErrorDisplayMessage(error, fallback: "Unable to open that file.")
            }
        }
    }

    public func openZipEntry(_ entry: ZipBookEntry) {
        updateState { s in
            s.zipEntriesToChoose = []
        }
        let doc = ReaderDocument(uriString: entry.uriString, title: entry.title, type: entry.type)
        openDocument(document: doc, addToRecents: pendingZipAddToRecents)
        pendingZipAddToRecents = true
    }

    public func dismissZipEntries() {
        pendingZipAddToRecents = true
        updateState { s in
            s.zipEntriesToChoose = []
        }
    }

    public func reopenRecent(_ recent: RecentDocument) {
        let doc = ReaderDocument(uriString: recent.uriString, title: recent.title, type: recent.type)
        openDocument(document: doc)
    }

    public func closeReader() {
        let returnScreen = bookNoteReturnScreen
        let current = state.currentScreen
        if let returnScreen, case .text(_, _, _, _, _, let sectionedNote, _) = current, sectionedNote {
            bookNoteReturnScreen = nil
            updateState { s in
                s.currentScreen = returnScreen.withLatestProgress(s.progressByUri)
            }
            return
        }
        bookNoteReturnScreen = nil
        updateState { s in
            s.currentScreen = .home
        }
        scheduleCacheCleanup()
    }

    public func dismissError() {
        updateState { s in
            s.errorMessage = nil
        }
    }

    public func openPdfExtractedText(
        document: ReaderDocument,
        sectionIndex: Int = 0,
        scrollFraction: Float = 0
    ) {
        let existing = state.progressByUri[document.uriString]
        var progress = existing ?? ReadingProgress(uriString: document.uriString, type: .pdf)
        progress.pdfExtractedTextEnabled = true
        progress.pdfExtractedTextSectionIndex = max(sectionIndex, 0)
        progress.pdfExtractedTextScrollFraction = min(max(scrollFraction, 0), 1)
        saveProgress(progress)
        updateState { s in
            s.currentScreen = .pdf(
                document: document,
                initialPageIndex: max(progress.pdfPageIndex, 0),
                initialZoomScale: min(max(progress.pdfZoomScale, 1), 5),
                initialExtractedTextEnabled: true,
                initialExtractedTextPageIndex: max(progress.pdfExtractedTextPageIndex, 0),
                initialExtractedTextScrollMode: progress.pdfExtractedTextScrollMode
            )
        }
    }

    // MARK: - Bookmarks & Recents

    public func removeBookmark(_ bookmark: ReadingBookmark) {
        let updated = state.bookmarks.filter { $0.id != bookmark.id }
        updateState { s in
            s.bookmarks = updated
        }
        store.saveBookmarks(updated)
    }

    public func renameBookmark(_ bookmark: ReadingBookmark, newName: String) {
        let updated = state.bookmarks.map { bm in
            bm.id == bookmark.id ? ReadingBookmarkActions.renameBookmark(bm, newName: newName) : bm
        }
        updateState { s in
            s.bookmarks = updated
        }
        store.saveBookmarks(updated)
    }

    public func openBookmark(_ bookmark: ReadingBookmark) {
        let doc = ReaderDocument(uriString: bookmark.uriString, title: bookmark.title, type: bookmark.type)
        if bookmark.type == .pdf && bookmark.pdfExtractedTextSectionCount > 0 {
            openDocument(
                document: doc,
                initialProgressOverride: ReadingBookmarkActions.toProgress(bookmark: bookmark)
            )
            openPdfExtractedText(
                document: doc,
                sectionIndex: bookmark.pdfExtractedTextSectionIndex,
                scrollFraction: bookmark.pdfExtractedTextScrollFraction
            )
        } else {
            openDocument(
                document: doc,
                initialProgressOverride: ReadingBookmarkActions.toProgress(bookmark: bookmark)
            )
        }
    }

    public func toggleEpubBookmark(
        document: ReaderDocument,
        chapterIndex: Int,
        chapterCount: Int,
        scrollFraction: Float,
        chapterTitle: String
    ) {
        let bm = ReadingBookmarkActions.createEpubBookmark(
            document: document,
            chapterIndex: chapterIndex,
            chapterCount: chapterCount,
            scrollFraction: scrollFraction,
            chapterTitle: chapterTitle
        )
        toggleBookmark(bm)
    }

    public func togglePdfBookmark(
        document: ReaderDocument,
        pageIndex: Int,
        pageCount: Int
    ) {
        let bm = ReadingBookmarkActions.createPdfBookmark(
            document: document,
            pageIndex: pageIndex,
            pageCount: pageCount
        )
        toggleBookmark(bm)
    }

    public func togglePdfExtractedTextBookmark(
        document: ReaderDocument,
        sectionIndex: Int,
        sectionCount: Int,
        scrollFraction: Float
    ) {
        let bm = ReadingBookmarkActions.createPdfExtractedTextBookmark(
            document: document,
            sectionIndex: sectionIndex,
            sectionCount: sectionCount,
            scrollFraction: scrollFraction
        )
        toggleBookmark(bm)
    }

    public func toggleTextBookmark(
        document: ReaderDocument,
        scrollFraction: Float
    ) {
        let bm = ReadingBookmarkActions.createTextBookmark(
            document: document,
            scrollFraction: scrollFraction
        )
        toggleBookmark(bm)
    }

    private func toggleBookmark(_ bookmark: ReadingBookmark) {
        let updated = ReadingBookmarkActions.toggled(bookmarks: state.bookmarks, bookmark: bookmark)
        updateState { s in
            s.bookmarks = updated
        }
        store.saveBookmarks(updated)
    }

    public func moveBookmark(_ bookmark: ReadingBookmark, offset: Int) {
        let updated = ReadingBookmarkActions.moved(bookmarks: state.bookmarks, bookmark: bookmark, offset: offset)
        if updated == state.bookmarks { return }
        updateState { s in
            s.bookmarks = updated
        }
        store.saveBookmarks(updated)
    }

    public func removeRecent(_ recent: RecentDocument) {
        let updated = RecentReadingActions.removed(
            recents: state.recents,
            progressByUri: state.progressByUri,
            uriString: recent.uriString
        )
        updateState { s in
            s.recents = updated.recents
            s.progressByUri = updated.progressByUri
        }
        store.saveRecents(updated.recents)
        store.saveProgress(updated.progressByUri)
    }

    public func moveRecent(_ recent: RecentDocument, offset: Int) {
        let updated = RecentReadingActions.moved(recents: state.recents, recent: recent, offset: offset)
        if updated == state.recents { return }
        updateState { s in
            s.recents = updated
        }
        store.saveRecents(updated)
    }

    // MARK: - Progress Saving

    public func saveEpubProgress(
        document: ReaderDocument,
        chapterIndex: Int,
        chapterCount: Int,
        scrollFraction: Float
    ) {
        saveProgress(
            ReadingProgress(
                uriString: document.uriString,
                type: document.type,
                epubChapterIndex: max(chapterIndex, 0),
                epubChapterCount: max(chapterCount, 0),
                epubScrollFraction: min(max(scrollFraction, 0), 1)
            )
        )
    }

    public func savePdfProgress(
        document: ReaderDocument,
        pageIndex: Int,
        pageCount: Int,
        zoomScale: Float
    ) {
        let existing = state.progressByUri[document.uriString]
        saveProgress(
            ReadingProgress(
                uriString: document.uriString,
                type: document.type,
                pdfPageIndex: max(pageIndex, 0),
                pdfPageCount: max(pageCount, 0),
                pdfZoomScale: min(max(zoomScale, 1), 5),
                pdfExtractedTextEnabled: existing?.pdfExtractedTextEnabled ?? false,
                pdfExtractedTextPageIndex: existing?.pdfExtractedTextPageIndex ?? 0,
                pdfExtractedTextScrollMode: existing?.pdfExtractedTextScrollMode ?? false,
                pdfExtractedTextSectionIndex: existing?.pdfExtractedTextSectionIndex ?? 0,
                pdfExtractedTextSectionCount: existing?.pdfExtractedTextSectionCount ?? 0,
                pdfExtractedTextScrollFraction: existing?.pdfExtractedTextScrollFraction ?? 0
            )
        )
    }

    public func savePdfExtractedTextState(
        document: ReaderDocument,
        extractTextEnabled: Bool,
        extractedPageIndex: Int,
        extractedScrollMode: Bool = false,
        sectionIndex: Int = 0,
        sectionCount: Int = 0,
        scrollFraction: Float = 0
    ) {
        let existing = state.progressByUri[document.uriString] ?? ReadingProgress(uriString: document.uriString, type: .pdf)
        var updated = existing
        updated.pdfExtractedTextEnabled = extractTextEnabled
        updated.pdfExtractedTextPageIndex = max(extractedPageIndex, 0)
        updated.pdfExtractedTextScrollMode = extractedScrollMode
        updated.pdfExtractedTextSectionIndex = max(sectionIndex, 0)
        updated.pdfExtractedTextSectionCount = max(sectionCount, 0)
        updated.pdfExtractedTextScrollFraction = min(max(scrollFraction, 0), 1)
        updated.updatedAt = Int64(Date().timeIntervalSince1970 * 1000.0)
        saveProgress(updated)
    }

    public func saveTextProgress(document: ReaderDocument, scrollFraction: Float) {
        saveProgress(
            ReadingProgress(
                uriString: document.uriString,
                type: document.type,
                txtScrollFraction: min(max(scrollFraction, 0), 1)
            )
        )
    }

    private func saveProgress(_ progress: ReadingProgress) {
        let completed = isReadingProgressCompleted(progress)
        let updated = RecentReadingActions.updatedForProgressSave(
            recents: state.recents,
            progressByUri: state.progressByUri,
            progress: progress,
            completed: completed
        )
        updateState { s in
            s.recents = updated.recents
            s.progressByUri = updated.progressByUri
        }
        if completed {
            store.saveRecents(updated.recents)
        }
        store.saveProgress(updated.progressByUri)
    }

    // MARK: - Notes & Book Notes

    public func createTextNote() {
        guard let root = currentRoot() else { return }
        let relativePath = state.currentRelativePath
        updateState { s in
            s.errorMessage = nil
        }
        guard let note = repository.createTextNote(root: root, relativePath: relativePath) else {
            updateState { s in
                s.isLoading = false
                s.errorMessage = "Unable to create that note."
            }
            return
        }
        let document = ReaderDocument(uriString: note.uriString, title: note.title, type: .txt)
        let now = Int64(Date().timeIntervalSince1970 * 1000.0)
        let addedAt = state.libraryAddedAtById[note.id] ?? now
        var decoratedNote = note
        decoratedNote.addedAt = addedAt
        decoratedNote.pinned = state.pinnedLibraryItemIds.contains(note.id)

        var updatedAddedAt = state.libraryAddedAtById
        updatedAddedAt[note.id] = addedAt
        let updatedNoteDocIds = noteDocumentIdsCache.union([note.uriString])
        libraryAddedAtCache = updatedAddedAt
        noteDocumentIdsCache = updatedNoteDocIds

        let updatedBooks = sortLibraryBooks(
            state.currentBooks.filter { $0.id != note.id } + [decoratedNote],
            sortMode: state.librarySortMode,
            progressByUri: state.progressByUri,
            recents: state.recents,
            bookStatusByUri: state.bookStatusByUri
        )
        let updatedRecents = RecentReadingActions.updatedForOpen(recents: state.recents, document: document)

        if state.selectedRootUriString == root.treeUriString && state.currentRelativePath == relativePath {
            let cached = LibraryFolderState(
                root: root,
                currentRelativePath: relativePath,
                pathSegments: state.currentPathSegments,
                folders: state.currentFolders,
                books: updatedBooks
            )
            cacheFolderState(root: root, folderState: cached)
        }

        updateState { s in
            s.isLoading = false
            s.recents = updatedRecents
            if s.selectedRootUriString == root.treeUriString && s.currentRelativePath == relativePath {
                s.currentBooks = updatedBooks
            }
            s.libraryAddedAtById = updatedAddedAt
            s.currentScreen = .text(
                document: document,
                initialText: "",
                initialScrollFraction: 0,
                deleteOnDiscard: true,
                editable: true,
                sectionedNote: true,
                initialNoteSectionTitle: nil
            )
            s.errorMessage = nil
        }
        store.saveRecents(updatedRecents)
        store.saveLibraryAddedAt(updatedAddedAt)
        store.saveNoteDocumentIds(updatedNoteDocIds)
        markSearchIndexDirty(roots: state.libraryRoots)
    }

    public func openBookNote(document: ReaderDocument) {
        let returnScreen: ReaderScreen?
        if case .home = state.currentScreen {
            returnScreen = nil
        } else if case .text(_, _, _, _, _, let sectionedNote, _) = state.currentScreen, sectionedNote {
            returnScreen = nil
        } else {
            returnScreen = state.currentScreen
        }
        openOrCreateBookNote(
            bookUriString: document.uriString,
            bookTitle: document.title,
            returnScreen: returnScreen
        )
    }

    public func openBookNoteForBook(_ book: LibraryBookEntry) {
        openOrCreateBookNote(
            bookUriString: book.uriString,
            bookTitle: book.title,
            returnScreen: nil
        )
    }

    private func openOrCreateBookNote(
        bookUriString: String,
        bookTitle: String,
        returnScreen: ReaderScreen?
    ) {
        guard !bookUriString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        updateState { s in
            s.errorMessage = nil
        }

        let existingLink = state.bookNoteLinksByUri[bookUriString]
        let noteDocument: ReaderDocument

        if let existingLink {
            noteDocument = ReaderDocument(
                uriString: existingLink.noteUriString,
                title: existingLink.noteTitle.isEmpty ? "Book Note" : existingLink.noteTitle,
                type: .txt
            )
        } else {
            let bookLocationUri = parseZipBookUriString(bookUriString)?.archiveUriString ?? bookUriString
            let targetLocation = repository.findBookLocation(roots: state.libraryRoots, uriString: bookLocationUri)
            guard let targetRoot = targetLocation?.root ?? currentRoot() else {
                updateState { s in
                    s.errorMessage = "Choose a folder before creating a Book Note."
                }
                return
            }
            let targetRelPath = targetLocation?.folderRelativePath ?? state.currentRelativePath
            let cleanBookTitle = bookTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let baseName = "\(cleanBookTitle.isEmpty ? "Book" : cleanBookTitle) Note"
            guard let createdNote = repository.createTextNote(
                root: targetRoot,
                relativePath: targetRelPath,
                baseName: baseName
            ) else {
                updateState { s in
                    s.errorMessage = "Unable to create a Book Note."
                }
                return
            }
            noteDocument = ReaderDocument(
                uriString: createdNote.uriString,
                title: createdNote.title,
                type: .txt
            )
            let now = Int64(Date().timeIntervalSince1970 * 1000.0)
            let addedAt = state.libraryAddedAtById[createdNote.id] ?? now
            var decoratedNote = createdNote
            decoratedNote.addedAt = addedAt
            decoratedNote.pinned = state.pinnedLibraryItemIds.contains(createdNote.id)

            var updatedAddedAt = state.libraryAddedAtById
            updatedAddedAt[createdNote.id] = addedAt
            let updatedNoteDocIds = noteDocumentIdsCache.union([createdNote.uriString])
            var updatedLinks = state.bookNoteLinksByUri
            updatedLinks[bookUriString] = BookNoteLink(
                bookUriString: bookUriString,
                noteUriString: createdNote.uriString,
                noteTitle: createdNote.title
            )
            libraryAddedAtCache = updatedAddedAt
            noteDocumentIdsCache = updatedNoteDocIds
            bookNoteLinksCache = updatedLinks

            let updatedBooks = sortLibraryBooks(
                state.currentBooks.filter { $0.id != createdNote.id } + [decoratedNote],
                sortMode: state.librarySortMode,
                progressByUri: state.progressByUri,
                recents: state.recents,
                bookStatusByUri: state.bookStatusByUri
            )
            if state.selectedRootUriString == targetRoot.treeUriString && state.currentRelativePath == targetRelPath {
                let cached = LibraryFolderState(
                    root: targetRoot,
                    currentRelativePath: targetRelPath,
                    pathSegments: state.currentPathSegments,
                    folders: state.currentFolders,
                    books: updatedBooks
                )
                cacheFolderState(root: targetRoot, folderState: cached)
            }
            updateState { s in
                if s.selectedRootUriString == targetRoot.treeUriString && s.currentRelativePath == targetRelPath {
                    s.currentBooks = updatedBooks
                }
                s.libraryAddedAtById = updatedAddedAt
                s.bookNoteLinksByUri = updatedLinks
            }
            store.saveLibraryAddedAt(updatedAddedAt)
            store.saveNoteDocumentIds(updatedNoteDocIds)
            store.saveBookNoteLinks(updatedLinks)
            markSearchIndexDirty(roots: state.libraryRoots)
        }

        let text: String
        if let url = noteDocument.fileURL {
            text = repository.readText(url)
        } else {
            text = ""
        }
        let updatedRecents = RecentReadingActions.updatedForOpen(recents: state.recents, document: noteDocument)
        store.saveRecents(updatedRecents)
        bookNoteReturnScreen = returnScreen
        updateState { s in
            s.isLoading = false
            s.recents = updatedRecents
            s.currentScreen = .text(
                document: noteDocument,
                initialText: text,
                initialScrollFraction: 0,
                deleteOnDiscard: false,
                editable: true,
                sectionedNote: true,
                initialNoteSectionTitle: lastNoteSectionCache[noteDocument.uriString]
            )
            s.errorMessage = nil
        }
    }

    public func saveTextDocument(document: ReaderDocument, text: String) {
        guard document.type == .txt else { return }
        let uriString = document.uriString
        let nextSeq = (textSaveSequenceByUri[uriString] ?? 0) + 1
        textSaveSequenceByUri[uriString] = nextSeq

        let now = Int64(Date().timeIntervalSince1970 * 1000.0)
        let lastSave = lastTextSaveAtByUri[uriString] ?? 0
        if now - lastSave < 1_500 && nextSeq > 1 {
            return
        }
        lastTextSaveAtByUri[uriString] = now
        guard textSaveSequenceByUri[uriString] == nextSeq else { return }
        guard let url = document.fileURL else { return }
        let saved = repository.saveText(fileURL: url, text: text)
        if !saved {
            if case .text(let curDoc, _, _, _, _, _, _) = state.currentScreen,
               curDoc.uriString == document.uriString {
                updateState { s in
                    s.errorMessage = "Could not save note."
                }
            }
        }
    }

    public func discardTextDocument(document: ReaderDocument, deleteFile: Bool) {
        if !deleteFile {
            closeReader()
            return
        }
        _ = repository.deleteBook(uriString: document.uriString)
        let updatedRecents = state.recents.filter { $0.uriString != document.uriString }
        let updatedProgress = state.progressByUri.filter { $0.key != document.uriString }
        let updatedBookmarks = state.bookmarks.filter { $0.uriString != document.uriString }
        let updatedNoteDocIds = noteDocumentIdsCache.subtracting([document.uriString])
        let updatedLinks = state.bookNoteLinksByUri.filter { key, value in
            key != document.uriString && value.noteUriString != document.uriString
        }
        let updatedSections = state.lastNoteSectionByUri.filter { $0.key != document.uriString }
        noteDocumentIdsCache = updatedNoteDocIds
        bookNoteLinksCache = updatedLinks
        lastNoteSectionCache = updatedSections

        store.saveRecents(updatedRecents)
        store.saveProgress(updatedProgress)
        store.saveBookmarks(updatedBookmarks)
        store.saveNoteDocumentIds(updatedNoteDocIds)
        store.saveBookNoteLinks(updatedLinks)
        store.saveLastNoteSections(updatedSections)

        updateState { s in
            s.recents = updatedRecents
            s.progressByUri = updatedProgress
            s.bookmarks = updatedBookmarks
            s.bookNoteLinksByUri = updatedLinks
            s.lastNoteSectionByUri = updatedSections
            s.currentScreen = .home
        }
        clearFolderStateCache()
        reloadCurrentLibraryFolder()
        markSearchIndexDirty(roots: state.libraryRoots)
    }

    public func renameTextDocument(
        document: ReaderDocument,
        newTitle: String,
        currentText: String
    ) {
        let currentRoot = self.currentRoot()
        let currentRelPath = state.currentRelativePath
        let roots = state.libraryRoots
        guard let renamedDocument = repository.renameTextDocument(
            roots: roots,
            currentRoot: currentRoot,
            currentRelativePath: currentRelPath,
            document: document,
            newTitle: newTitle
        ) else {
            updateState { s in
                s.errorMessage = "Unable to rename that note."
            }
            return
        }
        if let url = renamedDocument.fileURL {
            _ = repository.saveText(fileURL: url, text: currentText)
        }
        let updatedBookmarks = state.bookmarks.map { bm in
            bm.uriString == document.uriString ? ReadingBookmarkActions.withDocument(bookmark: bm, document: renamedDocument) : bm
        }
        let updatedRecents = RecentReadingActions.renamedDocument(
            recents: state.recents,
            oldUriString: document.uriString,
            document: renamedDocument
        )
        var updatedNoteDocIds = noteDocumentIdsCache
        if updatedNoteDocIds.contains(document.uriString) {
            updatedNoteDocIds.remove(document.uriString)
            updatedNoteDocIds.insert(renamedDocument.uriString)
        }
        let updatedLinks = state.bookNoteLinksByUri.mapValues { link in
            if link.noteUriString == document.uriString {
                var copy = link
                copy.noteUriString = renamedDocument.uriString
                copy.noteTitle = renamedDocument.title
                return copy
            }
            return link
        }
        var updatedSections = state.lastNoteSectionByUri
        if let sectionTitle = updatedSections.removeValue(forKey: document.uriString) {
            updatedSections[renamedDocument.uriString] = sectionTitle
        }
        noteDocumentIdsCache = updatedNoteDocIds
        bookNoteLinksCache = updatedLinks
        lastNoteSectionCache = updatedSections

        store.saveRecents(updatedRecents)
        store.saveBookmarks(updatedBookmarks)
        store.saveNoteDocumentIds(updatedNoteDocIds)
        store.saveBookNoteLinks(updatedLinks)
        store.saveLastNoteSections(updatedSections)

        updateState { s in
            s.recents = updatedRecents
            s.bookmarks = updatedBookmarks
            s.bookNoteLinksByUri = updatedLinks
            s.lastNoteSectionByUri = updatedSections
            if case .text(let curDoc, _, let scrollFrac, let delOnDiscard, let editable, let sectioned, let secTitle) = s.currentScreen,
               curDoc.uriString == document.uriString {
                s.currentScreen = .text(
                    document: renamedDocument,
                    initialText: currentText,
                    initialScrollFraction: scrollFrac,
                    deleteOnDiscard: delOnDiscard,
                    editable: editable,
                    sectionedNote: sectioned,
                    initialNoteSectionTitle: secTitle
                )
            }
        }
        clearFolderStateCache()
        reloadCurrentLibraryFolder()
        markSearchIndexDirty(roots: state.libraryRoots)
    }

    // MARK: - Cache & Helpers

    private func currentRoot() -> LibraryRoot? {
        state.libraryRoots.first { $0.treeUriString == state.selectedRootUriString }
    }

    private func scheduleCacheCleanup(protectedRoots: Set<URL> = []) {
        let cacheDir = cacheDirectory
        AreadaCacheManager.shared.cleanup(cacheDirectory: cacheDir, protectedRoots: protectedRoots)
    }

    private func reloadCurrentLibraryFolder() {
        guard let root = currentRoot() else { return }
        loadLibraryFolder(root: root, relativePath: state.currentRelativePath, useCache: false)
    }

    private func cachedFolderState(root: LibraryRoot, relativePath: String) -> (state: LibraryFolderState, loadedAt: Int64)? {
        let key = "\(root.treeUriString)::\(relativePath)"
        guard let entry = folderStateCache[key] else { return nil }
        return entry
    }

    private func cacheFolderState(root: LibraryRoot, folderState: LibraryFolderState) {
        let key = "\(root.treeUriString)::\(folderState.currentRelativePath)"
        let now = Int64(Date().timeIntervalSince1970 * 1000.0)
        folderStateCache[key] = (folderState, now)
        while folderStateCache.count > 48, let oldest = folderStateCacheOrder.first {
            folderStateCacheOrder.removeFirst()
            folderStateCache.removeValue(forKey: oldest)
        }
    }

    private func removeCachedRoot(_ rootUriString: String) {
        let keys = folderStateCache.keys.filter { $0.hasPrefix("\(rootUriString)::") }
        for key in keys {
            folderStateCache.removeValue(forKey: key)
        }
    }

    private func clearFolderStateCache() {
        folderStateCache.removeAll()
        folderStateCacheOrder.removeAll()
    }

    private func trimEpubCache() {
        while epubBookCache.count > 4 {
            guard let firstKey = epubBookCache.keys.first else { break }
            epubBookCache.removeValue(forKey: firstKey)
        }
    }

    private func prepareFolderState(
        folderState: LibraryFolderState,
        sortMode: LibrarySortMode,
        pinnedIds: Set<String>,
        addedAtById: [String: Int64],
        progressByUri: [String: ReadingProgress]? = nil,
        recents: [RecentDocument]? = nil,
        bookStatusByUri: [String: BookStatus]? = nil
    ) -> LibraryFolderState {
        let now = Int64(Date().timeIntervalSince1970 * 1000.0)
        var updatedAddedAt = addedAtById
        let folders = folderState.folders.map { folder -> LibraryFolderEntry in
            let added = updatedAddedAt[folder.id] ?? now
            updatedAddedAt[folder.id] = added
            var copy = folder
            copy.addedAt = added
            copy.pinned = pinnedIds.contains(folder.id)
            return copy
        }
        let books = folderState.books.map { book -> LibraryBookEntry in
            let added = updatedAddedAt[book.id] ?? now
            updatedAddedAt[book.id] = added
            var copy = book
            copy.addedAt = added
            copy.pinned = pinnedIds.contains(book.id)
            return copy
        }
        libraryAddedAtCache = updatedAddedAt
        if updatedAddedAt != addedAtById {
            store.saveLibraryAddedAt(updatedAddedAt)
        }

        var copy = folderState
        copy.folders = sortLibraryFolders(folders, sortMode: sortMode)
        copy.books = sortLibraryBooks(
            books,
            sortMode: sortMode,
            progressByUri: progressByUri ?? state.progressByUri,
            recents: recents ?? state.recents,
            bookStatusByUri: bookStatusByUri ?? state.bookStatusByUri
        )
        return copy
    }

    private func cleanupOrphanedEntries() {
        var allUris = Set<String>()
        for r in state.recents { allUris.insert(r.uriString) }
        for b in state.bookmarks { allUris.insert(b.uriString) }
        for k in state.progressByUri.keys { allUris.insert(k) }

        var missing = Set<String>()
        for uriString in allUris {
            if uriString.hasPrefix("zip|") || uriString.hasPrefix("archive|") { continue }
            guard let url = URL(string: uriString), url.isFileURL else { continue }
            if !FileManager.default.fileExists(atPath: url.path) {
                missing.insert(uriString)
            }
        }
        if missing.isEmpty { return }

        let updatedRecents = state.recents.filter { !missing.contains($0.uriString) }
        let updatedProgress = state.progressByUri.filter { !missing.contains($0.key) }
        let updatedBookmarks = state.bookmarks.filter { !missing.contains($0.uriString) }
        let updatedStatuses = state.bookStatusByUri.filter { !missing.contains($0.key) }
        store.saveRecents(updatedRecents)
        store.saveProgress(updatedProgress)
        store.saveBookmarks(updatedBookmarks)
        store.saveBookStatuses(updatedStatuses)
        updateState { s in
            s.recents = updatedRecents
            s.progressByUri = updatedProgress
            s.bookmarks = updatedBookmarks
            s.bookStatusByUri = updatedStatuses
        }
    }
}
