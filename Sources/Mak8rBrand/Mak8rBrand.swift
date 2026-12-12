// Lähde: mak8r-brand/dist/Mak8rBrand.swift (mak8r-brand @ 5bacece), kopioitu 2026-12-08.
// Päivitä kopio, kun mak8r-brand/tokens.json muuttuu. Älä muokkaa käsin.
// Generoitu tiedostosta mak8r-brand/tokens.json. Älä muokkaa käsin.
// Rekisteröi fontit: lisää fonts/ttf/*.ttf kohdeohjelmaan ja Info.plist:iin (UIAppFonts / ATSApplicationFontsPath),
// tai kutsu Mak8rBrand.registerFonts(bundle:) käynnistyksessä.
import SwiftUI
import CoreText
#if os(macOS)
import AppKit
#else
import UIKit
#endif

public enum Mak8rProduct: String, CaseIterable, Sendable {
    case mak8r
    case mail
    case ihmi
    case arkireitti
    case pesa
    case riittaa
    case paja
    case terminal
}

public enum Mak8rBrand {
    public static let bg = dynamic(light: 0xFFFFFF, dark: 0x0F0F10)
    public static let surface = dynamic(light: 0xFFFFFF, dark: 0x161617)
    public static let alt = dynamic(light: 0xF5F5F4, dark: 0x1B1B1D)
    public static let ink = dynamic(light: 0x0A0A0A, dark: 0xF2F2F0)
    public static let muted = dynamic(light: 0x5F6368, dark: 0x9A9A96)
    public static let faint = dynamic(light: 0x8C8C88, dark: 0x6E6E6A)
    public static let line = dynamic(light: 0xE4E4E2, dark: 0x242426)
    public static let lineStrong = dynamic(light: 0xB4B8BE, dark: 0x3A3A3E)
    public static let success = dynamic(light: 0x1A7F37, dark: 0x4CB86A)
    public static let warning = dynamic(light: 0xA15C07, dark: 0xE0A145)
    public static let danger = dynamic(light: 0xB3261E, dark: 0xF2766B)
    public static let onInk = dynamic(light: 0xFFFFFF, dark: 0x0F0F10)

    public static func accent(_ p: Mak8rProduct) -> Color {
        switch p {
        case .mak8r: return dynamic(light: 0x995146, dark: 0xC46A5A)
        case .mail: return dynamic(light: 0x995146, dark: 0xC46A5A)
        case .ihmi: return dynamic(light: 0x8A6A2B, dark: 0xC9A86A)
        case .arkireitti: return dynamic(light: 0x1F6B60, dark: 0x3A9B8F)
        case .pesa: return dynamic(light: 0x2457A6, dark: 0x6E9BE0)
        case .riittaa: return dynamic(light: 0x2F6F4F, dark: 0x64A481)
        case .paja: return dynamic(light: 0xB04A0E, dark: 0xF2622D)
        case .terminal: return dynamic(light: 0x4F46C8, dark: 0x8B87F0)
        }
    }

    public static func accentTint(_ p: Mak8rProduct) -> Color {
        switch p {
        case .mak8r: return dynamic(light: 0xF0DEDA, dark: 0x3A2420)
        case .mail: return dynamic(light: 0xF0DEDA, dark: 0x3A2420)
        case .ihmi: return dynamic(light: 0xF3EBDA, dark: 0x2E2617)
        case .arkireitti: return dynamic(light: 0xE2EFEC, dark: 0x14302C)
        case .pesa: return dynamic(light: 0xE1E9F6, dark: 0x18243A)
        case .riittaa: return dynamic(light: 0xE3EEE7, dark: 0x16281E)
        case .paja: return dynamic(light: 0xF8E4D8, dark: 0x3A1F12)
        case .terminal: return dynamic(light: 0xE7E6F8, dark: 0x211F3D)
        }
    }

    public enum Radius {
        public static let sm: CGFloat = 6
        public static let md: CGFloat = 10
        public static let lg: CGFloat = 16
        public static let pill: CGFloat = 999
    }

    public enum Space {
        public static let s1: CGFloat = 4
        public static let s2: CGFloat = 8
        public static let s3: CGFloat = 12
        public static let s4: CGFloat = 16
        public static let s5: CGFloat = 24
        public static let s6: CGFloat = 32
        public static let s7: CGFloat = 48
        public static let s8: CGFloat = 64
        public static let s9: CGFloat = 96
        public static let s10: CGFloat = 128
    }

    /// Jouset (apple-design): oletus ilman ylilyöntiä, vauhdillinen vain heilautuksen jälkeen.
    public enum Motion {
        public static let spring = Animation.spring(response: 0.35, dampingFraction: 1)
        public static let springMomentum = Animation.spring(response: 0.35, dampingFraction: 0.8)
        public static let springSheet = Animation.spring(response: 0.3, dampingFraction: 0.86)
        public static let pressScale: CGFloat = 0.97
    }

    /// Geist, jos fontti on rekisteröity; muuten järjestelmäfontti samalla koolla.
    public static func sans(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        let name: String
        switch weight {
        case .semibold, .bold, .heavy, .black: name = "Geist-SemiBold"
        case .medium: name = "Geist-Medium"
        default: name = "Geist-Regular"
        }
        return fontAvailable(name) ? .custom(name, size: size) : .system(size: size, weight: weight)
    }

    public static func mono(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        let name = weight == .regular ? "GeistMono-Regular" : "GeistMono-Medium"
        return fontAvailable(name) ? .custom(name, size: size) : .system(size: size, weight: weight, design: .monospaced)
    }

    /// Rekisteröi bundlen .ttf-tiedostot prosessille (ei vaadi Info.plist-merkintää).
    public static func registerFonts(bundle: Bundle = .main) {
        for name in ["Geist-Regular", "Geist-Medium", "Geist-SemiBold", "GeistMono-Regular", "GeistMono-Medium"] {
            guard let url = bundle.url(forResource: name, withExtension: "ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    private static func fontAvailable(_ name: String) -> Bool {
        #if os(macOS)
        return NSFont(name: name, size: 12) != nil
        #else
        return UIFont(name: name, size: 12) != nil
        #endif
    }

    #if os(macOS)
    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let h = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((h >> 16) & 0xFF) / 255, green: CGFloat((h >> 8) & 0xFF) / 255, blue: CGFloat(h & 0xFF) / 255, alpha: 1)
        })
    }
    #else
    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let h = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((h >> 16) & 0xFF) / 255, green: CGFloat((h >> 8) & 0xFF) / 255, blue: CGFloat(h & 0xFF) / 255, alpha: 1)
        })
    }
    #endif
}
