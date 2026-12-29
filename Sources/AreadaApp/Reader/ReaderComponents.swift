// SPDX-License-Identifier: AGPL-3.0-only
import SwiftUI
import AreadaCore

public struct PromptChoiceButton: View {
    @Environment(\.areadaColors) private var colors
    public let label: String
    public let highlighted: Bool
    public let enabled: Bool
    public let onClick: () -> Void

    public init(
        label: String,
        highlighted: Bool,
        enabled: Bool = true,
        onClick: @escaping () -> Void
    ) {
        self.label = label
        self.highlighted = highlighted
        self.enabled = enabled
        self.onClick = onClick
    }

    public var body: some View {
        Button(action: onClick) {
            Text(label)
                .font(.body)
                .foregroundColor(enabled ? colors.onPrimary : colors.onSurfaceVariant)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(
                    enabled
                        ? (highlighted ? colors.primary : colors.primary.opacity(0.42))
                        : colors.onSurfaceVariant.opacity(0.18)
                )
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

public struct CompactChoiceDialog: View {
    @Environment(\.areadaColors) private var colors
    public let question: String
    public let onDismiss: () -> Void
    public let onYes: () -> Void

    public init(question: String, onDismiss: @escaping () -> Void, onYes: @escaping () -> Void) {
        self.question = question
        self.onDismiss = onDismiss
        self.onYes = onYes
    }

    public var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)

            VStack(spacing: 8) {
                Text(question)
                    .font(.title3)
                    .foregroundColor(colors.onBackground)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)

                HStack(spacing: 12) {
                    PromptChoiceButton(label: "Yes", highlighted: true, onClick: onYes)
                    PromptChoiceButton(label: "No", highlighted: false, onClick: onDismiss)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: 380)
            .background(colors.background)
            .overlay(Rectangle().stroke(colors.outline, lineWidth: 1))
            .padding(.horizontal, 24)
        }
    }
}

public struct CompactTwoButtonDialog: View {
    @Environment(\.areadaColors) private var colors
    public let title: String
    public let bodyText: String
    public let primaryLabel: String
    public let secondaryLabel: String
    public let onPrimary: () -> Void
    public let onSecondary: () -> Void
    public let onDismiss: () -> Void

    public init(
        title: String,
        bodyText: String,
        primaryLabel: String,
        secondaryLabel: String,
        onPrimary: @escaping () -> Void,
        onSecondary: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.title = title
        self.bodyText = bodyText
        self.primaryLabel = primaryLabel
        self.secondaryLabel = secondaryLabel
        self.onPrimary = onPrimary
        self.onSecondary = onSecondary
        self.onDismiss = onDismiss
    }

    public var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)

            VStack(alignment: .leading, spacing: 10) {
                Text(title)
                    .font(.title3)
                    .foregroundColor(colors.onBackground)
                Text(bodyText)
                    .font(.body)
                    .foregroundColor(colors.onSurfaceVariant)
                HStack(spacing: 12) {
                    PromptChoiceButton(label: primaryLabel, highlighted: true, onClick: onPrimary)
                    PromptChoiceButton(label: secondaryLabel, highlighted: false, onClick: onSecondary)
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .frame(maxWidth: 380)
            .background(colors.background)
            .overlay(Rectangle().stroke(colors.outline, lineWidth: 1))
            .padding(.horizontal, 24)
        }
    }
}

public struct SaveChangesDialog: View {
    public let onDismiss: () -> Void
    public let onSave: () -> Void
    public let onDiscard: () -> Void

    public init(onDismiss: @escaping () -> Void, onSave: @escaping () -> Void, onDiscard: @escaping () -> Void) {
        self.onDismiss = onDismiss
        self.onSave = onSave
        self.onDiscard = onDiscard
    }

    public var body: some View {
        CompactTwoButtonDialog(
            title: "Save changes?",
            bodyText: "Save this note before leaving?",
            primaryLabel: "Yes",
            secondaryLabel: "No",
            onPrimary: onSave,
            onSecondary: onDiscard,
            onDismiss: onDismiss
        )
    }
}

public struct OpenLinkDialog: View {
    public let onDismiss: () -> Void
    public let onOpen: () -> Void

    public init(onDismiss: @escaping () -> Void, onOpen: @escaping () -> Void) {
        self.onDismiss = onDismiss
        self.onOpen = onOpen
    }

    public var body: some View {
        CompactChoiceDialog(question: "Open link?", onDismiss: onDismiss, onYes: onOpen)
    }
}

