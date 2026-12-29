// SPDX-License-Identifier: AGPL-3.0-only
import SwiftUI
import AreadaCore

public struct ReaderSettingsSheet: View {
    @Environment(\.areadaColors) private var colors
    public let preferences: ReaderPreferences
    public let showReadingControls: Bool
    public let showLanguageSelector: Bool
    public let showGuideIconToggle: Bool
    public let showOpenPreviousChapterAtEnd: Bool
    public let showExtractedTextToggle: Bool
    public let pdfExtractedTextEnabled: Bool
    public let onExtractedTextToggle: ((Bool) -> Void)?
    public let onBookNoteClick: (() -> Void)?
    public let onDismiss: () -> Void
    public let onPreferencesChange: (ReaderPreferences) -> Void

    @State private var fontSizeDraft: Double
    @State private var lineSpacingDraft: Double
    @State private var rulerPositionDraft: Double
    @State private var languageExpanded: Bool = true
    @State private var additionalExpanded: Bool = false
    @State private var buttonLayoutExpanded: Bool = false

    public init(
        preferences: ReaderPreferences,
        showReadingControls: Bool = true,
        showLanguageSelector: Bool = true,
        showGuideIconToggle: Bool = false,
        showOpenPreviousChapterAtEnd: Bool = false,
        showExtractedTextToggle: Bool = false,
        pdfExtractedTextEnabled: Bool = false,
        onExtractedTextToggle: ((Bool) -> Void)? = nil,
        onBookNoteClick: (() -> Void)? = nil,
        onDismiss: @escaping () -> Void,
        onPreferencesChange: @escaping (ReaderPreferences) -> Void
    ) {
        self.preferences = preferences
        self.showReadingControls = showReadingControls
        self.showLanguageSelector = showLanguageSelector
        self.showGuideIconToggle = showGuideIconToggle
        self.showOpenPreviousChapterAtEnd = showOpenPreviousChapterAtEnd
        self.showExtractedTextToggle = showExtractedTextToggle
        self.pdfExtractedTextEnabled = pdfExtractedTextEnabled
        self.onExtractedTextToggle = onExtractedTextToggle
        self.onBookNoteClick = onBookNoteClick
        self.onDismiss = onDismiss
        self.onPreferencesChange = onPreferencesChange
        _fontSizeDraft = State(initialValue: Double(preferences.fontSizeSp))
        _lineSpacingDraft = State(initialValue: Double(preferences.lineSpacing))
        _rulerPositionDraft = State(initialValue: Double(preferences.readingRulerPosition))
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Settings")
                    .font(.title3.bold())
                    .foregroundColor(colors.onSurface)
                Spacer()
                if let onBookNoteClick {
                    Button("Book note", action: onBookNoteClick)
                        .font(.subheadline.bold())
                        .foregroundColor(colors.primary)
                        .accessibilityIdentifier("settings_book_note_button")
                }
                Button("Done") {
                    commitDraftsAndDismiss()
                }
                .font(.subheadline.bold())
                .foregroundColor(colors.primary)
                .accessibilityIdentifier("settings_done_button")
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 12)

            Divider().background(colors.outline)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    settingsSection("Theme") {
                        segmentedGrid(
                            items: ReaderThemeMode.allCases,
                            selected: preferences.themeMode,
                            label: { $0.label },
                            onSelect: { mode in
                                var updated = preferences
                                updated.themeMode = mode
                                onPreferencesChange(updated)
                            }
                        )
                    }

                    if showLanguageSelector {
                        languageSelectorSection
                    }

