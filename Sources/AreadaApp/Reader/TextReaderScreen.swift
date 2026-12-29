// SPDX-License-Identifier: AGPL-3.0-only
import SwiftUI
import UIKit
import AreadaCore

public struct TextReaderScreen: View {
    @Environment(\.areadaColors) private var colors
    public let document: ReaderDocument
    public let initialText: String
    public let initialScrollFraction: Float
    public let deleteOnDiscard: Bool
    public let editable: Bool
    public let sectionedNote: Bool
    public let preferences: ReaderPreferences
    public let bookmarks: [ReadingBookmark]
    public let onBack: () -> Void
    public let onPreferencesChange: (ReaderPreferences) -> Void
    public let onSaveText: (String) -> Void
    public let onSaveProgress: (Float) -> Void
    public let onToggleBookmark: (Float) -> Void
    public let onDiscardText: () -> Void
    public let onRenameText: (String, String) -> Void
    public let onNoteSectionSelected: (String) -> Void
    public let onOpenBookNote: (() -> Void)?

    @State private var text: String
    @State private var noteSections: [NoteSection] = []
    @State private var selectedSectionIndex: Int = 0
    @State private var showSectionPicker = false
    @State private var actionSheetSectionIndex: Int? = nil
    @State private var pinnedSectionTitles: Set<String> = []
    @State private var showRenameSection = false
    @State private var renameSectionText = ""

    @State private var showSettings = false
    @State private var showRename = false
    @State private var renameText: String
    @State private var showDiscardPrompt = false
    @State private var showSaveChangesPrompt = false
    @State private var sectionDeletionTarget: Int? = nil

    @State private var showNoteSearch = false
    @State private var noteSearchQuery = ""
    @State private var noteSearchIndex = 0

    @State private var undoHistory: [NoteHistoryEntry] = []
    @State private var redoHistory: [NoteHistoryEntry] = []
    @State private var timestampRanges: [NoteStyledRange] = []
    @State private var noteHistoryOrder: Int64 = 0
    @State private var lastUndoCheckpointAt: Int64 = 0
    @State private var lastUndoCheckpointLength: Int = 0
    @State private var lastAutosavedText: String
    @State private var lastTimestampInsertMs: Int64 = 0
    @State private var noteEditedSinceOpen = false
    @State private var noteStructureEditedSinceOpen = false
    @State private var saveOnDispose = true

    public init(
        document: ReaderDocument,
        initialText: String,
        initialScrollFraction: Float,
        deleteOnDiscard: Bool,
        editable: Bool,
        sectionedNote: Bool,
        initialNoteSectionTitle: String?,
        preferences: ReaderPreferences,
        bookmarks: [ReadingBookmark],
        onBack: @escaping () -> Void,
        onPreferencesChange: @escaping (ReaderPreferences) -> Void,
        onSaveText: @escaping (String) -> Void,
        onSaveProgress: @escaping (Float) -> Void,
        onToggleBookmark: @escaping (Float) -> Void,
        onDiscardText: @escaping () -> Void,
        onRenameText: @escaping (String, String) -> Void,
        onNoteSectionSelected: @escaping (String) -> Void,
        onOpenBookNote: (() -> Void)?
    ) {
        self.document = document
        self.initialText = initialText
        self.initialScrollFraction = initialScrollFraction
        self.deleteOnDiscard = deleteOnDiscard
        self.editable = editable
        self.sectionedNote = sectionedNote
        self.preferences = preferences
        self.bookmarks = bookmarks
        self.onBack = onBack
        self.onPreferencesChange = onPreferencesChange
        self.onSaveText = onSaveText
        self.onSaveProgress = onSaveProgress
        self.onToggleBookmark = onToggleBookmark
        self.onDiscardText = onDiscardText
        self.onRenameText = onRenameText
        self.onNoteSectionSelected = onNoteSectionSelected
        self.onOpenBookNote = onOpenBookNote

        let sectioned = editable && sectionedNote
        let parsedSections = sectioned ? parseNoteSections(initialText).sections : []
        let idx = resolveNoteSectionIndex(parsedSections, savedTitle: initialNoteSectionTitle)
        let initialEditor = sectioned
            ? (parsedSections.indices.contains(idx) ? parsedSections[idx].content : (parsedSections.first?.content ?? ""))
            : initialText

        _noteSections = State(initialValue: parsedSections)
        _selectedSectionIndex = State(initialValue: idx)
        _text = State(initialValue: initialEditor)
        _renameText = State(initialValue: document.title)
        _lastAutosavedText = State(initialValue: initialText)
        _timestampRanges = State(initialValue: findRecognizableTimestampRanges(in: initialEditor))
        _lastUndoCheckpointLength = State(initialValue: initialEditor.count)
    }