public struct ExitPromptDialog: View {
    public let onDismiss: () -> Void
    public let onExit: () -> Void

    public init(onDismiss: @escaping () -> Void, onExit: @escaping () -> Void) {
        self.onDismiss = onDismiss
        self.onExit = onExit
    }

    public var body: some View {
        CompactChoiceDialog(question: "Quit?", onDismiss: onDismiss, onYes: onExit)
    }
}

public struct GoToPositionDialog: View {
    @Environment(\.areadaColors) private var colors
    public let label: String
    public let currentIndex: Int
    public let total: Int
    public let title: String?
    public let onDismiss: () -> Void
    public let onConfirm: (Int) -> Void

    @State private var input: String

    public init(
        label: String,
        currentIndex: Int,
        total: Int,
        title: String? = nil,
        onDismiss: @escaping () -> Void,
        onConfirm: @escaping (Int) -> Void
    ) {
        self.label = label
        self.currentIndex = currentIndex
        self.total = total
        self.title = title
        self.onDismiss = onDismiss
        self.onConfirm = onConfirm
        let safeTotal = max(total, 1)
        let initial = min(max(currentIndex + 1, 1), safeTotal)
        _input = State(initialValue: "\(initial)")
    }

    private var safeTotal: Int { max(total, 1) }
    private var targetIndex: Int? { Int(input).map { $0 - 1 } }
    private var targetIsValid: Bool {
        guard let idx = targetIndex else { return false }
        return idx >= 0 && idx < safeTotal
    }

    public var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(title ?? "Go to:")
                        .font(.title3)
                        .foregroundColor(colors.onBackground)
                    Spacer()
                    Text("\(label) \(currentIndex + 1) / \(safeTotal)")
                        .font(.body)
                        .foregroundColor(colors.onSurfaceVariant)
                }

                TextField("1-\(safeTotal)", text: Binding(
                    get: { input },
                    set: { newVal in
                        let digits = newVal.filter(\.isNumber)
                        input = String(digits.prefix(6))
                    }
                ))
                .keyboardType(.numberPad)
                .textFieldStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(colors.surface)
                .overlay(
                    Rectangle()
                        .stroke(
                            (!input.isEmpty && !targetIsValid) ? Color.red : colors.outline,
                            lineWidth: 1
                        )
                )
                .foregroundColor(colors.onBackground)
                .accessibilityIdentifier("go_to_input")

                HStack(spacing: 14) {
                    PromptChoiceButton(
                        label: "OK",
                        highlighted: true,
                        enabled: targetIsValid,
                        onClick: {
                            if let idx = targetIndex {
                                onConfirm(idx)
                            }
                        }
                    )
                    PromptChoiceButton(label: "Cancel", highlighted: false, onClick: onDismiss)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .frame(maxWidth: 380)
            .background(colors.background)
            .overlay(Rectangle().stroke(colors.outline, lineWidth: 1))
            .padding(.horizontal, 24)
        }
    }
}

public struct ZipEntryPickerDialog: View {
    @Environment(\.areadaColors) private var colors
    public let entries: [ZipBookEntry]
    public let onDismiss: () -> Void
    public let onOpenEntry: (ZipBookEntry) -> Void

    public init(entries: [ZipBookEntry], onDismiss: @escaping () -> Void, onOpenEntry: @escaping (ZipBookEntry) -> Void) {
        self.entries = entries
        self.onDismiss = onDismiss
        self.onOpenEntry = onOpenEntry
    }

    public var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)

            VStack(alignment: .leading, spacing: 10) {
                Text("Choose file")
                    .font(.title3)
                    .foregroundColor(colors.onBackground)

                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(entries, id: \.uriString) { entry in
                            Button {
                                onOpenEntry(entry)
                            } label: {
                                HStack {
                                    Text(entry.displayName)
                                        .font(.subheadline)
                                        .foregroundColor(colors.onBackground)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    Spacer()
                                    Text(entry.type.rawValue)
                                        .font(.caption)
                                        .foregroundColor(colors.onSurfaceVariant)
                                }
                                .padding(.vertical, 11)
                            }
                            .buttonStyle(.plain)
                            Divider().background(colors.outline)
                        }
                    }
                }
                .frame(maxHeight: 340)

                PromptChoiceButton(label: "Cancel", highlighted: false, onClick: onDismiss)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: 400)
            .background(colors.background)
            .overlay(Rectangle().stroke(colors.outline, lineWidth: 1))
            .padding(.horizontal, 24)
        }
    }
}

