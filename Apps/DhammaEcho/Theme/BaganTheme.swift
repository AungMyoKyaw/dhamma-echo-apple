import CoreText
import DhammaCore
import SwiftUI

#if os(macOS)
import AppKit
private typealias PlatformImage = NSImage
#elseif canImport(UIKit)
import UIKit
private typealias PlatformImage = UIImage
#endif

/// Bagan Manuscript ("Monastic Lacquer & Raw Cotton") visual tokens from DESIGN.md.
/// Adapted cleanly for Hybrid native Apple chrome on macOS, iOS, iPadOS, and watchOS.
public enum BaganTheme {
    public struct Palette: Sendable {
        public let paper: Color
        public let surface: Color
        public let surfaceSoft: Color
        public let hoverWash: Color
        public let scrubberTrack: Color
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
        hoverWash: Color(hex: 0xEBE6DA),
        scrubberTrack: Color(hex: 0xDFD9CC),
        ink: Color(hex: 0x1A1918),
        inkMuted: Color(hex: 0x57524B),
        inkSubtle: Color(hex: 0x69635A),
        lacquer: Color(hex: 0x9E3D20),
        lacquerStrong: Color(hex: 0x7E2E16),
        lacquerSoft: Color(hex: 0xF5E4DC),
        onLacquer: Color(hex: 0xFAF8F3),
        gold: Color(hex: 0x7A5A1E),
        goldSoft: Color(hex: 0xF4ECDB),
        sage: Color(hex: 0x3E5A47),
        sageSoft: Color(hex: 0xE4EFE7),
        rule: Color(hex: 0xE3DDD2),
        danger: Color(hex: 0x962B22),
        dangerSoft: Color(hex: 0xF8E2DF)
    )

    public static let dark = Palette(
        paper: Color(hex: 0x141210),
        surface: Color(hex: 0x1D1A17),
        surfaceSoft: Color(hex: 0x26221E),
        hoverWash: Color(hex: 0x2E2924),
        scrubberTrack: Color(hex: 0x3A342D),
        ink: Color(hex: 0xF3EFE8),
        inkMuted: Color(hex: 0xB2AA9E),
        inkSubtle: Color(hex: 0x9B9387),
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
            case 0: return SealTint(background: Color(hex: 0x3A241C), foreground: Color(hex: 0xE38A6B))
            case 1: return SealTint(background: Color(hex: 0x332B1B), foreground: Color(hex: 0xD4B06A))
            case 2: return SealTint(background: Color(hex: 0x1F3025), foreground: Color(hex: 0x86B394))
            case 3: return SealTint(background: Color(hex: 0x30222E), foreground: Color(hex: 0xC99BC2))
            case 4: return SealTint(background: Color(hex: 0x212933), foreground: Color(hex: 0x97B2CF))
            default: return SealTint(background: Color(hex: 0x312822), foreground: Color(hex: 0xCBB09A))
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

    public static let serifFontFamily = "Source Serif 4"

    public static func registerBundledFonts() {
        guard let url = Bundle.main.url(forResource: "source-serif-4-latin", withExtension: "ttf", subdirectory: "Fonts")
                ?? Bundle.main.url(forResource: "source-serif-4-latin", withExtension: "ttf") else {
            return
        }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }

    public static func displayFont(size: CGFloat = 28) -> Font {
        .custom(serifFontFamily, size: size, relativeTo: .largeTitle).weight(.semibold)
    }

    public static func headingFont(size: CGFloat = 22) -> Font {
        .custom(serifFontFamily, size: size, relativeTo: .title2).weight(.semibold)
    }

    public static func monogramFont(size: CGFloat) -> Font {
        .custom(serifFontFamily, size: size, relativeTo: .headline).weight(.semibold)
    }
}

// MARK: - Bagan Button Styles

/// High-contrast lacquer CTA button that guarantees legible `onLacquer` ink in both Light and Dark appearances.
public struct BaganPrimaryButtonStyle: ButtonStyle {
    public var compact: Bool = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(compact: Bool = false) {
        self.compact = compact
    }

    public func makeBody(configuration: Configuration) -> some View {
        let palette = BaganTheme.palette(for: colorScheme)
        configuration.label
            .font((compact ? Font.caption : Font.subheadline).weight(.semibold))
            .foregroundStyle(palette.onLacquer)
            .padding(.horizontal, compact ? 12 : 16)
            .padding(.vertical, compact ? 7 : 9)
            .background(
                (configuration.isPressed ? palette.lacquerStrong : palette.lacquer)
                    .opacity(isEnabled ? 1 : 0.45),
                in: RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous)
            )
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.98 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

/// Calm secondary surface button aligned with Bagan Manuscript hairline grammar.
public struct BaganSecondaryButtonStyle: ButtonStyle {
    public var compact: Bool = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(compact: Bool = false) {
        self.compact = compact
    }

    public func makeBody(configuration: Configuration) -> some View {
        let palette = BaganTheme.palette(for: colorScheme)
        configuration.label
            .font((compact ? Font.caption : Font.subheadline).weight(.medium))
            .foregroundStyle(palette.ink.opacity(isEnabled ? 1 : 0.45))
            .padding(.horizontal, compact ? 11 : 14)
            .padding(.vertical, compact ? 6 : 8)
            .background(
                configuration.isPressed ? palette.hoverWash : palette.surfaceSoft,
                in: RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous)
                    .strokeBorder(palette.rule, lineWidth: 1)
            )
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.98 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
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

public extension View {
    /// Adds vertical headroom so stacked Myanmar Unicode consonants and vowel marks never clip on single-line labels.
    func myanmarScriptSafeLine() -> some View {
        padding(.vertical, 1.5)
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

/// Loads and caches embedded teacher portraits from `Resources/Teachers/{id}.png` or `.jpg`.
@MainActor
public enum TeacherPortraitLoader {
    private static let cache = NSCache<NSNumber, PlatformImage>()
    private static var missingIDs = Set<Int64>()

    public static func portraitImage(for teacherId: Int64) -> Image? {
        if missingIDs.contains(teacherId) {
            return nil
        }
        let key = NSNumber(value: teacherId)
        if let cached = cache.object(forKey: key) {
            return makeSwiftUIImage(cached)
        }

        let name = "\(teacherId)"
        let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Teachers")
            ?? Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "Teachers")
            ?? Bundle.main.url(forResource: name, withExtension: "png")
            ?? Bundle.main.url(forResource: name, withExtension: "jpg")
        guard let url else {
            missingIDs.insert(teacherId)
            return nil
        }

        #if os(macOS)
        guard let image = NSImage(contentsOf: url) else {
            missingIDs.insert(teacherId)
            return nil
        }
        #elseif canImport(UIKit)
        guard let image = UIImage(contentsOfFile: url.path) else {
            missingIDs.insert(teacherId)
            return nil
        }
        #else
        return nil
        #endif

        cache.setObject(image, forKey: key)
        return makeSwiftUIImage(image)
    }

    private static func makeSwiftUIImage(_ image: PlatformImage) -> Image {
        #if os(macOS)
        Image(nsImage: image)
        #elseif canImport(UIKit)
        Image(uiImage: image)
        #else
        Image(systemName: "person.circle")
        #endif
    }
}
