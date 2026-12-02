import AppKit
import SwiftUI

/// Colors, type and sizes of the settings window. Surfaces are translucent, so that the blur behind the window
/// shows through all of them; the brand colors are those of the app icon.
enum SettingsTheme {
    static let bodyFont = Font.system(size: 13)
    static let smallFont = Font.system(size: 12)
    static let headingFont = Font.system(size: 12, weight: .semibold)
    static let captionFont = Font.system(size: 11.5)
    static let titleFont = Font.system(size: 23, weight: .bold)

    static let cardCornerRadius: CGFloat = 16
    static let pageWidthLimit: CGFloat = 580
    static let pageInset: CGFloat = 24
    static let pageBottomInset: CGFloat = 16
    static let headerSpacing: CGFloat = 14
    static let groupSpacing: CGFloat = 13
    static let columnSpacing: CGFloat = 14
    static let rowInset: CGFloat = 14
    static let rowMinHeight: CGFloat = 42

    static let text = Color.lightDark(NSColor(hex: 0x1D1D1F), NSColor(hex: 0xF5F5F7))
    static let dim = Color.lightDark(NSColor(hex: 0x1D1D1F, alpha: 0.74), NSColor(hex: 0xF5F5F7, alpha: 0.78))
    static let faint = Color.lightDark(NSColor(hex: 0x1D1D1F, alpha: 0.42), NSColor(hex: 0xF5F5F7, alpha: 0.46))

    /// All that is laid over the sidebar's material: a blue that sets it apart from the pages over any background,
    /// saturated and very thin so that the sidebar stays about as clear as the material itself.
    static let sidebarTint = Color.lightDark(NSColor(hex: 0x2F63FF, alpha: 0.11), NSColor(hex: 0x4150E6, alpha: 0.15))
    static let sidebarItem = Color.lightDark(NSColor(hex: 0xFFFFFF, alpha: 0.34), NSColor(hex: 0x05070F, alpha: 0.34))
    static let sidebarItemHover = Color.lightDark(NSColor(hex: 0xFFFFFF, alpha: 0.58), NSColor(hex: 0x05070F, alpha: 0.44))
    /// The pill under the selected page; in dark mode it deepens the glass, so that the icon's colors stand out.
    static let marker = Color.lightDark(NSColor(hex: 0xFFFFFF, alpha: 0.88), NSColor(hex: 0x080A16, alpha: 0.58))
    static let divider = Color.lightDark(NSColor(hex: 0x000000, alpha: 0.12), NSColor(hex: 0x000000, alpha: 0.4))
    /// Over the material under the pages: brightens it in light mode and deepens it in dark mode.
    static let pageVeil = Color.lightDark(NSColor(hex: 0xFFFFFF, alpha: 0.42), NSColor(hex: 0x0E1016, alpha: 0.5))
    static let violetWash = Color.lightDark(NSColor(hex: 0xC9B4FF, alpha: 0.28), NSColor(hex: 0x8C55FF, alpha: 0.12))
    static let roseWash = Color.lightDark(NSColor(hex: 0xFFC0DA, alpha: 0.28), NSColor(hex: 0xFF55A8, alpha: 0.06))

    static let card = Color.lightDark(NSColor(hex: 0xFFFFFF, alpha: 0.52), NSColor(hex: 0xFFFFFF, alpha: 0.075))
    /// Controls and other pieces lying on a card.
    static let raised = Color.lightDark(NSColor(hex: 0xFFFFFF, alpha: 0.86), NSColor(hex: 0xFFFFFF, alpha: 0.16))
    /// Pieces floating over the content, over their own blur.
    static let floating = Color.lightDark(NSColor(hex: 0xFCFCFF, alpha: 0.78), NSColor(hex: 0x26283A, alpha: 0.8))
    static let rimTop = Color.lightDark(NSColor(hex: 0xFFFFFF, alpha: 0.95), NSColor(hex: 0xFFFFFF, alpha: 0.2))
    static let rimEdge = Color.lightDark(NSColor(hex: 0x1D1D1F, alpha: 0.08), NSColor(hex: 0xFFFFFF, alpha: 0.08))
    static let hairline = Color.lightDark(NSColor(hex: 0x000000, alpha: 0.075), NSColor(hex: 0xFFFFFF, alpha: 0.09))
    static let hover = Color.lightDark(NSColor(hex: 0x000000, alpha: 0.045), NSColor(hex: 0xFFFFFF, alpha: 0.07))
    static let track = Color.lightDark(NSColor(hex: 0x767680, alpha: 0.18), NSColor(hex: 0x767680, alpha: 0.36))

