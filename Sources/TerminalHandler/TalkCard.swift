import SwiftUI
import THCore

extension MacTalk.Phase {
    var color: Color {
        switch self {
        case .idle: Color(white: 0.45)
        case .listening: Dot.blue.color
        case .thinking: Dot.green.color
        case .speaking: Color(red: 0.38, green: 0.78, blue: 1.0)
        case .failed: Dot.orange.color
        }
    }

    var label: String {
        switch self {
        case .idle: "Tauolla"
        case .listening: "Kuuntelee"
        case .thinking: "Miettii"
        case .speaking: "Puhuu"
        case .failed: "Virhe"
        }
    }

    var icon: String {
        switch self {
        case .listening: "mic.fill"
        case .thinking: "ellipsis.bubble.fill"
        default: "bubble.left.and.bubble.right.fill"
        }
    }
}

/// The collapsed pill must always tell that the microphone is open.
struct TalkPillBadge: View {
    let talk: MacTalk

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: talk.phase.icon).font(.system(size: 11, weight: .semibold))
            Text(talk.phase.label).font(.system(size: 11, weight: .semibold))
        }
        .foregroundStyle(talk.phase.color)
        .contentTransition(.opacity)
        .accessibilityElement(children: .combine)
    }
}

/// The spoken conversation in the open island.
struct TalkCard: View {
    let talk: MacTalk
    let collapse: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: talk.phase.icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(talk.phase.color)
                    .frame(width: 18)
                Text("Juttele").font(.system(size: 13, weight: .semibold))
                Text(talk.phase.label)
                    .font(.system(size: 11))
                    .foregroundStyle(talk.phase == .idle ? .secondary : talk.phase.color)
                Spacer(minLength: 6)
                if talk.isRunning {
                    Button(action: collapse) { Image(systemName: "minus") }
                        .buttonStyle(IslandButtonStyle())
                        .help("Pienennä, keskustelu jatkuu")
                        .accessibilityLabel("Pienennä")
                }
            }
            if !talk.lines.isEmpty || !talk.heard.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(talk.lines.suffix(8)) { line in
                            text(line.text, mine: line.mine)
                        }
                        if !talk.heard.isEmpty { text(talk.heard, mine: true) }
                    }
                }
                .scrollIndicators(.never)
                .defaultScrollAnchor(.bottom)
                .frame(maxHeight: 190)
                .fixedSize(horizontal: false, vertical: true)
            } else if talk.phase == .listening {
                Text("Puhu vapaasti. Vastaan, kun pidät tauon.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            if case .failed(let message) = talk.phase {
                small(message, color: Dot.orange.color)
            } else if let notice = talk.notice {
                small(notice, color: .secondary)
            }
            HStack(spacing: 6) {
                switch talk.phase {
                case .idle, .failed:
                    Button("Jatka") { talk.start() }.buttonStyle(IslandButtonStyle())
                    Button("Aloita alusta") { talk.reset() }.buttonStyle(IslandButtonStyle())
                case .listening:
                    if !talk.heard.isEmpty {
                        Button("Lähetä") { talk.advance() }.buttonStyle(IslandButtonStyle())
                    }
                    Button("Lopeta") { talk.pause() }.buttonStyle(IslandButtonStyle())
                case .thinking, .speaking:
                    Button("Keskeytä") { talk.advance() }.buttonStyle(IslandButtonStyle())
                    Button("Lopeta") { talk.pause() }.buttonStyle(IslandButtonStyle())
                }
                Spacer()
                HotkeyLabel(text: HotkeyDefaults.talkLabel)
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.07), in: .rect(cornerRadius: 14, style: .continuous))
    }

    private func text(_ text: String, mine: Bool) -> some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(mine ? .secondary : .primary)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func small(_ text: String, color: Color) -> some View {
        Text(text).font(.system(size: 11)).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
    }
}

/// Starts a conversation from the open island.
struct TalkStartRow: View {
    let talk: MacTalk

    var body: some View {
        HStack {
            Button { talk.start() } label: { Label("Juttele", systemImage: "mic.fill") }
                .buttonStyle(IslandButtonStyle())
            Spacer()
            HotkeyLabel(text: HotkeyDefaults.talkLabel)
        }
        .padding(.horizontal, 8)
    }
}

private struct HotkeyLabel: View {
    let text: String?

    var body: some View {
        if let text {
            Text(text).font(.system(size: 10, weight: .medium, design: .rounded)).foregroundStyle(.tertiary)
        }
    }
}
