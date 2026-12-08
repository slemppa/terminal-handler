// Terminal Handlerin oma kerros Mak8r-tokenien päällä (ei generoitu).
// Sama tiedosto käännetään macOS-sovellukseen (SwiftPM) ja iOS-sovellukseen Jarvis (iOS/project.yml).
import SwiftUI

public extension Mak8rBrand {
    /// Terminal Handlerin korostusväri: indigo.
    static let product: Mak8rProduct = .terminal
    /// Linkit, aktiivinen tila, valinnat ja fokus.
    static var tint: Color { accent(product) }
    /// Valitun rivin tausta.
    static var tintSoft: Color { accentTint(product) }
    /// Lukitusmerkki ("Tuote · Mak8r") ja sen linkki.
    static let lockup = "Terminal Handler · Mak8r"
    static let lockupLinkTitle = "Mak8r-tuote"
    static let lockupURL = URL(string: "https://mak8r.fi")!
}

/// Mak8r-painikkeet: ensisijainen on muste (ink + onInk), toissijainen surface + line-reuna.
public struct Mak8rButtonStyle: ButtonStyle {
    public enum Kind: Sendable { case primary, secondary, destructive }

    var kind: Kind
    /// Pieni painike tiiviisiin näkymiin (macOS-saareke).
    var compact: Bool
    @Environment(\.isEnabled) private var isEnabled

    public init(_ kind: Kind = .primary, compact: Bool = false) {
        self.kind = kind
        self.compact = compact
    }

    public func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: compact ? Mak8rBrand.Radius.sm : Mak8rBrand.Radius.md, style: .continuous)
        configuration.label
            .font(Mak8rBrand.sans(compact ? 12 : 17, weight: .medium))
            .foregroundStyle(foreground)
            .padding(.horizontal, compact ? Mak8rBrand.Space.s3 : Mak8rBrand.Space.s4)
            .padding(.vertical, compact ? Mak8rBrand.Space.s1 : Mak8rBrand.Space.s3)
            .background(background.opacity(configuration.isPressed ? 0.85 : 1), in: shape)
            .overlay {
                if kind != .primary { shape.strokeBorder(Mak8rBrand.line, lineWidth: 1) }
            }
            .contentShape(shape)
            .opacity(isEnabled ? 1 : 0.4)
            // Painallus näkyy heti pressIn-hetkellä, jousella ja keskeytettävästi.
            .scaleEffect(configuration.isPressed ? Mak8rBrand.Motion.pressScale : 1)
            .animation(Mak8rBrand.Motion.spring, value: configuration.isPressed)
    }

    private var foreground: Color {
        switch kind {
        case .primary: Mak8rBrand.onInk
        case .secondary: Mak8rBrand.ink
        case .destructive: Mak8rBrand.danger
        }
    }

    private var background: Color {
        kind == .primary ? Mak8rBrand.ink : Mak8rBrand.surface
    }
}

/// Floating bars (composer, toolbars): bg 72 % over a blur, so content reads
/// through them. Reduce Transparency makes them solid (BRAND.md §5).
public struct Mak8rBarBackground: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    public init() {}

    public var body: some View {
        if reduceTransparency {
            Mak8rBrand.bg
        } else {
            Mak8rBrand.bg.opacity(0.72).background(.ultraThinMaterial)
        }
    }
}

/// "Terminal Handler · Mak8r" ja linkki "Mak8r-tuote" Asetukset- tai Tietoja-näkymään.
public struct Mak8rLockup: View {
    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: Mak8rBrand.Space.s1) {
            Text(Mak8rBrand.lockup)
                .font(Mak8rBrand.sans(15, weight: .semibold))
                .foregroundStyle(Mak8rBrand.ink)
            Link(Mak8rBrand.lockupLinkTitle, destination: Mak8rBrand.lockupURL)
                .font(Mak8rBrand.sans(13, weight: .medium))
                .foregroundStyle(Mak8rBrand.tint)
        }
    }
}