                    if showReadingControls {
                        settingsSection("Orientation") {
                            segmentedGrid(
                                items: ReaderOrientationMode.allCases,
                                selected: preferences.orientationMode,
                                label: { $0.label },
                                onSelect: { mode in
                                    var updated = preferences
                                    updated.orientationMode = mode
                                    onPreferencesChange(updated)
                                }
                            )
                        }

                        settingsSection("Font") {
                            segmentedGrid(
                                items: ReaderFontChoice.allCases,
                                selected: preferences.fontChoice,
                                label: { $0.label },
                                onSelect: { choice in
                                    var updated = preferences
                                    updated.fontChoice = choice
                                    onPreferencesChange(updated)
                                }
                            )
                        }

                        settingsSlider(
                            label: "Font size",
                            valueLabel: "\(Int(fontSizeDraft.rounded()))sp",
                            value: $fontSizeDraft,
                            range: 12...40,
                            step: 1.0,
                            onCommit: {
                                var updated = preferences
                                updated.fontSizeSp = min(max(Int(fontSizeDraft.rounded()), 12), 40)
                                onPreferencesChange(updated)
                            }
                        )

                        settingsSlider(
                            label: "Line spacing",
                            valueLabel: "\(Int((lineSpacingDraft * 10).rounded())) / 10 x",
                            value: $lineSpacingDraft,
                            range: 1.2...2.4,
                            step: 0.1,
                            onCommit: {
                                var updated = preferences
                                updated.lineSpacing = Float(min(max(lineSpacingDraft, 1.2), 2.4))
                                onPreferencesChange(updated)
                            }
                        )

                        settingsSection("Page Navigation") {
                            segmentedGrid(
                                items: ReaderNavigationMode.allCases,
                                selected: preferences.navigationMode,
                                label: { $0.label },
                                onSelect: { mode in
                                    var updated = preferences
                                    updated.navigationMode = mode
                                    onPreferencesChange(updated)
                                }
                            )
                        }

                        if preferences.navigationMode == .buttons {
                            collapsibleSection(title: "Button layout", expanded: $buttonLayoutExpanded) {
                                segmentedGrid(
                                    items: ReaderButtonLayout.allCases,
                                    selected: preferences.buttonLayout,
                                    label: { $0.label },
                                    onSelect: { layout in
                                        var updated = preferences
                                        updated.buttonLayout = layout
                                        onPreferencesChange(updated)
                                    }
                                )
                                binaryRow(label: "Invert scrolling", checked: preferences.invertScrolling) { checked in
                                    var updated = preferences
                                    updated.invertScrolling = checked
                                    onPreferencesChange(updated)
                                }
                            }
                        }

                        if showExtractedTextToggle {
                            binaryRow(label: "Extract text", checked: pdfExtractedTextEnabled) { checked in
                                onExtractedTextToggle?(checked)
                            }
                        }

                        collapsibleSection(title: "Additional settings", expanded: $additionalExpanded) {
                            binaryRow(label: "Reading ruler", checked: preferences.readingRuler) { checked in
                                var updated = preferences
                                updated.readingRuler = checked
                                updated.readingRulerPosition = sanitizeReadingRulerPosition(Float(rulerPositionDraft))
                                onPreferencesChange(updated)
                            }

                            if preferences.readingRuler {
                                settingsSlider(
                                    label: "Ruler position",
                                    valueLabel: readingRulerPositionLabel(Float(rulerPositionDraft)),
                                    value: $rulerPositionDraft,
                                    range: Double(ReaderRulerPositionMin)...Double(ReaderRulerPositionMax),
                                    step: 0.05,
                                    onCommit: {
                                        let sanitized = sanitizeReadingRulerPosition(Float(rulerPositionDraft))
                                        rulerPositionDraft = Double(sanitized)
                                        var updated = preferences
                                        updated.readingRulerPosition = sanitized
                                        onPreferencesChange(updated)
                                    }
                                )
                            }

                            binaryRow(label: "Keep screen on", checked: preferences.keepScreenOn) { checked in
                                var updated = preferences
                                updated.keepScreenOn = checked
                                onPreferencesChange(updated)
                            }

                            binaryRow(label: "Volume buttons turn pages", checked: preferences.volumeButtonsTurnPages) { checked in
                                var updated = preferences
                                updated.volumeButtonsTurnPages = checked
                                onPreferencesChange(updated)
                            }

                            if preferences.volumeButtonsTurnPages {
                                binaryRow(label: "Invert volume buttons", checked: preferences.invertVolumeButtons) { checked in
                                    var updated = preferences
                                    updated.invertVolumeButtons = checked
                                    onPreferencesChange(updated)
                                }
                            }

                            if showOpenPreviousChapterAtEnd {
                                binaryRow(label: "Open previous chapter at end", checked: preferences.openPreviousChapterAtEnd) { checked in
                                    var updated = preferences
                                    updated.openPreviousChapterAtEnd = checked
                                    onPreferencesChange(updated)
                                }
                            }

                            binaryRow(label: "Vibrate on page turn", checked: preferences.vibrateOnPageTurn) { checked in
                                var updated = preferences
                                updated.vibrateOnPageTurn = checked
                                onPreferencesChange(updated)
                            }
                        }
                    }

                    if showGuideIconToggle {
                        binaryRow(label: "Guide Icon", checked: preferences.showGuideIcon) { checked in
                            var updated = preferences
                            updated.showGuideIcon = checked
                            onPreferencesChange(updated)
                        }
                    }