public struct NotePopup: View {
    @Environment(\.areadaColors) private var colors
    public let title: String
    public let note: String
    public let onClose: () -> Void

    public init(title: String, note: String, onClose: @escaping () -> Void) {
        self.title = title
        self.note = note
        self.onClose = onClose
    }

    public var body: some View {
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .onTapGesture(perform: onClose)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(title)
                        .font(.headline)
                        .foregroundColor(colors.onSurface)
                    Spacer()
                    Button("Close", action: onClose)
                        .font(.subheadline)
                        .foregroundColor(colors.onSurface)
                }
                ScrollView {
                    Text(note)
                        .font(.body)
                        .foregroundColor(colors.onSurfaceVariant)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 280)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: 360)
            .background(colors.surfaceVariant)
            .overlay(Rectangle().stroke(colors.outline, lineWidth: 1))
            .shadow(color: .black.opacity(0.2), radius: 6, y: 3)
        }
    }
}

public struct ReaderTopBar: View {
    @Environment(\.areadaColors) private var colors
    public let title: String
    public let subtitle: String
    public let onBack: () -> Void
    public let onSettings: (() -> Void)?
    public let onSearch: (() -> Void)?
    public let onTableOfContents: (() -> Void)?
    public let onBookmarkToggle: (() -> Void)?
    public let isBookmarked: Bool

    public init(
        title: String,
        subtitle: String,
        onBack: @escaping () -> Void,
        onSettings: (() -> Void)?,
        onSearch: (() -> Void)? = nil,
        onTableOfContents: (() -> Void)? = nil,
        onBookmarkToggle: (() -> Void)? = nil,
        isBookmarked: Bool = false
    ) {
        self.title = title
        self.subtitle = subtitle
        self.onBack = onBack
        self.onSettings = onSettings
        self.onSearch = onSearch
        self.onTableOfContents = onTableOfContents
        self.onBookmarkToggle = onBookmarkToggle
        self.isBookmarked = isBookmarked
    }

    public var body: some View {
        HStack(spacing: 8) {
            Button(action: onBack) {
                Text("Library")
                    .font(.subheadline)
                    .foregroundColor(colors.onBackground)
            }
            .accessibilityIdentifier("reader_back_button")

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.headline)
                    .foregroundColor(colors.onBackground)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(colors.onSurfaceVariant)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 4) {
                if let onSearch {
                    Button(action: onSearch) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 18))
                            .foregroundColor(colors.onBackground)
                            .frame(width: 36, height: 36)
                    }
                    .accessibilityIdentifier("reader_search_button")
                }
                if let onTableOfContents {
                    Button(action: onTableOfContents) {
                        Image(systemName: "list.bullet")
                            .font(.system(size: 18))
                            .foregroundColor(colors.onBackground)
                            .frame(width: 36, height: 36)
                    }
                    .accessibilityIdentifier("reader_toc_button")
                }
                if let onBookmarkToggle {
                    Button(action: onBookmarkToggle) {
                        Image(systemName: isBookmarked ? "bookmark.fill" : "bookmark")
                            .font(.system(size: 18))
                            .foregroundColor(isBookmarked ? colors.primary : colors.onBackground)
                            .frame(width: 36, height: 36)
                    }
                    .accessibilityIdentifier("reader_bookmark_button")
                }
                if let onSettings {
                    Button(action: onSettings) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 18))
                            .foregroundColor(colors.onBackground)
                            .frame(width: 36, height: 36)
                    }
                    .accessibilityIdentifier("reader_settings_button")
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(colors.background)
    }
}

public struct ReaderFooter: View {
    @Environment(\.areadaColors) private var colors
    public let leftLabel: String
    public let rightLabel: String
    public let centerLabel: String
    public let leftEnabled: Bool
    public let rightEnabled: Bool
    public let onLeft: () -> Void
    public let onCenter: (() -> Void)?
    public let onRight: () -> Void
    public let progressFraction: Float?
    public let progressPercentFraction: Float?
    public let onProgressScrubbed: ((Float) -> Void)?

    @State private var dragProgress: Float? = nil

