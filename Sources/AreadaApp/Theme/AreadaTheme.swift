// SPDX-License-Identifier: AGPL-3.0-only
import SwiftUI
import UIKit
import AreadaCore

public struct AreadaColorScheme {
    public let primary: Color
    public let onPrimary: Color
    public let primaryContainer: Color
    public let onPrimaryContainer: Color
    public let secondary: Color
    public let onSecondary: Color
    public let background: Color
    public let onBackground: Color
    public let surface: Color
    public let onSurface: Color
    public let surfaceVariant: Color
    public let onSurfaceVariant: Color
    public let outline: Color

    public static func forMode(_ mode: ReaderThemeMode, systemDark: Bool) -> AreadaColorScheme {
        switch mode {
        case .light:
            return AreadaColorScheme(
                primary: Color(hex: "#111111"),
                onPrimary: Color(hex: "#F4F2EB"),
                primaryContainer: Color(hex: "#DDD9D2"),
                onPrimaryContainer: Color(hex: "#111111"),
                secondary: Color(hex: "#59564E"),
                onSecondary: Color(hex: "#F7F4EC"),
                background: Color(hex: "#F4F2EB"),
                onBackground: Color(hex: "#111111"),
                surface: Color(hex: "#FFFCF7"),
                onSurface: Color(hex: "#111111"),
                surfaceVariant: Color(hex: "#E8E4DA"),
                onSurfaceVariant: Color(hex: "#666157"),
                outline: Color(hex: "#D4CEC3")
            )
        case .sepia:
            return AreadaColorScheme(
                primary: Color(hex: "#2C241B"),
                onPrimary: Color(hex: "#FBF2E2"),
                primaryContainer: Color(hex: "#E7D8BD"),
                onPrimaryContainer: Color(hex: "#2C241B"),
                secondary: Color(hex: "#6B5A46"),
                onSecondary: Color(hex: "#FBF2E2"),
                background: Color(hex: "#F3E7CF"),
                onBackground: Color(hex: "#2C241B"),
                surface: Color(hex: "#FBF2E2"),
                onSurface: Color(hex: "#2C241B"),
                surfaceVariant: Color(hex: "#E7D8BD"),
                onSurfaceVariant: Color(hex: "#6E5B46"),
                outline: Color(hex: "#D3BFA4")
            )
        case .dark:
            return AreadaColorScheme(
                primary: Color(hex: "#F5F1E6"),
                onPrimary: Color(hex: "#0F0F10"),
                primaryContainer: Color(hex: "#34343A"),
                onPrimaryContainer: Color(hex: "#F5F1E6"),
                secondary: Color(hex: "#CFC8BA"),
                onSecondary: Color(hex: "#111111"),
                background: Color(hex: "#0F0F10"),
                onBackground: Color(hex: "#F5F1E6"),
                surface: Color(hex: "#171719"),
                onSurface: Color(hex: "#F5F1E6"),
                surfaceVariant: Color(hex: "#242428"),
                onSurfaceVariant: Color(hex: "#AAA79D"),
                outline: Color(hex: "#34343A")
            )
        case .sage:
            return AreadaColorScheme(
                primary: Color(hex: "#315E3B"),
                onPrimary: Color(hex: "#FAFFF6"),
                primaryContainer: Color(hex: "#DDE9D6"),
                onPrimaryContainer: Color(hex: "#172014"),
                secondary: Color(hex: "#52614B"),
                onSecondary: Color(hex: "#FAFFF6"),
                background: Color(hex: "#EEF4EA"),
                onBackground: Color(hex: "#172014"),
                surface: Color(hex: "#FAFFF6"),
                onSurface: Color(hex: "#172014"),
                surfaceVariant: Color(hex: "#DDE9D6"),
                onSurfaceVariant: Color(hex: "#5A6654"),
                outline: Color(hex: "#C8D7C0")
            )
        case .blush:
            return AreadaColorScheme(
                primary: Color(hex: "#8A3E4D"),
                onPrimary: Color(hex: "#FFF8FA"),
                primaryContainer: Color(hex: "#F0DDE2"),
                onPrimaryContainer: Color(hex: "#241719"),
                secondary: Color(hex: "#72565C"),
                onSecondary: Color(hex: "#FFF8FA"),
                background: Color(hex: "#F8EEF1"),
                onBackground: Color(hex: "#241719"),
                surface: Color(hex: "#FFF8FA"),
                onSurface: Color(hex: "#241719"),
                surfaceVariant: Color(hex: "#F0DDE2"),
                onSurfaceVariant: Color(hex: "#6E5960"),
                outline: Color(hex: "#E0C7CD")
            )
        case .system:
            if systemDark {
                return AreadaColorScheme(
                    primary: Color(hex: "#F5F1E6"),
                    onPrimary: Color(hex: "#0F0F10"),
                    primaryContainer: Color(hex: "#34343A"),
                    onPrimaryContainer: Color(hex: "#F5F1E6"),
                    secondary: Color(hex: "#CFC8BA"),
                    onSecondary: Color(hex: "#111111"),
                    background: Color(hex: "#0F0F10"),
                    onBackground: Color(hex: "#F5F1E6"),
                    surface: Color(hex: "#171719"),
                    onSurface: Color(hex: "#F5F1E6"),
                    surfaceVariant: Color(hex: "#242428"),
                    onSurfaceVariant: Color(hex: "#AAA79D"),
                    outline: Color(hex: "#34343A")
                )
            } else {
                return AreadaColorScheme(
                    primary: Color(hex: "#111111"),
                    onPrimary: Color(hex: "#F4F2EB"),
                    primaryContainer: Color(hex: "#DDD9D2"),
                    onPrimaryContainer: Color(hex: "#111111"),
                    secondary: Color(hex: "#59564E"),
                    onSecondary: Color(hex: "#F7F4EC"),
                    background: Color(hex: "#F4F2EB"),
                    onBackground: Color(hex: "#111111"),
                    surface: Color(hex: "#FFFCF7"),
                    onSurface: Color(hex: "#111111"),
                    surfaceVariant: Color(hex: "#E8E4DA"),
                    onSurfaceVariant: Color(hex: "#666157"),
                    outline: Color(hex: "#D4CEC3")
                )
            }
        }
    }

