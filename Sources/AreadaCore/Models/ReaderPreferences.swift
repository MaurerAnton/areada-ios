// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

public enum ReaderThemeMode: String, CaseIterable, Sendable, Codable, Equatable {
    case light = "LIGHT"
    case sepia = "SEPIA"
    case dark = "DARK"
    case sage = "SAGE"
    case blush = "BLUSH"
    case system = "ANDROID"

    public var label: String {
        switch self {
        case .light: return "Day"
        case .sepia: return "Sepia"
        case .dark: return "Dark"
        case .sage: return "Sage"
        case .blush: return "Blush"
        case .system: return "System"
        }
    }

    public var isDarkBackground: Bool {
        self == .dark
    }
}

public enum ReaderFontChoice: String, CaseIterable, Sendable, Codable, Equatable {
    case serif = "SERIF"
    case sans = "SANS"
    case mono = "MONO"

    public var label: String {
        switch self {
        case .serif: return "Serif"
        case .sans: return "Sans"
        case .mono: return "Mono"
        }
    }

    public var cssFamily: String {
        switch self {
        case .serif:
            return "Georgia, 'Times New Roman', serif"
        case .sans:
            return "system-ui, -apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif"
        case .mono:
            return "ui-monospace, 'SFMono-Regular', 'Cascadia Mono', 'Courier New', monospace"
        }
    }
}

public enum ReaderOrientationMode: String, CaseIterable, Sendable, Codable, Equatable {
    case portrait = "Portrait"
    case landscape = "Landscape"
    case followSystem = "FollowSystem"

    public var label: String {
        switch self {
        case .portrait: return "Portrait"
        case .landscape: return "Landscape"
        case .followSystem: return "Follow System"
        }
    }
}

public func readerOrientationModeFromName(_ name: String?) -> ReaderOrientationMode {
    guard let name, let mode = ReaderOrientationMode(rawValue: name) else {
        return .followSystem
    }
    return mode
}

public enum ReaderNavigationMode: String, CaseIterable, Sendable, Codable, Equatable {
    case swipe = "SWIPE"
    case tap = "TAP"
    case buttons = "BUTTONS"

    public var label: String {
        switch self {
        case .swipe: return "Swipe"
        case .tap: return "Tap"
        case .buttons: return "Buttons"
        }
    }
}

public func readerNavigationModeFromName(_ name: String?) -> ReaderNavigationMode {
    guard let name, let mode = ReaderNavigationMode(rawValue: name) else {
        return .swipe
    }
    return mode
}

public enum ReaderButtonLayout: String, CaseIterable, Sendable, Codable, Equatable {
    case `default` = "DEFAULT"
    case inverted = "INVERTED"
    case symmetric = "SYMMETRIC"
    case vertical = "VERTICAL"
    case verticalFirst = "VERTICAL_FIRST"
    case pageFirst = "PAGE_FIRST"

    public var label: String {
        switch self {
        case .default: return "< v ^ >"
        case .inverted: return "> ^ v <"
        case .symmetric: return "v < > ^"
        case .vertical: return "^ v < >"
        case .verticalFirst: return "v ^ > <"
        case .pageFirst: return "< > ^ v"
        }
    }
}

public func readerButtonLayoutFromName(_ name: String?) -> ReaderButtonLayout {
    guard let name, let layout = ReaderButtonLayout(rawValue: name) else {
        return .default
    }
    return layout
}

public enum ReaderLanguageMode: String, CaseIterable, Sendable, Codable, Equatable {
    case system = "System"
    case english = "English"
    case russian = "Russian"
    case spanish = "Spanish"
    case nepali = "Nepali"
    case portugueseBrazil = "PortugueseBrazil"
    case chineseSimplified = "ChineseSimplified"

    public var localeTag: String? {
        switch self {
        case .system: return nil
        case .english: return "en"
        case .russian: return "ru"
        case .spanish: return "es"
        case .nepali: return "ne"
        case .portugueseBrazil: return "pt-BR"
        case .chineseSimplified: return "zh-CN"
        }
    }

    public var displayLabel: String {
        switch self {
        case .system: return "System"
        case .english: return "English"
        case .russian: return "Russian"
        case .spanish: return "Spanish"
        case .nepali: return "Nepali"
        case .portugueseBrazil: return "Português"
        case .chineseSimplified: return "Simplified Chinese"
        }
    }
}

public func readerLanguageModeFromName(_ name: String?) -> ReaderLanguageMode {
    guard let name, let mode = ReaderLanguageMode(rawValue: name) else {
        return .system
    }
    return mode
}

public let ReaderRulerPositionDefault: Float = 0.50
public let ReaderRulerPositionMin: Float = 0.15
public let ReaderRulerPositionMax: Float = 0.85

public struct ReaderPreferences: Equatable, Sendable, Codable {
    public var themeMode: ReaderThemeMode
    public var fontChoice: ReaderFontChoice
    public var languageMode: ReaderLanguageMode
    public var orientationMode: ReaderOrientationMode
    public var navigationMode: ReaderNavigationMode
    public var fontSizeSp: Int
    public var lineSpacing: Float
    public var keepScreenOn: Bool
    public var volumeButtonsTurnPages: Bool
    public var invertVolumeButtons: Bool
    public var readingRuler: Bool
    public var readingRulerPosition: Float
    public var showGuideIcon: Bool
    public var openPreviousChapterAtEnd: Bool
    public var vibrateOnPageTurn: Bool
    public var invertScrolling: Bool
    public var buttonLayout: ReaderButtonLayout

