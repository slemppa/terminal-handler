// Terminal Handlerin oma kerros Mak8r-tokenien päällä (ei generoitu).
// Sama tiedosto käännetään macOS-sovellukseen (SwiftPM) ja iOS-sovellukseen Jarvis (iOS/project.yml).
import SwiftUI

public extension Mak8rBrand {
    /// Terminal Handlerin korostusväri: indigo.
    static var product: Mak8rProduct { .terminal }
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
            .padding(.horizontal, compact ? 12 : 16)
            .padding(.vertical, compact ? 5 : 10)
            .background(background.opacity(configuration.isPressed ? 0.85 : 1), in: shape)
            .overlay {
                if kind != .primary { shape.strokeBorder(Mak8rBrand.line, lineWidth: 1) }
            }
            .contentShape(shape)
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.timingCurve(0.2, 0.7, 0.2, 1, duration: 0.14), value: configuration.isPressed)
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

/// "Terminal Handler · Mak8r" ja linkki "Mak8r-tuote" Asetukset- tai Tietoja-näkymään.
public struct Mak8rLockup: View {
    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Mak8rBrand.lockup)
                .font(Mak8rBrand.sans(15, weight: .semibold))
                .foregroundStyle(Mak8rBrand.ink)
            Link(Mak8rBrand.lockupLinkTitle, destination: Mak8rBrand.lockupURL)
                .font(Mak8rBrand.sans(13, weight: .medium))
                .foregroundStyle(Mak8rBrand.tint)
        }
    }
}
