// SPDX-License-Identifier: AGPL-3.0-only
import SwiftUI
import AreadaCore

public struct FolderRow: View {
    @Environment(\.areadaColors) private var colors
    public let name: String
    public let pinned: Bool
    public let selected: Bool
    public let onClick: () -> Void

    public init(name: String, pinned: Bool, selected: Bool = false, onClick: @escaping () -> Void) {
        self.name = name
        self.pinned = pinned
        self.selected = selected
        self.onClick = onClick
    }

    public var body: some View {
        Button(action: onClick) {
            HStack(spacing: 14) {
                Image(systemName: "folder")
                    .font(.system(size: 18))
                    .foregroundColor(colors.onSurfaceVariant)
                if pinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 12))
                        .foregroundColor(colors.primary)
                }
                Text(name)
                    .font(.body.weight(.medium))
                    .foregroundColor(colors.onSurface)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundColor(colors.onSurfaceVariant)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 15)
            .frame(maxWidth: .infinity)
            .background(selected ? colors.primaryContainer : colors.surface)
            .overlay(Rectangle().stroke(colors.outline, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("folder_row_\(name)")
    }
}

public struct BookRowView: View {
    @Environment(\.areadaColors) private var colors
    public let title: String
    public let type: DocumentType
    public let progressLabel: String?
    public let pinned: Bool
    public let hasNote: Bool
    public let typeLabel: String?
    public let extraMetadata: String?
    public let selected: Bool
    public let onClick: () -> Void

    public init(
        title: String,
        type: DocumentType,
        progressLabel: String?,
        pinned: Bool,
        hasNote: Bool = false,
        typeLabel: String? = nil,
        extraMetadata: String? = nil,
        selected: Bool = false,
        onClick: @escaping () -> Void
    ) {
        self.title = title
        self.type = type
        self.progressLabel = progressLabel
        self.pinned = pinned
        self.hasNote = hasNote
        self.typeLabel = typeLabel
        self.extraMetadata = extraMetadata
        self.selected = selected
        self.onClick = onClick
    }

    private var metadataText: String {
        var parts: [String] = [typeLabel ?? type.rawValue]
        if let extraMetadata, !extraMetadata.isEmpty {
            parts.append(extraMetadata)
        }
        if let progressLabel, !progressLabel.isEmpty {
            parts.append(progressLabel)
        }
        if hasNote {
            parts.append("Note")
        }
        return parts.joined(separator: " · ")
    }

    public var body: some View {
        Button(action: onClick) {
            HStack(spacing: 10) {
                if pinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 12))
                        .foregroundColor(colors.primary)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.headline)
                        .foregroundColor(colors.onSurface)
                        .lineLimit(1)
                    Text(metadataText)
                        .font(.subheadline)
                        .foregroundColor(colors.onSurfaceVariant)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundColor(colors.onSurfaceVariant)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 15)
            .frame(maxWidth: .infinity)
            .background(selected ? colors.primaryContainer : colors.surface)
            .overlay(Rectangle().stroke(colors.outline, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("book_row_\(title)")
    }
}

public struct EmptyStateCard: View {
    @Environment(\.areadaColors) private var colors
    public let title: String
    public let bodyText: String
    public let actionLabel: String?
    public let onAction: (() -> Void)?

    public init(
        title: String,
        bodyText: String,
        actionLabel: String? = nil,
        onAction: (() -> Void)? = nil
    ) {
        self.title = title
        self.bodyText = bodyText
        self.actionLabel = actionLabel
        self.onAction = onAction
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.body.bold())
                .foregroundColor(colors.onSurface)
            Text(bodyText)
                .font(.subheadline)
                .foregroundColor(colors.onSurfaceVariant)
            if let actionLabel, let onAction {
                Button(actionLabel, action: onAction)
                    .font(.subheadline.bold())
                    .foregroundColor(colors.primary)
                    .padding(.top, 4)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(colors.surface)
        .overlay(Rectangle().stroke(colors.outline, lineWidth: 1))
    }
}

public struct InfoCard: View {
    @Environment(\.areadaColors) private var colors
    public let message: String