    public init(
        themeMode: ReaderThemeMode = .light,
        fontChoice: ReaderFontChoice = .serif,
        languageMode: ReaderLanguageMode = .system,
        orientationMode: ReaderOrientationMode = .followSystem,
        navigationMode: ReaderNavigationMode = .swipe,
        fontSizeSp: Int = 18,
        lineSpacing: Float = 1.7,
        keepScreenOn: Bool = false,
        volumeButtonsTurnPages: Bool = false,
        invertVolumeButtons: Bool = false,
        readingRuler: Bool = false,
        readingRulerPosition: Float = ReaderRulerPositionDefault,
        showGuideIcon: Bool = true,
        openPreviousChapterAtEnd: Bool = false,
        vibrateOnPageTurn: Bool = false,
        invertScrolling: Bool = true,
        buttonLayout: ReaderButtonLayout = .default
    ) {
        self.themeMode = themeMode
        self.fontChoice = fontChoice
        self.languageMode = languageMode
        self.orientationMode = orientationMode
        self.navigationMode = navigationMode
        self.fontSizeSp = fontSizeSp
        self.lineSpacing = lineSpacing
        self.keepScreenOn = keepScreenOn
        self.volumeButtonsTurnPages = volumeButtonsTurnPages
        self.invertVolumeButtons = invertVolumeButtons
        self.readingRuler = readingRuler
        self.readingRulerPosition = readingRulerPosition
        self.showGuideIcon = showGuideIcon
        self.openPreviousChapterAtEnd = openPreviousChapterAtEnd
        self.vibrateOnPageTurn = vibrateOnPageTurn
        self.invertScrolling = invertScrolling
        self.buttonLayout = buttonLayout
    }
}

public func sanitizeReaderPreferences(_ preferences: ReaderPreferences) -> ReaderPreferences {
    var copy = preferences
    copy.fontSizeSp = min(max(preferences.fontSizeSp, 12), 40)
    copy.lineSpacing = min(max(preferences.lineSpacing, 1.2), 2.4)
    copy.readingRulerPosition = sanitizeReadingRulerPosition(preferences.readingRulerPosition)
    return copy
}

public func sanitizeReadingRulerPosition(_ position: Float) -> Float {
    let snapped = (position * 20.0).rounded() / 20.0
    return min(max(snapped, ReaderRulerPositionMin), ReaderRulerPositionMax)
}

public func readingRulerPositionLabel(_ position: Float) -> String {
    let pct = Int((sanitizeReadingRulerPosition(position) * 100.0).rounded())
    return "\(pct)%"
}

public struct ReaderRenderPalette: Equatable, Sendable {
    public var backgroundHex: String
    public var surfaceHex: String
    public var textHex: String
    public var mutedHex: String
    public var accentHex: String
    public var onSurfaceVariantHex: String

    public init(
        backgroundHex: String,
        surfaceHex: String,
        textHex: String,
        mutedHex: String,
        accentHex: String,
        onSurfaceVariantHex: String
    ) {
        self.backgroundHex = backgroundHex
        self.surfaceHex = surfaceHex
        self.textHex = textHex
        self.mutedHex = mutedHex
        self.accentHex = accentHex
        self.onSurfaceVariantHex = onSurfaceVariantHex
    }
}

extension ReaderThemeMode {
    public func renderPalette() -> ReaderRenderPalette {
        switch self {
        case .light:
            return ReaderRenderPalette(
                backgroundHex: "#F6F4EE",
                surfaceHex: "#FFFCF7",
                textHex: "#111111",
                mutedHex: "#D6D1C6",
                accentHex: "#6F4BB8",
                onSurfaceVariantHex: "#666157"
            )
        case .sepia:
            return ReaderRenderPalette(
                backgroundHex: "#F3E7CF",
                surfaceHex: "#FBF2E2",
                textHex: "#2C241B",
                mutedHex: "#D3BFA4",
                accentHex: "#744BA2",
                onSurfaceVariantHex: "#6E5B46"
            )
        case .dark:
            return ReaderRenderPalette(
                backgroundHex: "#0F0F10",
                surfaceHex: "#171719",
                textHex: "#F5F1E6",
                mutedHex: "#34343A",
                accentHex: "#C4A7FF",
                onSurfaceVariantHex: "#AAA79D"
            )
        case .sage:
            return ReaderRenderPalette(
                backgroundHex: "#EEF4EA",
                surfaceHex: "#FAFFF6",
                textHex: "#172014",
                mutedHex: "#C8D7C0",
                accentHex: "#6552A8",
                onSurfaceVariantHex: "#5A6654"
            )
        case .blush:
            return ReaderRenderPalette(
                backgroundHex: "#F8EEF1",
                surfaceHex: "#FFF8FA",
                textHex: "#241719",
                mutedHex: "#E0C7CD",
                accentHex: "#8B4BB3",
                onSurfaceVariantHex: "#6E5960"
            )
        case .system:
            return ReaderRenderPalette(
                backgroundHex: "#F4F2EB",
                surfaceHex: "#FFFCF7",
                textHex: "#111111",
                mutedHex: "#D4CEC3",
                accentHex: "#6F4BB8",
                onSurfaceVariantHex: "#666157"
            )
        }
    }
}