    private var isEditable: Bool {
        editable && document.type == .txt
    }

    private var sectionedNotesEnabled: Bool {
        isEditable && sectionedNote
    }

    private var persistedText: String {
        if sectionedNotesEnabled {
            return serializeNoteSections(sectionsWithCurrentText())
        }
        return text
    }

    private var noteSearchMatches: [Range<Int>] {
        findTextMatches(text: text, query: noteSearchQuery)
    }

    private var currentSearchIndex: Int {
        let matches = noteSearchMatches
        if matches.isEmpty { return -1 }
        return min(max(noteSearchIndex, 0), matches.count - 1)
    }

    private var selectedSectionTitle: String {
        if sectionedNotesEnabled, noteSections.indices.contains(selectedSectionIndex) {
            return noteSections[selectedSectionIndex].title
        }
        return ""
    }

    public var body: some View {
        let palette = colors.renderPalette(for: preferences.themeMode)
        let bgColor = Color(hex: palette.backgroundHex)
        let textColor = Color(hex: palette.textHex)
        let lineSpacing = Double(min(max(preferences.lineSpacing, 1.2), 2.4))

        ZStack {
            bgColor.ignoresSafeArea()

            VStack(spacing: 0) {
                textTopBar(bgColor: bgColor, textColor: textColor)

                if showNoteSearch {
                    noteSearchBar(bgColor: bgColor, textColor: textColor)
                }

                if sectionedNotesEnabled {
                    noteSectionBar(bgColor: bgColor)
                }

                ScrollViewReader { proxy in
                    ScrollView {
                        ZStack(alignment: .topLeading) {
                            if isEditable && text.isEmpty {
                                Text("Write note...")
                                    .font(preferences.fontChoice.sizedFont(size: CGFloat(preferences.fontSizeSp)))
                                    .lineSpacing(CGFloat(preferences.fontSizeSp) * CGFloat(lineSpacing - 1.0))
                                    .foregroundColor(textColor.opacity(0.45))
                                    .padding(.top, 8)
                                    .padding(.leading, 5)
                            }

                            TextEditor(text: Binding(
                                get: { text },
                                set: { next in
                                    handleTextChange(next)
                                }
                            ))
                            .font(preferences.fontChoice.sizedFont(size: CGFloat(preferences.fontSizeSp)))
                            .lineSpacing(CGFloat(preferences.fontSizeSp) * CGFloat(lineSpacing - 1.0))
                            .foregroundColor(textColor)
                            .scrollContentBackground(.hidden)
                            .background(Color.clear)
                            .disabled(!isEditable)
                            .frame(minHeight: 440)
                            .accessibilityIdentifier("note_text_editor")
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .frame(maxWidth: 720, alignment: .leading)
                        .frame(maxWidth: .infinity)
                        .id("editor_top")
                    }
                    .onAppear {
                        if initialScrollFraction > 0 {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                                proxy.scrollTo("editor_top", anchor: .center)
                            }
                        }
                    }
                }

                if isEditable {
                    noteHelperBar(bgColor: bgColor, textColor: textColor)
                }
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
                        onBookNoteClick: onOpenBookNote.map { callback in
                            {
                                showSettings = false
                                callback()
                            }
                        },
                        onDismiss: { showSettings = false },
                        onPreferencesChange: onPreferencesChange
                    )
                    .frame(maxHeight: UIScreen.main.bounds.height * 0.62)
                }
                .zIndex(10)
            }