    public init(message: String) {
        self.message = message
    }

    public var body: some View {
        Text(message)
            .font(.subheadline)
            .foregroundColor(colors.onSurfaceVariant)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(colors.surface)
            .overlay(Rectangle().stroke(colors.outline.opacity(0.6), lineWidth: 1))
    }
}

public struct RenameDialog: View {
    @Environment(\.areadaColors) private var colors
    public let name: String
    public let onNameChange: (String) -> Void
    public let onDismiss: () -> Void
    public let onConfirm: () -> Void

    public init(name: String, onNameChange: @escaping (String) -> Void, onDismiss: @escaping () -> Void, onConfirm: @escaping () -> Void) {
        self.name = name
        self.onNameChange = onNameChange
        self.onDismiss = onDismiss
        self.onConfirm = onConfirm
    }

    public var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)

            VStack(alignment: .leading, spacing: 12) {
                Text("Rename")
                    .font(.title3.bold())
                    .foregroundColor(colors.onBackground)

                TextField("Name", text: Binding(
                    get: { name },
                    set: { onNameChange($0) }
                ))
                .textFieldStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(colors.surface)
                .overlay(Rectangle().stroke(colors.outline, lineWidth: 1))
                .foregroundColor(colors.onBackground)
                .accessibilityIdentifier("rename_dialog_input")

                HStack(spacing: 14) {
                    PromptChoiceButton(
                        label: "Save",
                        highlighted: true,
                        enabled: !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                        onClick: onConfirm
                    )
                    PromptChoiceButton(label: "Cancel", highlighted: false, onClick: onDismiss)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .frame(maxWidth: 360)
            .background(colors.background)
            .overlay(Rectangle().stroke(colors.outline, lineWidth: 1))
            .padding(.horizontal, 24)
        }
    }
}

public struct ActionSheetOverlay: View {
    @Environment(\.areadaColors) private var colors
    public let title: String
    public let items: [(String, () -> Void)]
    public let onDismiss: () -> Void

    public init(title: String, items: [(String, () -> Void)], onDismiss: @escaping () -> Void) {
        self.title = title
        self.items = items
        self.onDismiss = onDismiss
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.4)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                    .foregroundColor(colors.onSurface)
                    .lineLimit(2)
                    .padding(.bottom, 8)

                ForEach(items.indices, id: \.self) { idx in
                    let pair = items[idx]
                    Button(action: pair.1) {
                        Text(pair.0)
                            .font(.body)
                            .foregroundColor(colors.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(colors.surface)
            .overlay(Rectangle().stroke(colors.outline, lineWidth: 1))
        }
        .accessibilityIdentifier("action_sheet_overlay")
    }
}

public struct BookInfoSheetOverlay: View {
    @Environment(\.areadaColors) private var colors
    public let book: LibraryBookEntry
    public let progress: ReadingProgress?
    public let status: BookStatus
    public let recent: RecentDocument?
    public let onDismiss: () -> Void
    public let onMarkStatus: (BookStatus) -> Void

    public init(
        book: LibraryBookEntry,
        progress: ReadingProgress?,
        status: BookStatus,
        recent: RecentDocument?,
        onDismiss: @escaping () -> Void,
        onMarkStatus: @escaping (BookStatus) -> Void
    ) {
        self.book = book
        self.progress = progress
        self.status = status
        self.recent = recent
        self.onDismiss = onDismiss
        self.onMarkStatus = onMarkStatus
    }

    private var formatLabel: String {
        if book.type == .archive {
            return archiveFormatLabel(book.fileName) ?? book.type.rawValue
        }
        return book.type.rawValue
    }

    private var statusLabel: String {
        switch status {
        case .unread: return "Not started"
        case .reading: return "Reading"
        case .finished: return "Finished"
        }
    }

    private var progressLabel: String {
        if let pct = readingProgressPercent(progress) {
            return "\(pct)%"
        }
        return "Not started"
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.4)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(book.title)
                        .font(.headline)
                        .foregroundColor(colors.onSurface)