    public init(
        leftLabel: String,
        rightLabel: String,
        centerLabel: String,
        leftEnabled: Bool,
        rightEnabled: Bool,
        onLeft: @escaping () -> Void,
        onCenter: (() -> Void)? = nil,
        onRight: @escaping () -> Void,
        progressFraction: Float? = nil,
        progressPercentFraction: Float? = nil,
        onProgressScrubbed: ((Float) -> Void)? = nil
    ) {
        self.leftLabel = leftLabel
        self.rightLabel = rightLabel
        self.centerLabel = centerLabel
        self.leftEnabled = leftEnabled
        self.rightEnabled = rightEnabled
        self.onLeft = onLeft
        self.onCenter = onCenter
        self.onRight = onRight
        self.progressFraction = progressFraction
        self.progressPercentFraction = progressPercentFraction
        self.onProgressScrubbed = onProgressScrubbed
    }

    public var body: some View {
        VStack(spacing: 8) {
            if let progressFraction, let onProgressScrubbed {
                GeometryReader { geo in
                    let shown = min(max(dragProgress ?? progressFraction, 0), 1)
                    let width = max(geo.size.width, 1)
                    ZStack(alignment: .leading) {
                        Rectangle()
                            .fill(colors.outline.opacity(0.72))
                            .frame(height: 1)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                            .padding(.bottom, 5)

                        Circle()
                            .fill(colors.primary)
                            .frame(width: 10, height: 10)
                            .offset(x: (width - 10) * CGFloat(shown), y: 10)

                        Text("\(Int((shown * 100).rounded()))%")
                            .font(.caption)
                            .foregroundColor(colors.onSurfaceVariant.opacity(0.72))
                            .frame(width: 40)
                            .offset(x: max(width - 40, 0) * CGFloat(shown), y: 0)
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let frac = Float(min(max(value.location.x / width, 0), 1))
                                dragProgress = frac
                                onProgressScrubbed(frac)
                            }
                            .onEnded { value in
                                let frac = Float(min(max(value.location.x / width, 0), 1))
                                onProgressScrubbed(frac)
                                dragProgress = nil
                            }
                    )
                }
                .frame(height: 32)
            } else {
                Rectangle()
                    .fill(colors.outline)
                    .frame(height: 1)
            }

            HStack {
                Button(action: onLeft) {
                    Text(leftLabel)
                        .font(.subheadline)
                        .foregroundColor(leftEnabled ? colors.primary : colors.onSurfaceVariant.opacity(0.45))
                }
                .disabled(!leftEnabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("reader_footer_prev")

                Group {
                    if let onCenter {
                        Button(action: onCenter) {
                            centerContent
                        }
                        .accessibilityIdentifier("reader_footer_center")
                    } else {
                        centerContent
                    }
                }
                .frame(maxWidth: .infinity, alignment: .center)

                Button(action: onRight) {
                    Text(rightLabel)
                        .font(.subheadline)
                        .foregroundColor(rightEnabled ? colors.primary : colors.onSurfaceVariant.opacity(0.45))
                }
                .disabled(!rightEnabled)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityIdentifier("reader_footer_next")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(colors.background)
    }

    private var centerContent: some View {
        HStack(spacing: 4) {
            Text(centerLabel)
                .font(.caption)
                .foregroundColor(colors.onSurfaceVariant)
                .lineLimit(1)
            if let pct = progressPercentFraction, pct.isFinite {
                Text("\(Int((min(max(pct, 0), 1) * 100).rounded()))%")
                    .font(.caption)
                    .foregroundColor(colors.onSurfaceVariant.opacity(0.66))
                    .lineLimit(1)
            }
        }
    }
}

public struct ReaderTocOverlay: View {
    @Environment(\.areadaColors) private var colors
    public let title: String
    public let entries: [ReaderTocEntry]
    public let currentIndex: Int
    public let onDismiss: () -> Void
    public let onSelect: (Int) -> Void

    public init(
        title: String,
        entries: [ReaderTocEntry],
        currentIndex: Int,
        onDismiss: @escaping () -> Void,
        onSelect: @escaping (Int) -> Void
    ) {
        self.title = title
        self.entries = entries
        self.currentIndex = currentIndex
        self.onDismiss = onDismiss
        self.onSelect = onSelect
    }

    public var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.18)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)

            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.subheadline.bold())
                    .foregroundColor(colors.onSurface)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                Divider().background(colors.outline.opacity(0.55))
                if entries.isEmpty {
                    Text("No entries available.")
                        .font(.subheadline)
                        .foregroundColor(colors.onSurfaceVariant)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(entries) { entry in
                                    let selected = entry.index == currentIndex
                                    Button {
                                        onSelect(entry.index)
                                    } label: {
                                        Text(entry.label)
                                            .font(.subheadline)
                                            .foregroundColor(selected ? colors.primary : colors.onSurface)
                                            .lineLimit(1)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 10)
                                            .background(selected ? colors.surfaceVariant : colors.surface)
                                    }
                                    .buttonStyle(.plain)
                                    .id(entry.index)
                                }
                            }
                        }
                        .frame(maxHeight: 380)
                        .onAppear {
                            if !entries.isEmpty {
                                let target = min(max(currentIndex, 0), entries.count - 1)
                                proxy.scrollTo(target, anchor: .center)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: 520)
            .background(colors.surface)
            .overlay(Rectangle().stroke(colors.outline, lineWidth: 1))
            .shadow(color: .black.opacity(0.22), radius: 8, y: 4)
            .padding(.horizontal, 16)
            .padding(.top, 60)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("reader_toc_overlay")
        }
    }
}