                    Text("Version: Areada-1.1.4")
                        .font(.caption)
                        .foregroundColor(colors.onSurfaceVariant)
                        .padding(.top, 8)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
        }
        .background(colors.surface)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader_settings_sheet")
    }

    private var languageSelectorSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                languageExpanded.toggle()
            } label: {
                HStack {
                    Text("Language")
                        .font(.subheadline.bold())
                        .foregroundColor(colors.onSurface)
                    Spacer()
                    Image(systemName: languageExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption)
                        .foregroundColor(colors.onSurfaceVariant)
                }
            }
            .buttonStyle(.plain)

            if languageExpanded {
                segmentedGrid(
                    items: ReaderLanguageMode.allCases,
                    selected: preferences.languageMode,
                    label: { $0.displayLabel },
                    onSelect: { mode in
                        var updated = preferences
                        updated.languageMode = mode
                        onPreferencesChange(updated)
                    }
                )
            }
        }
    }

    private func settingsSection<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.bold())
                .foregroundColor(colors.onSurface)
            content()
        }
    }

    private func collapsibleSection<Content: View>(
        title: String,
        expanded: Binding<Bool>,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                expanded.wrappedValue.toggle()
            } label: {
                HStack {
                    Text(title)
                        .font(.subheadline.bold())
                        .foregroundColor(colors.onSurface)
                    Spacer()
                    Image(systemName: expanded.wrappedValue ? "chevron.up" : "chevron.down")
                        .font(.caption)
                        .foregroundColor(colors.onSurface)
                }
            }
            .buttonStyle(.plain)

            if expanded.wrappedValue {
                VStack(alignment: .leading, spacing: 12) {
                    content()
                }
            }
        }
    }

    private func segmentedGrid<T: Equatable>(
        items: [T],
        selected: T,
        label: (T) -> String,
        onSelect: (T) -> Void
    ) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)
        return LazyVGrid(columns: columns, spacing: 8) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                let isSelected = item == selected
                Button {
                    onSelect(item)
                } label: {
                    Text(label(item))
                        .font(.subheadline)
                        .foregroundColor(isSelected ? colors.onPrimary : colors.onSurfaceVariant)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                        .background(isSelected ? colors.primary : colors.surfaceVariant)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func settingsSlider(
        label: String,
        valueLabel: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        onCommit: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label)
                    .font(.subheadline.bold())
                    .foregroundColor(colors.onSurface)
                Spacer()
                Text(valueLabel)
                    .font(.subheadline)
                    .foregroundColor(colors.onSurfaceVariant)
            }
            HStack(spacing: 8) {
                Button {
                    value.wrappedValue = max(range.lowerBound, value.wrappedValue - step)
                    onCommit()
                } label: {
                    Image(systemName: "minus")
                        .font(.caption.bold())
                        .frame(width: 32, height: 32)
                        .background(colors.surfaceVariant)
                        .foregroundColor(colors.onSurface)
                }
                .buttonStyle(.plain)

                Slider(value: value, in: range, step: step, onEditingChanged: { editing in
                    if !editing { onCommit() }
                })
                    .tint(colors.primary)

                Button {
                    value.wrappedValue = min(range.upperBound, value.wrappedValue + step)
                    onCommit()
                } label: {
                    Image(systemName: "plus")
                        .font(.caption.bold())
                        .frame(width: 32, height: 32)
                        .background(colors.surfaceVariant)
                        .foregroundColor(colors.onSurface)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func binaryRow(
        label: String,
        checked: Bool,
        onCheckedChange: @escaping (Bool) -> Void
    ) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.subheadline.bold())
                .foregroundColor(colors.onSurface)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer()
            HStack(spacing: 6) {
                binaryButton(title: "ON", selected: checked) {
                    if !checked { onCheckedChange(true) }
                }
                binaryButton(title: "OFF", selected: !checked) {
                    if checked { onCheckedChange(false) }
                }
            }
        }
    }

    private func binaryButton(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.bold())
                .foregroundColor(selected ? colors.onPrimary : colors.onSurfaceVariant)
                .frame(width: 50, height: 32)
                .background(selected ? colors.primary : colors.surfaceVariant)
        }
        .buttonStyle(.plain)
    }

    private func commitDraftsAndDismiss() {
        let finalFontSize = min(max(Int(fontSizeDraft.rounded()), 12), 40)
        let finalLineSpacing = Float(min(max(lineSpacingDraft, 1.2), 2.4))
        let finalRulerPos = sanitizeReadingRulerPosition(Float(rulerPositionDraft))
        var updated = preferences
        var needsCommit = false
        if finalFontSize != preferences.fontSizeSp {
            updated.fontSizeSp = finalFontSize
            needsCommit = true
        }
        if abs(finalLineSpacing - preferences.lineSpacing) > 0.0001 {
            updated.lineSpacing = finalLineSpacing
            needsCommit = true
        }
        if abs(finalRulerPos - preferences.readingRulerPosition) > 0.0001 {
            updated.readingRulerPosition = finalRulerPos
            needsCommit = true
        }
        if needsCommit {
            onPreferencesChange(updated)
        }
        onDismiss()
    }
}