    public func renderPalette(for mode: ReaderThemeMode) -> ReaderRenderPalette {
        if mode == .system {
            return ReaderRenderPalette(
                backgroundHex: background.hexString,
                surfaceHex: surface.hexString,
                textHex: onBackground.hexString,
                mutedHex: outline.hexString,
                accentHex: primary.hexString,
                onSurfaceVariantHex: onSurfaceVariant.hexString
            )
        }
        return mode.renderPalette()
    }
}

public extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 3:
            r = ((int >> 8) & 0xF) * 17
            g = ((int >> 4) & 0xF) * 17
            b = (int & 0xF) * 17
        case 6:
            r = (int >> 16) & 0xFF
            g = (int >> 8) & 0xFF
            b = int & 0xFF
        default:
            r = 0; g = 0; b = 0
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }

    var hexString: String {
        let ui = UIColor(self)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        if ui.getRed(&r, green: &g, blue: &b, alpha: &a) {
            let ri = Int(round(r * 255))
            let gi = Int(round(g * 255))
            let bi = Int(round(b * 255))
            return String(format: "#%02X%02X%02X", ri, gi, bi)
        }
        return "#000000"
    }
}

public extension ReaderFontChoice {
    var swiftUIFont: Font {
        switch self {
        case .serif: return .system(.body, design: .serif)
        case .sans: return .system(.body, design: .default)
        case .mono: return .system(.body, design: .monospaced)
        }
    }

    func sizedFont(size: CGFloat) -> Font {
        switch self {
        case .serif: return .system(size: size, design: .serif)
        case .sans: return .system(size: size, design: .default)
        case .mono: return .system(size: size, design: .monospaced)
        }
    }
}

public struct AreadaThemeEnvironmentKey: EnvironmentKey {
    public static let defaultValue = AreadaColorScheme.forMode(.light, systemDark: false)
}

public extension EnvironmentValues {
    var areadaColors: AreadaColorScheme {
        get { self[AreadaThemeEnvironmentKey.self] }
        set { self[AreadaThemeEnvironmentKey.self] = newValue }
    }
}

public enum AreadaFilePickerSupport {
    public static let supportedExtensions: [String] = [
        "epub", "pdf", "txt", "fb2", "fbz", "md", "markdown",
        "zip", "7z", "tar", "gz", "tgz", "bz2", "tbz2", "xz", "txz", "rar",
        "fb2.zip", "epub.zip"
    ]
}
