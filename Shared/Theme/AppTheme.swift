import SwiftUI
import UIKit

struct AppThemePalette {
    let isDark: Bool
    let accentPrimary: Color
    let accentSoft: Color
    let accentPillFill: Color
    let onAccent: Color
    let backgroundBase: Color
    let cardSurface: Color
    let cardBorder: Color
    let dividerColor: Color
    let textPrimary: Color
    let textSecondary: Color
    let floatingSurface: Color
    let floatingSurfaceSubtle: Color
    let floatingBorder: Color
    let floatingContent: Color
    let floatingContentSecondary: Color

    static func make(settings: UserSettings) -> AppThemePalette {
        let accent = settings.accentColor
        let isDark = settings.darkMode
        if isDark {
            return AppThemePalette(
                isDark: true,
                accentPrimary: accent,
                accentSoft: accent.opacity(0.18),
                accentPillFill: accent.opacity(0.22),
                onAccent: .black,
                backgroundBase: Color(argb: 0xFF0B0D10),
                cardSurface: Color(argb: 0xFF14181F),
                cardBorder: Color.white.opacity(0.08),
                dividerColor: Color.white.opacity(0.08),
                textPrimary: Color(argb: 0xFFF3F5F8),
                textSecondary: Color(argb: 0xFF94A0B2),
                floatingSurface: Color(argb: 0xE6151921),
                floatingSurfaceSubtle: Color(argb: 0xCC1E2430),
                floatingBorder: Color.white.opacity(0.12),
                floatingContent: Color(argb: 0xFFF5F7FA),
                floatingContentSecondary: Color(argb: 0xFFA2AEBF)
            )
        } else {
            return AppThemePalette(
                isDark: false,
                accentPrimary: accent,
                accentSoft: accent.opacity(0.12),
                accentPillFill: accent.opacity(0.16),
                onAccent: .white,
                backgroundBase: Color(argb: 0xFFF6F5F1),
                cardSurface: Color(argb: 0xFFFFFFFF),
                cardBorder: Color.black.opacity(0.06),
                dividerColor: Color.black.opacity(0.06),
                textPrimary: Color(argb: 0xFF14171C),
                textSecondary: Color(argb: 0xFF6B7280),
                floatingSurface: Color(argb: 0xEBFFFFFF),
                floatingSurfaceSubtle: Color(argb: 0xD9F3F4F6),
                floatingBorder: Color.black.opacity(0.08),
                floatingContent: Color(argb: 0xFF14171C),
                floatingContentSecondary: Color(argb: 0xFF64748B)
            )
        }
    }
}

private struct AppThemePaletteKey: EnvironmentKey {
    static let defaultValue = AppThemePalette.make(settings: UserSettings())
}

extension EnvironmentValues {
    var appPalette: AppThemePalette {
        get { self[AppThemePaletteKey.self] }
        set { self[AppThemePaletteKey.self] = newValue }
    }
}

extension Color {
    init(argb: UInt32) {
        let a = Double((argb >> 24) & 0xFF) / 255.0
        let r = Double((argb >> 16) & 0xFF) / 255.0
        let g = Double((argb >> 8) & 0xFF) / 255.0
        let b = Double(argb & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
    }

    static func argbFromHue(_ hue: Double, saturation: Double = 0.78, brightness: Double = 0.88) -> UInt32 {
        let ui = UIColor(hue: CGFloat(hue), saturation: CGFloat(saturation), brightness: CGFloat(brightness), alpha: 1.0)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        let ri = UInt32(max(0, min(255, Int(round(r * 255)))))
        let gi = UInt32(max(0, min(255, Int(round(g * 255)))))
        let bi = UInt32(max(0, min(255, Int(round(b * 255)))))
        return 0xFF000000 | (ri << 16) | (gi << 8) | bi
    }

    static func hueFromArgb(_ argb: UInt32) -> Double {
        let r = CGFloat((argb >> 16) & 0xFF) / 255.0
        let g = CGFloat((argb >> 8) & 0xFF) / 255.0
        let b = CGFloat(argb & 0xFF) / 255.0
        var h: CGFloat = 0, s: CGFloat = 0, br: CGFloat = 0, a: CGFloat = 0
        UIColor(red: r, green: g, blue: b, alpha: 1.0).getHue(&h, saturation: &s, brightness: &br, alpha: &a)
        return Double(h)
    }
}
