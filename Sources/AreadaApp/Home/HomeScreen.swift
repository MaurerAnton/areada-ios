// SPDX-License-Identifier: AGPL-3.0-only
import SwiftUI
import AreadaCore

public struct HomeScreen: View {
    @Environment(\.areadaColors) private var colors
    @ObservedObject public var viewModel: ReaderViewModel
    public let onChooseFolder: () -> Void
    public let onOpenFile: () -> Void
    public let onRequestExit: () -> Void

    @State private var showSettings = false
    @State private var showManageFolders = false
    @State private var showFolderPicker = false
    @State private var showFileFilter = false
    @State private var showSortMenu = false
    @State private var showTutorialPrompt = false

    @State private var actionTarget: LibraryActionTarget? = nil
    @State private var renameTarget: LibraryActionTarget? = nil
    @State private var renameText = ""
    @State private var deleteTarget: LibraryActionTarget? = nil
    @State private var bookInfoTarget: LibraryBookEntry? = nil

    @State private var recentActionTarget: RecentDocument? = nil
    @State private var recentRemovalTarget: RecentDocument? = nil
    @State private var recentRenameTarget: RecentDocument? = nil
    @State private var recentRenameText = ""

    @State private var bookmarkActionTarget: ReadingBookmark? = nil
    @State private var bookmarkRemovalTarget: ReadingBookmark? = nil
    @State private var bookmarkRenameTarget: ReadingBookmark? = nil
    @State private var bookmarkRenameText = ""

    @State private var bookmarkGroupActionTarget: String? = nil
    @State private var bookmarkGroupRemovalTarget: String? = nil

    @State private var selectedItemKeys: Set<String> = []
    @State private var batchConfirmAction: String? = nil
    @State private var expandedBookmarkGroups: Set<String> = []

    public init(
        viewModel: ReaderViewModel,
        onChooseFolder: @escaping () -> Void,
        onOpenFile: @escaping () -> Void,
        onRequestExit: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.onChooseFolder = onChooseFolder
        self.onOpenFile = onOpenFile
        self.onRequestExit = onRequestExit
    }

    private var uiState: ReaderUiState { viewModel.state }

    private var selectedTab: HomeTab {
        homeTabFromName(uiState.selectedHomeTabName)
    }

    private var visibleBooks: [LibraryBookEntry] {
        filterBooksByLibraryFileFilter(uiState.currentBooks, filter: uiState.libraryFileFilter)
    }

    private var duplicateBookTitleKeys: Set<String> {
        var counts: [String: Int] = [:]
        for book in visibleBooks {
            let key = book.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            counts[key, default: 0] += 1
        }
        return Set(counts.filter { $0.value > 1 }.keys)
    }

    private var visibleFolders: [LibraryFolderEntry] {
        filterFoldersByLibraryFileFilter(
            uiState.currentFolders,
            filter: uiState.libraryFileFilter,
            folderDocumentTypesById: uiState.folderDocumentTypesById
        )
    }

    private var visibleSearchResults: [LibrarySearchResult] {
        filterSearchResultsByLibraryFileFilter(
            uiState.searchResults,
            filter: uiState.libraryFileFilter,
            folderDocumentTypesById: uiState.folderDocumentTypesById
        )
    }

    private var visibleBookmarks: [ReadingBookmark] {
        let filtered = filterBookmarksByLibraryFileFilter(uiState.bookmarks, filter: uiState.libraryFileFilter)
        let sorted = sortReadingBookmarks(filtered, sortMode: uiState.librarySortMode)
        return sorted.sorted { lhs, rhs in
            let lp = uiState.pinnedLibraryItemIds.contains(lhs.id)
            let rp = uiState.pinnedLibraryItemIds.contains(rhs.id)
            if lp != rp { return lp && !rp }
            return false
        }
    }

    private var visibleRecents: [RecentDocument] {
        let filtered = filterRecentsByLibraryFileFilter(uiState.recents, filter: uiState.libraryFileFilter)
        let sorted = sortRecentDocuments(
            filtered,
            sortMode: uiState.librarySortMode,
            progressByUri: uiState.progressByUri
        )
        return sorted.sorted { lhs, rhs in
            let lp = uiState.pinnedLibraryItemIds.contains(lhs.uriString)
            let rp = uiState.pinnedLibraryItemIds.contains(rhs.uriString)
            if lp != rp { return lp && !rp }
            return false
        }
    }

    private var collectionTitle: String {
        let trimmed = uiState.currentRelativePath.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\", with: "/")
        let last = trimmed.split(separator: "/").last.map(String.init)
        if let last, !last.isEmpty {
            return last
        }
        return "Collection"
    }