                    infoRow("Format", formatLabel)
                    infoRow("Status", statusLabel)
                    infoRow("Progress", progressLabel)
                    if let ts = recent?.lastOpenedAt, ts > 0 {
                        infoRow("Last opened", formatBookInfoDateTime(ts, fallback: "Unknown"))
                    }
                    if book.addedAt > 0 {
                        infoRow("Added", formatBookInfoDateTime(book.addedAt, fallback: "Unknown"))
                    }
                    infoRow("File", book.fileName)
                    if book.pinned {
                        infoRow("Pinned", "Yes")
                    }

                    if book.type != .archive {
                        Button {
                            onMarkStatus(status == .finished ? .reading : .finished)
                        } label: {
                            Text(status == .finished ? "Mark as Reading" : "Mark as Finished")
                                .font(.body)
                                .foregroundColor(colors.primary)
                                .padding(.vertical, 12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 6)
                    }

                    Button("Close", action: onDismiss)
                        .font(.subheadline.bold())
                        .foregroundColor(colors.onSurfaceVariant)
                        .padding(.top, 8)
                }
                .padding(.horizontal, 24)
                .padding(.top, 16)
                .padding(.bottom, 28)
            }
            .frame(maxHeight: 420)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(colors.surface)
            .overlay(Rectangle().stroke(colors.outline, lineWidth: 1))
        }
        .accessibilityIdentifier("book_info_sheet")
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text(label)
                .font(.subheadline)
                .foregroundColor(colors.onSurfaceVariant)
                .frame(width: 92, alignment: .leading)
            Text(value)
                .font(.subheadline)
                .foregroundColor(colors.onSurface)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

public struct BatchActionBar: View {
    @Environment(\.areadaColors) private var colors
    public let selectedCount: Int
    public let onClearSelection: () -> Void
    public let onBatchRemove: (() -> Void)?
    public let onBatchDelete: (() -> Void)?
    public let onBatchMarkFinished: (() -> Void)?
    public let onBatchMarkReading: (() -> Void)?
    public let onBatchPin: () -> Void

    public init(
        selectedCount: Int,
        onClearSelection: @escaping () -> Void,
        onBatchRemove: (() -> Void)? = nil,
        onBatchDelete: (() -> Void)? = nil,
        onBatchMarkFinished: (() -> Void)? = nil,
        onBatchMarkReading: (() -> Void)? = nil,
        onBatchPin: @escaping () -> Void
    ) {
        self.selectedCount = selectedCount
        self.onClearSelection = onClearSelection
        self.onBatchRemove = onBatchRemove
        self.onBatchDelete = onBatchDelete
        self.onBatchMarkFinished = onBatchMarkFinished
        self.onBatchMarkReading = onBatchMarkReading
        self.onBatchPin = onBatchPin
    }

    public var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text("\(selectedCount) selected")
                    .font(.caption.bold())
                    .foregroundColor(colors.onPrimary)
                Spacer()
                Button("Clear", action: onClearSelection)
                    .font(.caption.bold())
                    .foregroundColor(colors.onPrimary)
                    .accessibilityIdentifier("batch_clear_button")
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)

            HStack(spacing: 16) {
                if let onBatchRemove {
                    batchButton(icon: "xmark", label: "Remove", action: onBatchRemove)
                }
                if let onBatchDelete {
                    batchButton(icon: "trash", label: "Delete", action: onBatchDelete)
                }
                if let onBatchMarkFinished {
                    batchButton(icon: "checkmark", label: "Finished", action: onBatchMarkFinished)
                }
                if let onBatchMarkReading {
                    batchButton(icon: "book", label: "Reading", action: onBatchMarkReading)
                }
                batchButton(icon: "pin", label: "Pin/Unpin", action: onBatchPin)
            }
            .padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity)
        .background(colors.primary)
    }

    private func batchButton(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 16))
                    .foregroundColor(colors.onPrimary)
                    .frame(width: 34, height: 34)
                Text(label)
                    .font(.caption2.bold())
                    .foregroundColor(colors.onPrimary)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
    }
}