    static let accent = Color.lightDark(NSColor(hex: 0x4A6CFF), NSColor(hex: 0x6B8CFF))
    /// The accent, deepened or lightened until it reads as text on glass.
    static let accentText = Color.lightDark(NSColor(hex: 0x2747C8), NSColor(hex: 0xB8DCFF))
    static let accentSoft = Color.lightDark(NSColor(hex: 0x5674FF, alpha: 0.2), NSColor(hex: 0x6B8CFF, alpha: 0.26))
    static let goodText = Color.lightDark(NSColor(hex: 0x17702F), NSColor(hex: 0x6BE88C))
    static let goodSoft = Color.lightDark(NSColor(hex: 0x34C759, alpha: 0.18), NSColor(hex: 0x34C759, alpha: 0.24))
    static let warning = Color.lightDark(NSColor(hex: 0x9A4D00), NSColor(hex: 0xFFAE33))
    static let warningSoft = Color.lightDark(NSColor(hex: 0xFF9500, alpha: 0.18), NSColor(hex: 0xFF9F0A, alpha: 0.22))
    static let runningDot = NSColor(hex: 0x30C85A)
    static let warningDot = NSColor(hex: 0xFF9F0A)
    static let idleDot = NSColor(hex: 0x9A9AA2)

    /// The app icon's sky running into violet: switches, sliders and the main actions.
    static let brand = LinearGradient(stops: brandStops, startPoint: .topLeading, endPoint: .bottomTrailing)
    static let brandStops = [
        Gradient.Stop(color: Color(hex: 0x4F94FF), location: 0),
        Gradient.Stop(color: Color(hex: 0x6A5CF6), location: 0.55),
        Gradient.Stop(color: Color(hex: 0xB65BE0), location: 1),
    ]
    static let brandGlow = Color(nsColor: NSColor(hex: 0x6052F0, alpha: 0.36))
    /// Under a row lifted off its card.
    static let liftShadow = Color(nsColor: NSColor(hex: 0x141450, alpha: 0.36))

    static let previewSky = [Color.lightDark(NSColor(hex: 0xBFD8FF), NSColor(hex: 0x182458)),
                             Color.lightDark(NSColor(hex: 0xE4D6FF), NSColor(hex: 0x2A1A5C))]
    static let previewFarHill = [Color.lightDark(NSColor(hex: 0x7FA8FF), NSColor(hex: 0x3550C8)),
                                 Color.lightDark(NSColor(hex: 0xB793FF), NSColor(hex: 0x6A3FC0))]
    static let previewNearHill = [Color.lightDark(NSColor(hex: 0x8F7CF5), NSColor(hex: 0x4A2E9E)),
                                  Color.lightDark(NSColor(hex: 0xFF9CC6), NSColor(hex: 0x9C3F7E))]
    static let previewMenuBar = Color.lightDark(NSColor(hex: 0xFFFFFF, alpha: 0.45), NSColor(hex: 0x000000, alpha: 0.28))
    static let previewPressedItem = Color.lightDark(NSColor(hex: 0x000000, alpha: 0.1), NSColor(hex: 0xFFFFFF, alpha: 0.18))
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(nsColor: NSColor(hex: hex))
    }

    /// A color that follows the window's appearance.
    static func lightDark(_ light: NSColor, _ dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }
}