            if showRename {
                RenameDialog(
                    name: renameText,
                    onNameChange: { renameText = $0 },
                    onDismiss: { showRename = false },
                    onConfirm: {
                        onRenameText(renameText, persistedText)
                        showRename = false
                    }
                )
                .zIndex(11)
            }

            if showRenameSection {
                RenameDialog(
                    name: renameSectionText,
                    onNameChange: { renameSectionText = $0 },
                    onDismiss: { showRenameSection = false },
                    onConfirm: renameCurrentSection
                )
                .zIndex(11)
            }

            if let idx = actionSheetSectionIndex, noteSections.indices.contains(idx) {
                NoteSectionActionSheetOverlay(
                    sectionTitle: noteSections[idx].title,
                    pinned: pinnedSectionTitles.contains(noteSections[idx].title),
                    canMoveUp: idx > 0,
                    canMoveDown: idx < noteSections.count - 1,
                    onDismiss: {
                        actionSheetSectionIndex = nil
                    },
                    onRename: {
                        renameSectionText = noteSections[idx].title
                        showRenameSection = true
                        actionSheetSectionIndex = nil
                    },
                    onMoveUp: {
                        noteSections = moveNoteSectionUp(noteSections, index: idx)
                        if selectedSectionIndex == idx {
                            selectedSectionIndex -= 1
                        } else if selectedSectionIndex == idx - 1 {
                            selectedSectionIndex += 1
                        }
                        noteStructureEditedSinceOpen = true
                        saveDraftIfChanged(serializeNoteSections(sectionsWithCurrentText()))
                        actionSheetSectionIndex = nil
                    },
                    onMoveDown: {
                        noteSections = moveNoteSectionDown(noteSections, index: idx)
                        if selectedSectionIndex == idx {
                            selectedSectionIndex += 1
                        } else if selectedSectionIndex == idx + 1 {
                            selectedSectionIndex -= 1
                        }
                        noteStructureEditedSinceOpen = true
                        saveDraftIfChanged(serializeNoteSections(sectionsWithCurrentText()))
                        actionSheetSectionIndex = nil
                    },
                    onTogglePin: {
                        let title = noteSections[idx].title
                        if pinnedSectionTitles.contains(title) {
                            pinnedSectionTitles.remove(title)
                        } else {
                            pinnedSectionTitles.insert(title)
                        }
                        actionSheetSectionIndex = nil
                    },
                    onDelete: {
                        sectionDeletionTarget = idx
                        actionSheetSectionIndex = nil
                    }
                )
                .zIndex(12)
            }

            if let idx = sectionDeletionTarget, noteSections.indices.contains(idx) {
                CompactChoiceDialog(
                    question: "Delete section \"\(noteSections[idx].title)\"?",
                    onDismiss: { sectionDeletionTarget = nil },
                    onYes: {
                        noteSections.remove(at: idx)
                        if noteSections.isEmpty {
                            noteSections = [NoteSection(title: DefaultNoteSectionTitle, content: "")]
                            selectedSectionIndex = 0
                        } else if selectedSectionIndex >= noteSections.count {
                            selectedSectionIndex = max(noteSections.count - 1, 0)
                        }
                        sectionDeletionTarget = nil
                        noteStructureEditedSinceOpen = true
                        saveDraftIfChanged(serializeNoteSections(sectionsWithCurrentText()))
                    }
                )
                .zIndex(13)
            }

            if showDiscardPrompt {
                CompactChoiceDialog(
                    question: "Discard?",
                    onDismiss: { showDiscardPrompt = false },
                    onYes: confirmDiscardAndLeave
                )
                .zIndex(13)
            }