    private var groupedBookmarks: [(title: String, bookmarks: [ReadingBookmark])] {
        var order: [String] = []
        var map: [String: [ReadingBookmark]] = [:]
        for bm in visibleBookmarks.prefix(20) {
            if map[bm.title] == nil {
                order.append(bm.title)
            }
            map[bm.title, default: []].append(bm)
        }
        return order.map { ($0, map[$0] ?? []) }
    }

    public var body: some View {
        ZStack {
            colors.background.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    headerView
                    folderActionButtonsRow
                    if showFolderPicker && !uiState.libraryFolderPickerEntries.isEmpty {
                        folderPickerPanel
                    }
                    searchAndFilterRow
                    if showSortMenu {
                        sortInlinePanel
                    }
                    if showFileFilter {
                        filterInlinePanel
                    }
                    homeTabRow
                    tabContent
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 40)
            }

            if !selectedItemKeys.isEmpty {
                VStack {
                    batchActionBar
                    Spacer()
                }
                .ignoresSafeArea(edges: .top)
                .zIndex(5)
            }

            if showTutorialPrompt {
                NotePopup(
                    title: "Guide",
                    note: "**Swipe right** [Choose Folder] to Open a file temporarily.\n**Swipe right** [Folder Selection] to Manage folders.\n**Swipe right** [Books/Folders] from collection to open [Action] Menu.\n**Swipe left** [Books/Folders] from collection to make selection.\n**Swipe right** [Note section] to open [Action] menu.",
                    onClose: { showTutorialPrompt = false }
                )
                .zIndex(20)
            }

            if showSettings {
                ZStack(alignment: .bottom) {
                    Color.black.opacity(0.4)
                        .ignoresSafeArea()
                        .onTapGesture { showSettings = false }
                    ReaderSettingsSheet(
                        preferences: uiState.preferences,
                        showReadingControls: false,
                        showLanguageSelector: true,
                        showGuideIconToggle: true,
                        onDismiss: { showSettings = false },
                        onPreferencesChange: { prefs in
                            viewModel.updatePreferences(prefs)
                        }
                    )
                    .frame(maxHeight: UIScreen.main.bounds.height * 0.68)
                }
                .zIndex(15)
            }

            if showManageFolders {
                manageFoldersSheet
                    .zIndex(15)
            }

