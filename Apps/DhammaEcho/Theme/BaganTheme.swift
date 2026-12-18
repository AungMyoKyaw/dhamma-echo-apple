import CoreText
import DhammaCore
import SwiftUI

#if os(macOS)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

/// Bagan Manuscript ("Monastic Lacquer & Raw Cotton") visual tokens from DESIGN.md.
/// Adapted cleanly for Hybrid native Apple chrome on macOS, iOS, iPadOS, and watchOS.
public enum BaganTheme {
    public struct Palette: Sendable {
        public let paper: Color
        public let surface: Color
        public let surfaceSoft: Color
        public let ink: Color
        public let inkMuted: Color
        public let inkSubtle: Color
        public let lacquer: Color
        public let lacquerStrong: Color
        public let lacquerSoft: Color
        public let onLacquer: Color
        public let gold: Color
        public let goldSoft: Color
        public let sage: Color
        public let sageSoft: Color
        public let rule: Color
        public let danger: Color
        public let dangerSoft: Color
    }

    public static let light = Palette(
        paper: Color(hex: 0xFAF8F3),
        surface: Color(hex: 0xFFFFFF),
        surfaceSoft: Color(hex: 0xF2EFE7),
        ink: Color(hex: 0x1A1918),
        inkMuted: Color(hex: 0x635E57),
        inkSubtle: Color(hex: 0x8A8378),
        lacquer: Color(hex: 0xB24A2B),
        lacquerStrong: Color(hex: 0x8F371D),
        lacquerSoft: Color(hex: 0xF5E4DC),
        onLacquer: Color(hex: 0xFAF8F3),
        gold: Color(hex: 0x9A742B),
        goldSoft: Color(hex: 0xF4ECDB),
        sage: Color(hex: 0x4E6E58),
        sageSoft: Color(hex: 0xE4EFE7),
        rule: Color(hex: 0xE3DDD2),
        danger: Color(hex: 0xA63329),
        dangerSoft: Color(hex: 0xF8E2DF)
    )

    public static let dark = Palette(
        paper: Color(hex: 0x141210),
        surface: Color(hex: 0x1D1A17),
        surfaceSoft: Color(hex: 0x26221E),
        ink: Color(hex: 0xF3EFE8),
        inkMuted: Color(hex: 0xA69E92),
        inkSubtle: Color(hex: 0x7A7368),
        lacquer: Color(hex: 0xE38A6B),
        lacquerStrong: Color(hex: 0xF0A58B),
        lacquerSoft: Color(hex: 0x3A241C),
        onLacquer: Color(hex: 0x141210),
        gold: Color(hex: 0xD4B06A),
        goldSoft: Color(hex: 0x332B1B),
        sage: Color(hex: 0x86B394),
        sageSoft: Color(hex: 0x1F3025),
        rule: Color(hex: 0x332E28),
        danger: Color(hex: 0xF28B82),
        dangerSoft: Color(hex: 0x3B1E1C)
    )

    public static func palette(for scheme: ColorScheme) -> Palette {
        scheme == .dark ? dark : light
    }

    public struct SealTint: Sendable {
        public let background: Color
        public let foreground: Color
    }

    public static func sealTint(for teacherId: Int64, colorScheme: ColorScheme) -> SealTint {
        let index = Int(abs(teacherId) % 6)
        if colorScheme == .dark {
            switch index {
            case 0: return SealTint(background: Color(hex: 0x3A241C), foreground: Color(hex: 0xE38A6B)) // lacquer
            case 1: return SealTint(background: Color(hex: 0x332B1B), foreground: Color(hex: 0xD4B06A)) // gold
            case 2: return SealTint(background: Color(hex: 0x1F3025), foreground: Color(hex: 0x86B394)) // sage
            case 3: return SealTint(background: Color(hex: 0x30222E), foreground: Color(hex: 0xC99BC2)) // plum
            case 4: return SealTint(background: Color(hex: 0x212933), foreground: Color(hex: 0x97B2CF)) // slate
            default: return SealTint(background: Color(hex: 0x312822), foreground: Color(hex: 0xCBB09A)) // umber
            }
        } else {
            switch index {
            case 0: return SealTint(background: Color(hex: 0xF5E4DC), foreground: Color(hex: 0x8F371D))
            case 1: return SealTint(background: Color(hex: 0xF4ECDB), foreground: Color(hex: 0x7E5D1E))
            case 2: return SealTint(background: Color(hex: 0xE4EFE7), foreground: Color(hex: 0x3B5945))
            case 3: return SealTint(background: Color(hex: 0xF0E6EE), foreground: Color(hex: 0x6F4668))
            case 4: return SealTint(background: Color(hex: 0xE5ECF2), foreground: Color(hex: 0x3F5872))
            default: return SealTint(background: Color(hex: 0xEFE8E1), foreground: Color(hex: 0x6A513E))
            }
        }
    }

    // MARK: - Typography

    public static let serifFontName = "SourceSerif4-SemiBold"

    public static func registerBundledFonts() {
        guard let url = Bundle.main.url(forResource: "source-serif-4-latin", withExtension: "ttf", subdirectory: "Fonts")
                ?? Bundle.main.url(forResource: "source-serif-4-latin", withExtension: "ttf") else {
            return
        }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }

    public static func displayFont(size: CGFloat = 28) -> Font {
        .custom("Source Serif 4", size: size, relativeTo: .largeTitle).weight(.semibold)
    }

    public static func headingFont(size: CGFloat = 22) -> Font {
        .custom("Source Serif 4", size: size, relativeTo: .title2).weight(.semibold)
    }

    public static func monogramFont(size: CGFloat) -> Font {
        .custom("Source Serif 4", size: size).weight(.semibold)
    }
}

public extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let red = Double((hex >> 16) & 0xFF) / 255.0
        let green = Double((hex >> 8) & 0xFF) / 255.0
        let blue = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: opacity)
    }
}

public extension ThemePreference {
    var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// Loads embedded teacher portraits from `Resources/Teachers/{id}.png` or `.jpg`.
public enum TeacherPortraitLoader {
    public static func portraitImage(for teacherId: Int64) -> Image? {
        let name = "\(teacherId)"
        let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Teachers")
            ?? Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "Teachers")
            ?? Bundle.main.url(forResource: name, withExtension: "png")
            ?? Bundle.main.url(forResource: name, withExtension: "jpg")
        guard let url else { return nil }
        #if os(macOS)
        guard let nsImage = NSImage(contentsOf: url) else { return nil }
        return Image(nsImage: nsImage)
        #elseif canImport(UIKit)
        guard let uiImage = UIImage(contentsOfFile: url.path) else { return nil }
        return Image(uiImage: uiImage)
        #else
        return nil
        #endif
    }
}