            if showSaveChangesPrompt {
                SaveChangesDialog(
                    onDismiss: { showSaveChangesPrompt = false },
                    onSave: saveAndLeave,
                    onDiscard: discardNoteChangesAndLeave
                )
                .zIndex(13)
            }
        }
        .onDisappear {
            if saveOnDispose {
                if isEditable {
                    saveDraftIfChanged(persistedText)
                }
                onSaveProgress(initialScrollFraction)
            }
        }
    }

    private func textTopBar(bgColor: Color, textColor: Color) -> some View {
        HStack(spacing: 10) {
            Button(action: discardAndLeave) {
                Text(isEditable ? "Discard" : "Library")
                    .font(.subheadline)
                    .foregroundColor(colors.primary)
            }
            .accessibilityIdentifier("text_reader_discard_or_back")

            Button {
                if isEditable {
                    renameText = document.title
                    showRename = true
                }
            } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(document.title)
                        .font(.headline)
                        .foregroundColor(textColor)
                        .lineLimit(1)
                    Text(document.type.rawValue)
                        .font(.caption)
                        .foregroundColor(colors.onSurfaceVariant)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .disabled(!isEditable)

            HStack(spacing: 8) {
                Button {
                    showNoteSearch = true
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 17))
                        .foregroundColor(textColor)
                        .frame(width: 32, height: 32)
                }
                .accessibilityIdentifier("text_reader_search_button")

                if isEditable {
                    Button(action: saveAndLeave) {
                        Text("Save")
                            .font(.subheadline.bold())
                            .foregroundColor(colors.primary)
                    }
                    .accessibilityIdentifier("text_reader_save_button")
                }

                Button {
                    onToggleBookmark(initialScrollFraction)
                } label: {
                    Image(systemName: isCurrentBookmarked ? "bookmark.fill" : "bookmark")
                        .font(.system(size: 17))
                        .foregroundColor(isCurrentBookmarked ? colors.primary : textColor)
                        .frame(width: 32, height: 32)
                }
                .accessibilityIdentifier("text_reader_bookmark_button")

                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 17))
                        .foregroundColor(textColor)
                        .frame(width: 32, height: 32)
                }
                .accessibilityIdentifier("text_reader_settings_button")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(bgColor)
    }

    private var isCurrentBookmarked: Bool {
        let id = txtBookmarkId(uriString: document.uriString, scrollFraction: initialScrollFraction)
        return bookmarks.contains { $0.id == id }
    }

    private func noteSearchBar(bgColor: Color, textColor: Color) -> some View {
        let matches = noteSearchMatches
        let matchLabel: String
        if noteSearchQuery.isEmpty {
            matchLabel = ""
        } else if matches.isEmpty {
            matchLabel = "0 / 0"
        } else {
            matchLabel = "\(currentSearchIndex + 1) / \(matches.count)"
        }

        return HStack(spacing: 6) {
            TextField("Search note", text: Binding(
                get: { noteSearchQuery },
                set: { noteSearchQuery = $0; noteSearchIndex = 0 }
            ))
            .textFieldStyle(.plain)
            .font(.subheadline)
            .foregroundColor(textColor)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(colors.surfaceVariant)
            .accessibilityIdentifier("note_search_input")

            if !matchLabel.isEmpty {
                Text(matchLabel)
                    .font(.caption)
                    .foregroundColor(textColor.opacity(0.68))
            }
            Button {
                selectSearchMatch(currentSearchIndex < 0 ? 0 : currentSearchIndex - 1)
            } label: {
                Image(systemName: "chevron.up")
                    .foregroundColor(matches.isEmpty ? textColor.opacity(0.28) : textColor)
            }
            .disabled(matches.isEmpty)
            Button {
                selectSearchMatch(currentSearchIndex < 0 ? 0 : currentSearchIndex + 1)
            } label: {
                Image(systemName: "chevron.down")
                    .foregroundColor(matches.isEmpty ? textColor.opacity(0.28) : textColor)
            }
            .disabled(matches.isEmpty)
            Button {
                showNoteSearch = false
                noteSearchQuery = ""
                noteSearchIndex = 0
            } label: {
                Image(systemName: "xmark")
                    .foregroundColor(textColor)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(bgColor)
    }

    private func noteSectionBar(bgColor: Color) -> some View {
        let displaySections = noteSections.filter { pinnedSectionTitles.contains($0.title) }
            + noteSections.filter { !pinnedSectionTitles.contains($0.title) }
        let selectedTitle = noteSections.indices.contains(selectedSectionIndex) && !noteSections[selectedSectionIndex].title.isEmpty
            ? noteSections[selectedSectionIndex].title
            : "Note"

        return VStack(spacing: 6) {
            HStack(spacing: 8) {
                Button {
                    showSectionPicker.toggle()
                } label: {
                    HStack {
                        Text(selectedTitle)
                            .font(.subheadline.bold())
                            .foregroundColor(colors.onSurfaceVariant)
                            .lineLimit(1)
                        Spacer()
                        Image(systemName: showSectionPicker ? "chevron.up" : "chevron.down")
                            .font(.caption)
                            .foregroundColor(colors.onSurfaceVariant)
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 40)
                    .background(colors.surfaceVariant)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("note_section_picker_button")

                Button(action: addSectionAndSwitch) {
                    Text("+")
                        .font(.headline.bold())
                        .foregroundColor(colors.onSurfaceVariant)
                        .frame(width: 44, height: 40)
                        .background(colors.surfaceVariant)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("note_section_add_button")
            }

            if showSectionPicker {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(Array(displaySections.enumerated()), id: \.offset) { _, section in
                            let actualIdx = noteSections.firstIndex(where: { $0.title == section.title }) ?? 0
                            let isSelected = actualIdx == selectedSectionIndex
                            let isPinned = pinnedSectionTitles.contains(section.title)
                            HStack(spacing: 6) {
                                Button {
                                    switchNoteSection(actualIdx)
                                } label: {
                                    HStack(spacing: 6) {
                                        if isPinned {
                                            Image(systemName: "pin.fill")
                                                .font(.caption)
                                                .foregroundColor(isSelected ? colors.onPrimary : colors.onSurfaceVariant)
                                        }
                                        Text(section.title.isEmpty ? "Note" : section.title)
                                            .font(.subheadline.bold())
                                            .foregroundColor(isSelected ? colors.onPrimary : colors.onSurfaceVariant)
                                            .lineLimit(1)
                                        Spacer()
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 9)
                                    .background(isSelected ? colors.primary : colors.surfaceVariant)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    actionSheetSectionIndex = actualIdx
                                } label: {
                                    Image(systemName: "ellipsis")
                                        .foregroundColor(colors.onSurfaceVariant)
                                        .frame(width: 36, height: 36)
                                        .background(colors.surfaceVariant)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("note_section_actions_\(actualIdx)")
                            }
                        }
                    }
                }
                .frame(maxHeight: 220)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(bgColor)
    }

    private func noteHelperBar(bgColor: Color, textColor: Color) -> some View {
        HStack {
            HStack(spacing: 12) {
                Button(action: undoNoteChange) {
                    Image(systemName: "arrow.uturn.backward")
                        .foregroundColor(undoHistory.isEmpty ? textColor.opacity(0.28) : textColor)
                }
                .disabled(undoHistory.isEmpty)
                .accessibilityIdentifier("note_undo_button")

                Button(action: redoNoteChange) {
                    Image(systemName: "arrow.uturn.forward")
                        .foregroundColor(redoHistory.isEmpty ? textColor.opacity(0.28) : textColor)
                }
                .disabled(redoHistory.isEmpty)
                .accessibilityIdentifier("note_redo_button")
            }
            Spacer()
            Button(action: insertTimestamp) {
                Image(systemName: "clock")
                    .foregroundColor(textColor)
            }
            .accessibilityIdentifier("note_timestamp_button")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(bgColor)
    }

    private func sectionsWithCurrentText() -> [NoteSection] {
        if !sectionedNotesEnabled { return [] }
        let safe = noteSections.isEmpty ? [NoteSection(title: DefaultNoteSectionTitle, content: "")] : noteSections
        let idx = min(max(selectedSectionIndex, 0), safe.count - 1)
        return safe.enumerated().map { i, sec in
            i == idx ? NoteSection(title: sec.title, content: text, pinned: sec.pinned) : sec
        }
    }

    private func handleTextChange(_ nextText: String) {
        if !isEditable && nextText != text { return }
        let oldText = text
        if nextText != oldText {
            let now = Int64(Date().timeIntervalSince1970 * 1000.0)
            let lengthDelta = abs(nextText.count - lastUndoCheckpointLength)
            let insertedNewline = nextText.count > oldText.count && nextText.contains("\n") && !oldText.contains("\n")
            let shouldCheckpoint = undoHistory.isEmpty
                || now - lastUndoCheckpointAt >= NoteUndoTypingCoalesceMs
                || lengthDelta >= NoteUndoCharacterBatch
                || insertedNewline
            if shouldCheckpoint && estimateNoteHistoryBytes(text: oldText) <= NoteHistorySnapshotMaxBytes {
                noteHistoryOrder += 1
                undoHistory.append(
                    NoteHistoryEntry(
                        text: oldText,
                        selectionStart: oldText.count,
                        selectionEnd: oldText.count,
                        timestampRanges: normalizeNoteStyledRanges(timestampRanges, textLength: oldText.count),
                        order: noteHistoryOrder
                    )
                )
                trimNoteHistories(undoHistory: &undoHistory, redoHistory: &redoHistory)
                lastUndoCheckpointAt = now
                lastUndoCheckpointLength = oldText.count
            }
            redoHistory.removeAll()
            updateTimestampRangesAfterEdit(activeRanges: &timestampRanges, oldText: oldText, newText: nextText)
            noteEditedSinceOpen = true
        }
        text = nextText
    }

    private func undoNoteChange() {
        guard let prev = undoHistory.popLast() else { return }
        noteHistoryOrder += 1
        redoHistory.append(
            NoteHistoryEntry(
                text: text,
                selectionStart: text.count,
                selectionEnd: text.count,
                timestampRanges: normalizeNoteStyledRanges(timestampRanges, textLength: text.count),
                order: noteHistoryOrder
            )
        )
        timestampRanges = normalizeNoteStyledRanges(prev.timestampRanges, textLength: prev.text.count)
        text = prev.text
        noteEditedSinceOpen = true
    }

    private func redoNoteChange() {
        guard let next = redoHistory.popLast() else { return }
        noteHistoryOrder += 1
        undoHistory.append(
            NoteHistoryEntry(
                text: text,
                selectionStart: text.count,
                selectionEnd: text.count,
                timestampRanges: normalizeNoteStyledRanges(timestampRanges, textLength: text.count),
                order: noteHistoryOrder
            )
        )
        timestampRanges = normalizeNoteStyledRanges(next.timestampRanges, textLength: next.text.count)
        text = next.text
        noteEditedSinceOpen = true
    }

    private func selectSearchMatch(_ index: Int) {
        noteSearchIndex = index >= 0 ? index : 0
    }

    private func saveDraftIfChanged(_ draft: String) {
        guard isEditable else { return }
        if sectionedNotesEnabled && !noteEditedSinceOpen && !noteStructureEditedSinceOpen { return }
        if draft == lastAutosavedText { return }
        lastAutosavedText = draft
        onSaveText(draft)
    }

    private func commitCurrentSection() {
        guard sectionedNotesEnabled, !noteSections.isEmpty else { return }
        let idx = min(max(selectedSectionIndex, 0), noteSections.count - 1)
        var copy = noteSections[idx]
        copy.content = text
        noteSections[idx] = copy
        selectedSectionIndex = idx
    }

    private func switchNoteSection(_ index: Int) {
        guard sectionedNotesEnabled, noteSections.indices.contains(index) else { return }
        commitCurrentSection()
        saveDraftIfChanged(serializeNoteSections(noteSections))
        let nextText = noteSections[index].content
        selectedSectionIndex = index
        onNoteSectionSelected(noteSections[index].title)
        text = nextText
        undoHistory.removeAll()
        redoHistory.removeAll()
        timestampRanges = findRecognizableTimestampRanges(in: nextText)
        noteEditedSinceOpen = false
        noteStructureEditedSinceOpen = false
        showSectionPicker = false
    }

    private func addSectionAndSwitch() {
        guard sectionedNotesEnabled else { return }
        commitCurrentSection()
        saveDraftIfChanged(serializeNoteSections(noteSections))
        let updated = addNoteSection(noteSections)
        noteSections = updated
        let nextIdx = max(updated.count - 1, 0)
        selectedSectionIndex = nextIdx
        onNoteSectionSelected(updated.indices.contains(nextIdx) ? updated[nextIdx].title : "")
        text = ""
        undoHistory.removeAll()
        redoHistory.removeAll()
        timestampRanges = []
        noteStructureEditedSinceOpen = true
        saveDraftIfChanged(serializeNoteSections(sectionsWithCurrentText()))
        noteStructureEditedSinceOpen = false
        showSectionPicker = false
    }

    private func renameCurrentSection() {
        guard sectionedNotesEnabled, !noteSections.isEmpty else { return }
        let trimmed = renameSectionText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        commitCurrentSection()
        let idx = min(max(selectedSectionIndex, 0), noteSections.count - 1)
        let renamed = renameNoteSection(noteSections, index: idx, requestedTitle: renameSectionText)
        noteSections = renamed
        onNoteSectionSelected(renderedSectionTitle(renamed[idx].title))
        noteStructureEditedSinceOpen = true
        saveDraftIfChanged(serializeNoteSections(sectionsWithCurrentText()))
        noteStructureEditedSinceOpen = false
        showRenameSection = false
    }

    private func renderedSectionTitle(_ title: String) -> String {
        title.isEmpty ? DefaultNoteSectionTitle : title
    }

    private func insertTimestamp() {
        guard isEditable else { return }
        let now = Int64(Date().timeIntervalSince1970 * 1000.0)
        if now - lastTimestampInsertMs < 200 { return }
        lastTimestampInsertMs = now
        let ts = formatNoteTimestamp()
        let prefix = text.isEmpty || text.hasSuffix("\n") ? "" : "\n"
        let insertion = "\(prefix)\(ts) "
        let startOffset = text.count
        text = text + insertion
        timestampRanges.append(NoteStyledRange(start: startOffset + prefix.count, end: startOffset + insertion.count))
        timestampRanges = normalizeNoteStyledRanges(timestampRanges, textLength: text.count)
        noteEditedSinceOpen = true
    }

    private func saveAndLeave() {
        saveOnDispose = false
        if isEditable {
            saveDraftIfChanged(persistedText)
        }
        onSaveProgress(initialScrollFraction)
        onBack()
    }

    private func confirmDiscardAndLeave() {
        saveOnDispose = false
        showDiscardPrompt = false
        onDiscardText()
    }

    private func discardNoteChangesAndLeave() {
        saveOnDispose = false
        showSaveChangesPrompt = false
        if deleteOnDiscard {
            onDiscardText()
            return
        }
        if isEditable && persistedText != initialText {
            onSaveText(initialText)
        }
        onSaveProgress(initialScrollFraction)
        onBack()
    }

    private func discardAndLeave() {
        if isEditable && persistedText != initialText {
            showSaveChangesPrompt = true
        } else if isEditable {
            showDiscardPrompt = true
        } else {
            saveOnDispose = false
            onSaveProgress(initialScrollFraction)
            onBack()
        }
    }
}

private struct NoteSectionActionSheetOverlay: View {
    @Environment(\.areadaColors) private var colors
    let sectionTitle: String
    let pinned: Bool
    let canMoveUp: Bool
    let canMoveDown: Bool
    let onDismiss: () -> Void
    let onRename: () -> Void
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onTogglePin: () -> Void
    let onDelete: () -> Void

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.4)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)

            VStack(alignment: .leading, spacing: 4) {
                Text(sectionTitle.isEmpty ? "Note" : sectionTitle)
                    .font(.headline)
                    .foregroundColor(colors.onSurface)
                    .padding(.bottom, 8)

                sheetButton("Rename", action: onRename)
                if canMoveUp {
                    sheetButton("Move up", action: onMoveUp)
                }
                if canMoveDown {
                    sheetButton("Move down", action: onMoveDown)
                }
                sheetButton(pinned ? "Unpin" : "Pin", action: onTogglePin)
                sheetButton("Delete", action: onDelete)
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(colors.surface)
            .overlay(Rectangle().stroke(colors.outline, lineWidth: 1))
        }
    }

    private func sheetButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.body)
                .foregroundColor(colors.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12)
        }
        .buttonStyle(.plain)
    }
}