public struct ReaderTocEntry: Equatable, Hashable, Identifiable, Sendable {
    public let index: Int
    public let label: String

    public var id: Int { index }

    public init(index: Int, label: String) {
        self.index = index
        self.label = label
    }
}

public struct ReaderChapterSearchOverlay: View {
    @Environment(\.areadaColors) private var colors
    public let query: String
    public let current: Int
    public let count: Int
    public let onQueryChange: (String) -> Void
    public let onPrevious: () -> Void
    public let onNext: () -> Void
    public let onDismiss: () -> Void

    public init(
        query: String,
        current: Int,
        count: Int,
        onQueryChange: @escaping (String) -> Void,
        onPrevious: @escaping () -> Void,
        onNext: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.query = query
        self.current = current
        self.count = count
        self.onQueryChange = onQueryChange
        self.onPrevious = onPrevious
        self.onNext = onNext
        self.onDismiss = onDismiss
    }

    public var body: some View {
        HStack(spacing: 6) {
            TextField("Search chapter", text: Binding(
                get: { query },
                set: { onQueryChange(String($0.prefix(80))) }
            ))
            .textFieldStyle(.plain)
            .font(.subheadline)
            .foregroundColor(colors.onSurface)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(colors.surfaceVariant)
            .accessibilityIdentifier("reader_chapter_search_input")

            Text(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "0 / 0" : "\(current) / \(count)")
                .font(.caption)
                .foregroundColor(colors.onSurfaceVariant)

            Button("Prev", action: onPrevious)
                .font(.caption)
                .disabled(count <= 0)
                .foregroundColor(count > 0 ? colors.primary : colors.onSurfaceVariant.opacity(0.45))
            Button("Next", action: onNext)
                .font(.caption)
                .disabled(count <= 0)
                .foregroundColor(count > 0 ? colors.primary : colors.onSurfaceVariant.opacity(0.45))
            Button("Close", action: onDismiss)
                .font(.caption)
                .foregroundColor(colors.primary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(colors.surface)
        .overlay(Rectangle().stroke(colors.outline, lineWidth: 1))
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .accessibilityIdentifier("reader_chapter_search_overlay")
    }
}

public struct ReaderComfortOverlay: View {
    @Environment(\.areadaColors) private var colors
    public let readingRuler: Bool
    public let readingRulerPosition: Float

    public init(readingRuler: Bool, readingRulerPosition: Float) {
        self.readingRuler = readingRuler
        self.readingRulerPosition = readingRulerPosition
    }

    public var body: some View {
        if readingRuler {
            GeometryReader { geo in
                let topGuard: CGFloat = 88
                let bottomGuard: CGFloat = 88
                let available = max(geo.size.height - topGuard - bottomGuard, 1)
                let yOffset = topGuard + available * CGFloat(sanitizeReadingRulerPosition(readingRulerPosition))
                Rectangle()
                    .fill(colors.primary.opacity(0.20))
                    .frame(height: 4)
                    .padding(.horizontal, 24)
                    .offset(y: yOffset)
            }
            .allowsHitTesting(false)
        }
    }
}

public struct EpubSectionScrollThumb: View {
    public let progressFraction: Float
    public let thumbColor: Color

    public init(progressFraction: Float, thumbColor: Color) {
        self.progressFraction = progressFraction
        self.thumbColor = thumbColor
    }

    public var body: some View {
        GeometryReader { geo in
            let thumbHeight: CGFloat = 56
            if geo.size.height > thumbHeight {
                let travel = geo.size.height - thumbHeight
                let frac = CGFloat(min(max(progressFraction, 0), 1))
                RoundedRectangle(cornerRadius: 2)
                    .fill(thumbColor)
                    .frame(width: 4, height: thumbHeight)
                    .offset(y: travel * frac)
                    .frame(maxWidth: .infinity)
            }
        }
        .allowsHitTesting(false)
    }
}

public struct ErrorBanner: View {
    @Environment(\.areadaColors) private var colors
    public let message: String
    public let onDismiss: () -> Void
    public let actionLabel: String?
    public let onAction: (() -> Void)?

    public init(
        message: String,
        onDismiss: @escaping () -> Void,
        actionLabel: String? = nil,
        onAction: (() -> Void)? = nil
    ) {
        self.message = message
        self.onDismiss = onDismiss
        self.actionLabel = actionLabel
        self.onAction = onAction
    }

    public var body: some View {
        HStack(spacing: 12) {
            Text(message)
                .font(.subheadline)
                .foregroundColor(colors.onPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let actionLabel, let onAction {
                Button(action: {
                    onAction()
                    onDismiss()
                }) {
                    Text(actionLabel)
                        .font(.subheadline.bold())
                        .foregroundColor(colors.onPrimary)
                }
                .accessibilityIdentifier("error_banner_action")
            }
            Button("Dismiss", action: onDismiss)
                .font(.subheadline.bold())
                .foregroundColor(colors.onPrimary)
                .accessibilityIdentifier("error_banner_dismiss")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(colors.primary)
    }
}

public struct LoadingOverlay: View {
    @Environment(\.areadaColors) private var colors
    public init() {}

    public var body: some View {
        ZStack {
            colors.background.opacity(0.72)
                .ignoresSafeArea()
            HStack(spacing: 14) {
                ProgressView()
                    .progressViewStyle(.circular)
                Text("Loading")
                    .font(.subheadline)
                    .foregroundColor(colors.onSurface)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .background(colors.surface)
            .overlay(Rectangle().stroke(colors.outline, lineWidth: 1))
        }
        .accessibilityIdentifier("loading_overlay")
    }
}

public enum DirectionalButtonSlot: CaseIterable {
    case pagePrev, scrollDown, scrollUp, pageNext
}

public extension ReaderButtonLayout {
    var slots: [DirectionalButtonSlot] {
        switch self {
        case .default:
            return [.pagePrev, .scrollDown, .scrollUp, .pageNext]
        case .inverted:
            return [.pageNext, .scrollUp, .scrollDown, .pagePrev]
        case .symmetric:
            return [.scrollDown, .pagePrev, .pageNext, .scrollUp]
        case .vertical:
            return [.scrollUp, .scrollDown, .pagePrev, .pageNext]
        case .verticalFirst:
            return [.scrollDown, .scrollUp, .pageNext, .pagePrev]
        case .pageFirst:
            return [.pagePrev, .pageNext, .scrollUp, .scrollDown]
        }
    }
}

public struct DirectionalButtons: View {
    @Environment(\.areadaColors) private var colors
    public let onPageNext: () -> Void
    public let onPagePrevious: () -> Void
    public let onScrollChange: (Float) -> Void
    public let invertScrolling: Bool
    public let buttonLayout: ReaderButtonLayout

    public init(
        onPageNext: @escaping () -> Void,
        onPagePrevious: @escaping () -> Void,
        onScrollChange: @escaping (Float) -> Void,
        invertScrolling: Bool = true,
        buttonLayout: ReaderButtonLayout = .default
    ) {
        self.onPageNext = onPageNext
        self.onPagePrevious = onPagePrevious
        self.onScrollChange = onScrollChange
        self.invertScrolling = invertScrolling
        self.buttonLayout = buttonLayout
    }

    public var body: some View {
        let bg = colors.surfaceVariant.opacity(0.85)
        let tint = colors.onSurfaceVariant
        HStack(spacing: 6) {
            ForEach(Array(buttonLayout.slots.enumerated()), id: \.offset) { _, slot in
                Button {
                    switch slot {
                    case .pagePrev: onPagePrevious()
                    case .pageNext: onPageNext()
                    case .scrollDown: onScrollChange(invertScrolling ? 0.15 : -0.15)
                    case .scrollUp: onScrollChange(invertScrolling ? -0.15 : 0.15)
                    }
                } label: {
                    Image(systemName: iconName(for: slot))
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(tint.opacity(0.75))
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(bg)
                        .cornerRadius(8)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func iconName(for slot: DirectionalButtonSlot) -> String {
        switch slot {
        case .pagePrev: return "arrow.left"
        case .pageNext: return "arrow.right"
        case .scrollDown: return "arrow.down"
        case .scrollUp: return "arrow.up"
        }
    }
}