            actionSheetOverlays
        }
    }

    private var headerView: some View {
        HStack(alignment: .center) {
            HStack(spacing: 8) {
                Text("Areada")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundColor(colors.onBackground)
                    .accessibilityIdentifier("home_title")

                if !uiState.libraryRoots.isEmpty {
                    Button {
                        viewModel.refreshCurrentFolder(showLoading: true)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 18))
                            .foregroundColor(colors.onBackground.opacity(0.68))
                            .frame(width: 34, height: 34)
                    }
                    .accessibilityIdentifier("home_refresh_button")
                }
            }

            Spacer()

            HStack(spacing: 4) {
                if uiState.selectedRootUriString != nil {
                    Button {
                        viewModel.createTextNote()
                    } label: {
                        Text("Add Note")
                            .font(.subheadline.bold())
                            .foregroundColor(colors.onBackground.opacity(0.75))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 6)
                    }
                    .accessibilityIdentifier("home_add_note_button")
                }
                if uiState.preferences.showGuideIcon {
                    Button {
                        showTutorialPrompt = true
                    } label: {
                        Image(systemName: "info.circle")
                            .font(.system(size: 19))
                            .foregroundColor(colors.onBackground.opacity(0.68))
                            .frame(width: 34, height: 34)
                    }
                    .accessibilityIdentifier("home_guide_button")
                }
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 19))
                        .foregroundColor(colors.onBackground.opacity(0.68))
                        .frame(width: 34, height: 34)
                }
                .accessibilityIdentifier("home_settings_button")
            }
        }
    }

    private var folderActionButtonsRow: some View {
        HStack(spacing: 8) {
            Button(action: onChooseFolder) {
                HStack(spacing: 8) {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 16))
                    Text("Choose folder")
                        .font(.subheadline.bold())
                        .lineLimit(1)
                }
                .foregroundColor(colors.onPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(colors.primary)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home_choose_folder_button")

            Button {
                if uiState.libraryFolderPickerEntries.isEmpty {
                    onChooseFolder()
                } else {
                    showFolderPicker.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    let selectedName = uiState.libraryFolderPickerEntries.first(where: {
                        $0.rootUriString == uiState.selectedRootUriString
                    })?.name ?? uiState.libraryFolderPickerEntries.first?.name ?? "Folders"
                    Text(selectedName)
                        .font(.subheadline.bold())
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: showFolderPicker ? "chevron.up" : "chevron.down")
                        .font(.caption)
                }
                .foregroundColor(colors.onSurface)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(colors.surface)
                .overlay(Rectangle().stroke(colors.outline, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home_folder_picker_button")

            Button {
                showManageFolders = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 16))
                    .foregroundColor(colors.primary)
                    .frame(width: 44, height: 44)
                    .background(colors.surface)
                    .overlay(Rectangle().stroke(colors.outline, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home_manage_folders_button")
        }
    }

    private var folderPickerPanel: some View {
        VStack(spacing: 0) {
            ForEach(uiState.libraryFolderPickerEntries, id: \.rootUriString) { entry in
                let selected = entry.rootUriString == uiState.selectedRootUriString
                Button {
                    showFolderPicker = false
                    viewModel.openLibraryPickerEntry(entry)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "folder")
                            .foregroundColor(selected ? colors.primary : colors.onSurfaceVariant)
                        Text(entry.name)
                            .font(.subheadline.weight(selected ? .bold : .regular))
                            .foregroundColor(colors.onSurface)
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 11)
                    .background(selected ? colors.primary.opacity(0.14) : colors.surface)
                }
                .buttonStyle(.plain)
            }
        }
        .overlay(Rectangle().stroke(colors.outline, lineWidth: 1))
    }

    private var searchAndFilterRow: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14))
                    .foregroundColor(colors.onSurfaceVariant)
                TextField("Search", text: Binding(
                    get: { uiState.searchQuery },
                    set: { viewModel.updateSearchQuery($0) }
                ))
                .font(.subheadline)
                .foregroundColor(colors.onSurface)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
                .accessibilityIdentifier("home_search_field")

                if uiState.isSearching {
                    ProgressView().scaleEffect(0.7)
                }
                if !uiState.searchQuery.isEmpty {
                    Button {
                        viewModel.updateSearchQuery("")
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(colors.onSurfaceVariant)
                    }
                    .accessibilityIdentifier("home_clear_search_button")
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 40)
            .background(Color.clear)
            .overlay(Rectangle().stroke(colors.outline.opacity(0.5), lineWidth: 1))

            Button {
                showSortMenu.toggle()
                showFileFilter = false
            } label: {
                HStack(spacing: 2) {
                    Text("\(uiState.librarySortMode.isAscending ? "↑" : "↓") \(uiState.librarySortMode.baseLabel)")
                        .font(.subheadline.bold())
                        .foregroundColor(colors.primary)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.caption2)
                        .foregroundColor(colors.primary)
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home_sort_button")

            Button {
                showFileFilter.toggle()
                showSortMenu = false
            } label: {
                HStack(spacing: 2) {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                        .font(.system(size: 14))
                    Text(uiState.libraryFileFilter.label)
                        .font(.subheadline.bold())
                        .lineLimit(1)
                }
                .foregroundColor(colors.primary)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home_filter_button")
        }
    }

    private var sortInlinePanel: some View {
        VStack(spacing: 0) {
            ForEach(LibrarySortMode.baseOptions, id: \.rawValue) { option in
                let active = option == uiState.librarySortMode.baseOption
                Button {
                    if active && uiState.librarySortMode.isDirectional {
                        viewModel.updateLibrarySortMode(uiState.librarySortMode.toggled())
                    } else {
                        viewModel.updateLibrarySortMode(option)
                    }
                    showSortMenu = false
                } label: {
                    HStack {
                        Text(option.baseLabel)
                            .font(.subheadline.weight(active ? .bold : .regular))
                            .foregroundColor(colors.onSurface)
                        Spacer()
                        if active {
                            Image(systemName: uiState.librarySortMode.isAscending ? "chevron.up" : "chevron.down")
                                .font(.caption)
                                .foregroundColor(colors.primary)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(active ? colors.primary.opacity(0.14) : colors.surface)
                }
                .buttonStyle(.plain)
            }
        }
        .overlay(Rectangle().stroke(colors.outline, lineWidth: 1))
    }

    private var filterInlinePanel: some View {
        VStack(spacing: 0) {
            ForEach(LibraryFileFilter.allCases, id: \.rawValue) { filter in
                let selected = filter == uiState.libraryFileFilter
                Button {
                    viewModel.updateLibraryFileFilter(filter)
                    showFileFilter = false
                } label: {
                    HStack(spacing: 10) {
                        Text(filter.label)
                            .font(.subheadline.weight(selected ? .bold : .regular))
                            .foregroundColor(colors.onSurface)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(selected ? colors.primary.opacity(0.14) : colors.surface)
                }
                .buttonStyle(.plain)
            }
        }
        .overlay(Rectangle().stroke(colors.outline, lineWidth: 1))
    }

    private var homeTabRow: some View {
        HStack(spacing: 8) {
            ForEach(HomeTab.allCases, id: \.rawValue) { tab in
                let isSelected = selectedTab == tab
                let title: String
                switch tab {
                case .collection: title = collectionTitle
                case .reading: title = "Reading (\(visibleRecents.count))"
                case .bookmarks: title = "Bookmarks (\(visibleBookmarks.count))"
                }
                Button {
                    selectedItemKeys.removeAll()
                    viewModel.updateHomeTab(tab.rawValue)
                } label: {
                    VStack(spacing: 5) {
                        Text(title)
                            .font(.caption.weight(isSelected ? .bold : .medium))
                            .foregroundColor(isSelected ? colors.onBackground : colors.onSurfaceVariant.opacity(0.75))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Rectangle()
                            .fill(isSelected ? colors.primary : Color.clear)
                            .frame(width: 32, height: 2)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home_tab_\(tab.rawValue)")
            }
        }
    }

    @ViewBuilder
    private var tabContent: some View {
        switch selectedTab {
        case .reading:
            if visibleRecents.isEmpty {
                EmptyStateCard(
                    title: "No books in Reading",
                    bodyText: "Books you start reading will appear here."
                )
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(visibleRecents, id: \.uriString) { recent in
                        let key = recent.uriString
                        let isSelected = selectedItemKeys.contains(key)
                        HStack(spacing: 0) {
                            BookRowView(
                                title: recent.title,
                                type: recent.type,
                                progressLabel: bookRowProgressLabel(
                                    type: recent.type,
                                    progress: uiState.progressByUri[recent.uriString],
                                    status: uiState.bookStatusByUri[recent.uriString]
                                ),
                                pinned: uiState.pinnedLibraryItemIds.contains(recent.uriString),
                                hasNote: hasBookNote(bookUriString: recent.uriString, linksByBookUri: uiState.bookNoteLinksByUri),
                                typeLabel: recent.type == .archive ? archiveFormatLabel(recent.uriString) : nil,
                                selected: isSelected,
                                onClick: {
                                    if !selectedItemKeys.isEmpty {
                                        toggleSelection(key)
                                    } else {
                                        viewModel.reopenRecent(recent)
                                    }
                                }
                            )
                            Menu {
                                Button(uiState.pinnedLibraryItemIds.contains(recent.uriString) ? "Unpin" : "Pin") {
                                    viewModel.togglePinDocument(recent.uriString)
                                }
                                Button("Details") { recentActionTarget = recent }
                                Button("Remove") { recentRemovalTarget = recent }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .foregroundColor(colors.onSurfaceVariant)
                                    .frame(width: 36, height: 44)
                            }
                        }
                    }
                }
            }

        case .bookmarks:
            if visibleBookmarks.isEmpty {
                EmptyStateCard(
                    title: "No bookmarks yet",
                    bodyText: "Bookmarked books will appear here."
                )
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(groupedBookmarks, id: \.title) { group in
                        let expanded = expandedBookmarkGroups.contains(group.title)
                        HStack {
                            Button {
                                if expanded {
                                    expandedBookmarkGroups.remove(group.title)
                                } else {
                                    expandedBookmarkGroups.insert(group.title)
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "bookmark.fill")
                                        .foregroundColor(colors.primary)
                                    Text(group.title)
                                        .font(.subheadline.bold())
                                        .foregroundColor(colors.onSurface)
                                        .lineLimit(1)
                                    Spacer()
                                    Text("\(group.bookmarks.count)")
                                        .font(.caption)
                                        .foregroundColor(colors.onSurfaceVariant)
                                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                        .font(.caption)
                                        .foregroundColor(colors.onSurfaceVariant)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                                .background(colors.surface)
                                .overlay(Rectangle().stroke(colors.outline, lineWidth: 1))
                            }
                            .buttonStyle(.plain)

                            Button {
                                bookmarkGroupActionTarget = group.title
                            } label: {
                                Image(systemName: "ellipsis")
                                    .foregroundColor(colors.onSurfaceVariant)
                                    .frame(width: 32, height: 44)
                            }
                        }

                        if expanded {
                            ForEach(group.bookmarks) { bookmark in
                                let key = "bm:\(bookmark.id)"
                                let isSelected = selectedItemKeys.contains(key)
                                BookRowView(
                                    title: bookmark.title,
                                    type: bookmark.type,
                                    progressLabel: bookmark.customName ?? bookmark.positionLabel,
                                    pinned: uiState.pinnedLibraryItemIds.contains(bookmark.id),
                                    hasNote: hasBookNote(bookUriString: bookmark.uriString, linksByBookUri: uiState.bookNoteLinksByUri),
                                    selected: isSelected,
                                    onClick: {
                                        if !selectedItemKeys.isEmpty {
                                            toggleSelection(key)
                                        } else {
                                            viewModel.openBookmark(bookmark)
                                        }
                                    }
                                )
                                .contextMenu {
                                    Button("Actions") { bookmarkActionTarget = bookmark }
                                    Button("Remove") { bookmarkRemovalTarget = bookmark }
                                }
                            }
                        }
                    }
                }
            }

        case .collection:
            if !uiState.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                searchResultsSection
            } else if uiState.selectedRootUriString == nil || uiState.libraryRoots.isEmpty {
                EmptyStateCard(
                    title: "No folder selected",
                    bodyText: "Choose a folder to start building your library.",
                    actionLabel: "Choose folder",
                    onAction: onChooseFolder
                )
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(visibleFolders) { folder in
                        let key = "folder:\(folder.id)"
                        let isSelected = selectedItemKeys.contains(key)
                        HStack(spacing: 0) {
                            FolderRow(
                                name: folder.name,
                                pinned: folder.pinned,
                                selected: isSelected,
                                onClick: {
                                    if !selectedItemKeys.isEmpty {
                                        toggleSelection(key)
                                    } else {
                                        viewModel.openLibraryFolder(folder.relativePath)
                                    }
                                }
                            )
                            Menu {
                                Button("Actions") { actionTarget = .folder(folder) }
                                Button("Rename") {
                                    renameTarget = .folder(folder)
                                    renameText = folder.name
                                }
                                Button(folder.pinned ? "Unpin" : "Pin") {
                                    viewModel.togglePinFolder(folder)
                                }
                                Button("Delete", role: .destructive) {
                                    deleteTarget = .folder(folder)
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .foregroundColor(colors.onSurfaceVariant)
                                    .frame(width: 36, height: 44)
                            }
                        }
                    }

                    ForEach(visibleBooks) { book in
                        let key = "book:\(book.id)"
                        let isSelected = selectedItemKeys.contains(key)
                        let isDup = duplicateBookTitleKeys.contains(book.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
                        HStack(spacing: 0) {
                            BookRowView(
                                title: book.title,
                                type: book.type,
                                progressLabel: bookRowProgressLabel(
                                    type: book.type,
                                    progress: uiState.progressByUri[book.uriString],
                                    status: uiState.bookStatusByUri[book.uriString]
                                ),
                                pinned: book.pinned,
                                hasNote: hasBookNote(bookUriString: book.uriString, linksByBookUri: uiState.bookNoteLinksByUri),
                                typeLabel: book.type == .archive ? archiveFormatLabel(book.fileName) : nil,
                                extraMetadata: isDup ? "Duplicate name" : nil,
                                selected: isSelected,
                                onClick: {
                                    if !selectedItemKeys.isEmpty {
                                        toggleSelection(key)
                                    } else {
                                        viewModel.openLibraryBook(book)
                                    }
                                }
                            )
                            Menu {
                                Button("Info") { bookInfoTarget = book }
                                if book.type != .archive {
                                    let status = effectiveBookStatus(
                                        savedStatus: uiState.bookStatusByUri[book.uriString],
                                        progress: uiState.progressByUri[book.uriString]
                                    )
                                    Button(status == .finished ? "Mark as Reading" : "Mark as Finished") {
                                        viewModel.updateBookStatus(
                                            uriString: book.uriString,
                                            status: status == .finished ? .reading : .finished
                                        )
                                    }
                                }
                                Button("Rename") {
                                    renameTarget = .book(book)
                                    renameText = book.title
                                }
                                Button(book.pinned ? "Unpin" : "Pin") {
                                    viewModel.togglePinBook(book)
                                }
                                Button("Delete", role: .destructive) {
                                    deleteTarget = .book(book)
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .foregroundColor(colors.onSurfaceVariant)
                                    .frame(width: 36, height: 44)
                            }
                        }
                    }

                    if visibleFolders.isEmpty && visibleBooks.isEmpty {
                        EmptyStateCard(
                            title: "No books found",
                            bodyText: uiState.libraryFileFilter.emptyLibraryMessage
                        )
                    }
                }
            }
        }
    }

    private var searchResultsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if uiState.isSearching {
                InfoCard(message: "Searching selected folders...")
            } else if visibleSearchResults.isEmpty {
                EmptyStateCard(
                    title: "No matching books",
                    bodyText: "Try a different search or filter."
                )
            } else {
                ForEach(visibleSearchResults.prefix(40)) { result in
                    Button {
                        viewModel.openSearchResult(result)
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: result.type == .folder ? "folder" : "book")
                                .foregroundColor(colors.onSurfaceVariant)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(result.title)
                                    .font(.body.weight(.medium))
                                    .foregroundColor(colors.onSurface)
                                    .lineLimit(1)
                                Text(searchResultSubtitle(result))
                                    .font(.caption)
                                    .foregroundColor(colors.onSurfaceVariant)
                                    .lineLimit(1)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(colors.surface)
                        .overlay(Rectangle().stroke(colors.outline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                if visibleSearchResults.count > 40 {
                    Text("Showing first 40 results.")
                        .font(.caption)
                        .foregroundColor(colors.onSurfaceVariant)
                }
            }
        }
    }

    private var batchActionBar: some View {
        let hasMarkable: Bool
        switch selectedTab {
        case .collection:
            hasMarkable = selectedItemKeys.allSatisfy { key in
                guard key.hasPrefix("book:") else { return false }
                let bookId = String(key.dropFirst(5))
                guard let book = uiState.currentBooks.first(where: { $0.id == bookId }) else { return false }
                return book.type != .zip && book.type != .archive
            }
        case .reading:
            hasMarkable = selectedItemKeys.contains { key in
                uiState.bookStatusByUri[key] != .finished
            }
        case .bookmarks:
            hasMarkable = false
        }
        let onBatchRemove: (() -> Void)? = selectedTab != .collection ? { batchConfirmAction = "remove" } : nil
        let onBatchDelete: (() -> Void)? = selectedTab == .collection ? { batchConfirmAction = "delete" } : nil
        let onBatchMarkFinished: (() -> Void)? = hasMarkable ? {
            batchUpdateStatus(.finished)
            selectedItemKeys.removeAll()
        } : nil
        let onBatchMarkReading: (() -> Void)? = (hasMarkable && selectedTab == .collection) ? {
            batchUpdateStatus(.reading)
            selectedItemKeys.removeAll()
        } : nil
        return BatchActionBar(
            selectedCount: selectedItemKeys.count,
            onClearSelection: { selectedItemKeys.removeAll() },
            onBatchRemove: onBatchRemove,
            onBatchDelete: onBatchDelete,
            onBatchMarkFinished: onBatchMarkFinished,
            onBatchMarkReading: onBatchMarkReading,
            onBatchPin: {
                batchTogglePin()
                selectedItemKeys.removeAll()
            }
        )
    }

    private var manageFoldersSheet: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.4)
                .ignoresSafeArea()
                .onTapGesture { showManageFolders = false }

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Manage folders")
                        .font(.title3.bold())
                        .foregroundColor(colors.onSurface)
                    Spacer()
                    Button("Done") { showManageFolders = false }
                        .font(.subheadline.bold())
                        .foregroundColor(colors.primary)
                }

                if uiState.libraryRoots.isEmpty {
                    InfoCard(message: "No folders selected.")
                } else {
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(uiState.libraryRoots, id: \.treeUriString) { root in
                                HStack(spacing: 12) {
                                    Image(systemName: "folder")
                                        .foregroundColor(colors.onSurfaceVariant)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(root.name)
                                            .font(.body.bold())
                                            .foregroundColor(colors.onSurface)
                                        if root.treeUriString == uiState.selectedRootUriString {
                                            Text("Current")
                                                .font(.caption)
                                                .foregroundColor(colors.onSurfaceVariant)
                                        }
                                    }
                                    Spacer()
                                    Button("Remove") {
                                        viewModel.removeLibraryRoot(root)
                                    }
                                    .font(.subheadline.bold())
                                    .foregroundColor(colors.primary)
                                }
                                .padding(.vertical, 10)
                                Divider().background(colors.outline)
                            }
                        }
                    }
                    .frame(maxHeight: 240)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(colors.surface)
            .overlay(Rectangle().stroke(colors.outline, lineWidth: 1))
        }
        .accessibilityIdentifier("manage_folders_sheet")
    }

    @ViewBuilder
    private var actionSheetOverlays: some View {
        if let target = currentActionTarget() {
            let targetStatus: BookStatus? = {
                if case .book(let book) = target {
                    return effectiveBookStatus(
                        savedStatus: uiState.bookStatusByUri[book.uriString],
                        progress: uiState.progressByUri[book.uriString]
                    )
                }
                return nil
            }()
            var actions: [(String, () -> Void)] = []
            if case .book = target {
                actions.append(("Info", {
                    if case .book(let b) = target { bookInfoTarget = b }
                    actionTarget = nil
                }))
                if case .book(let b) = target, b.type != .archive {
                    let next: BookStatus = targetStatus == .finished ? .reading : .finished
                    actions.append((next == .finished ? "Mark as Finished" : "Mark as Reading", {
                        viewModel.updateBookStatus(uriString: b.uriString, status: next)
                        actionTarget = nil
                    }))
                }
            }
            actions.append((target.pinned ? "Unpin" : "Pin", {
                switch target {
                case .folder(let f): viewModel.togglePinFolder(f)
                case .book(let b): viewModel.togglePinBook(b)
                }
                actionTarget = nil
            }))
            actions.append(("Rename", {
                renameTarget = target
                renameText = target.displayName
                actionTarget = nil
            }))
            actions.append(("Delete", {
                deleteTarget = target
                actionTarget = nil
            }))
            ActionSheetOverlay(title: target.displayName, items: actions, onDismiss: { actionTarget = nil })
                .zIndex(16)
        }

        if let book = currentBookInfoTarget() {
            BookInfoSheetOverlay(
                book: book,
                progress: uiState.progressByUri[book.uriString],
                status: effectiveBookStatus(
                    savedStatus: uiState.bookStatusByUri[book.uriString],
                    progress: uiState.progressByUri[book.uriString]
                ),
                recent: uiState.recents.first(where: { $0.uriString == book.uriString }),
                onDismiss: { bookInfoTarget = nil },
                onMarkStatus: { status in
                    viewModel.updateBookStatus(uriString: book.uriString, status: status)
                    bookInfoTarget = nil
                }
            )
            .zIndex(17)
        }

        if let target = renameTarget {
            RenameDialog(
                name: renameText,
                onNameChange: { renameText = $0 },
                onDismiss: { renameTarget = nil },
                onConfirm: {
                    switch target {
                    case .folder(let f): viewModel.renameLibraryFolder(f, newName: renameText)
                    case .book(let b): viewModel.renameLibraryBook(b, newTitle: renameText)
                    }
                    renameTarget = nil
                }
            )
            .zIndex(17)
        }

        if let target = deleteTarget {
            CompactChoiceDialog(
                question: "Delete permanently?",
                onDismiss: { deleteTarget = nil },
                onYes: {
                    switch target {
                    case .folder(let f): viewModel.deleteLibraryFolder(f)
                    case .book(let b): viewModel.deleteLibraryBook(b)
                    }
                    deleteTarget = nil
                }
            )
            .zIndex(17)
        }

        if let recent = recentActionTarget {
            ActionSheetOverlay(
                title: recent.title,
                items: [
                    ("Details", {}),
                    (uiState.pinnedLibraryItemIds.contains(recent.uriString) ? "Unpin" : "Pin", {
                        viewModel.togglePinDocument(recent.uriString)
                        recentActionTarget = nil
                    }),
                    ("Move up", { viewModel.moveRecent(recent, offset: -1); recentActionTarget = nil }),
                    ("Move down", { viewModel.moveRecent(recent, offset: 1); recentActionTarget = nil }),
                    ("Remove", { recentRemovalTarget = recent; recentActionTarget = nil })
                ],
                onDismiss: { recentActionTarget = nil }
            )
            .zIndex(16)
        }

        if let bookmark = bookmarkActionTarget {
            ActionSheetOverlay(
                title: bookmark.title,
                items: [
                    ("Rename", {
                        bookmarkRenameText = bookmark.customName ?? bookmark.positionLabel
                        bookmarkRenameTarget = bookmark
                        bookmarkActionTarget = nil
                    }),
                    (uiState.pinnedLibraryItemIds.contains(bookmark.id) ? "Unpin" : "Pin", {
                        viewModel.togglePinDocument(bookmark.id)
                        bookmarkActionTarget = nil
                    }),
                    ("Move up", { viewModel.moveBookmark(bookmark, offset: -1); bookmarkActionTarget = nil }),
                    ("Move down", { viewModel.moveBookmark(bookmark, offset: 1); bookmarkActionTarget = nil }),
                    ("Remove", { bookmarkRemovalTarget = bookmark; bookmarkActionTarget = nil })
                ],
                onDismiss: { bookmarkActionTarget = nil }
            )
            .zIndex(16)
        }

        if let groupTitle = bookmarkGroupActionTarget {
            let groupBms = groupedBookmarks.first(where: { $0.title == groupTitle })?.bookmarks ?? []
            let anyPinned = groupBms.contains { uiState.pinnedLibraryItemIds.contains($0.id) }
            ActionSheetOverlay(
                title: groupTitle,
                items: [
                    (anyPinned ? "Unpin" : "Pin", {
                        groupBms.forEach { viewModel.togglePinDocument($0.id) }
                        bookmarkGroupActionTarget = nil
                    }),
                    ("Remove", {
                        bookmarkGroupRemovalTarget = groupTitle
                        bookmarkGroupActionTarget = nil
                    })
                ],
                onDismiss: { bookmarkGroupActionTarget = nil }
            )
            .zIndex(16)
        }

        if let bm = bookmarkRemovalTarget {
            CompactChoiceDialog(
                question: "Remove?",
                onDismiss: { bookmarkRemovalTarget = nil },
                onYes: {
                    viewModel.removeBookmark(bm)
                    bookmarkRemovalTarget = nil
                }
            )
            .zIndex(17)
        }

        if let recent = recentRemovalTarget {
            CompactChoiceDialog(
                question: "Remove?",
                onDismiss: { recentRemovalTarget = nil },
                onYes: {
                    viewModel.removeRecent(recent)
                    recentRemovalTarget = nil
                }
            )
            .zIndex(17)
        }

        if let groupTitle = bookmarkGroupRemovalTarget {
            let groupBms = groupedBookmarks.first(where: { $0.title == groupTitle })?.bookmarks ?? []
            CompactChoiceDialog(
                question: "Remove?",
                onDismiss: { bookmarkGroupRemovalTarget = nil },
                onYes: {
                    groupBms.forEach { viewModel.removeBookmark($0) }
                    bookmarkGroupRemovalTarget = nil
                }
            )
            .zIndex(17)
        }

        if let bookmark = bookmarkRenameTarget {
            RenameDialog(
                name: bookmarkRenameText,
                onNameChange: { bookmarkRenameText = $0 },
                onDismiss: { bookmarkRenameTarget = nil },
                onConfirm: {
                    viewModel.renameBookmark(bookmark, newName: bookmarkRenameText)
                    bookmarkRenameTarget = nil
                }
            )
            .zIndex(17)
        }

        if batchConfirmAction == "delete" {
            CompactChoiceDialog(
                question: "Delete permanently?",
                onDismiss: { batchConfirmAction = nil },
                onYes: {
                    batchDelete()
                    selectedItemKeys.removeAll()
                    batchConfirmAction = nil
                }
            )
            .zIndex(18)
        } else if batchConfirmAction == "remove" {
            CompactChoiceDialog(
                question: "Remove?",
                onDismiss: { batchConfirmAction = nil },
                onYes: {
                    batchRemove()
                    selectedItemKeys.removeAll()
                    batchConfirmAction = nil
                }
            )
            .zIndex(18)
        }
    }

    private func currentActionTarget() -> LibraryActionTarget? {
        guard let target = actionTarget else { return nil }
        switch target {
        case .folder(let folder):
            if let updated = uiState.currentFolders.first(where: { $0.id == folder.id }) {
                return .folder(updated)
            }
            return target
        case .book(let book):
            if let updated = uiState.currentBooks.first(where: { $0.id == book.id }) {
                return .book(updated)
            }
            return target
        }
    }

    private func currentBookInfoTarget() -> LibraryBookEntry? {
        guard let target = bookInfoTarget else { return nil }
        return uiState.currentBooks.first(where: { $0.id == target.id }) ?? target
    }

    private func toggleSelection(_ key: String) {
        if selectedItemKeys.contains(key) {
            selectedItemKeys.remove(key)
        } else {
            selectedItemKeys.insert(key)
        }
    }

    private func batchUpdateStatus(_ status: BookStatus) {
        for key in selectedItemKeys {
            switch selectedTab {
            case .reading:
                viewModel.updateBookStatus(uriString: key, status: status)
            case .bookmarks:
                if let bm = uiState.bookmarks.first(where: { "bm:\($0.id)" == key }) {
                    viewModel.updateBookStatus(uriString: bm.uriString, status: status)
                }
            case .collection:
                if let book = uiState.currentBooks.first(where: { "book:\($0.id)" == key }) {
                    viewModel.updateBookStatus(uriString: book.uriString, status: status)
                }
            }
        }
    }

    private func batchTogglePin() {
        for key in selectedItemKeys {
            switch selectedTab {
            case .reading:
                viewModel.togglePinDocument(key)
            case .bookmarks:
                if let bm = uiState.bookmarks.first(where: { "bm:\($0.id)" == key }) {
                    viewModel.togglePinDocument(bm.id)
                }
            case .collection:
                if let folder = uiState.currentFolders.first(where: { "folder:\($0.id)" == key }) {
                    viewModel.togglePinFolder(folder)
                } else if let book = uiState.currentBooks.first(where: { "book:\($0.id)" == key }) {
                    viewModel.togglePinBook(book)
                }
            }
        }
    }

    private func batchRemove() {
        for key in selectedItemKeys {
            switch selectedTab {
            case .reading:
                if let recent = uiState.recents.first(where: { $0.uriString == key }) {
                    viewModel.removeRecent(recent)
                }
            case .bookmarks:
                if let bm = uiState.bookmarks.first(where: { "bm:\($0.id)" == key }) {
                    viewModel.removeBookmark(bm)
                }
            case .collection:
                break
            }
        }
    }

    private func batchDelete() {
        for key in selectedItemKeys {
            if let folder = uiState.currentFolders.first(where: { "folder:\($0.id)" == key }) {
                viewModel.deleteLibraryFolder(folder)
            } else if let book = uiState.currentBooks.first(where: { "book:\($0.id)" == key }) {
                viewModel.deleteLibraryBook(book)
            }
        }
    }
}
