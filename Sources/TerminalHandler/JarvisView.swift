import Mak8rBrand
import SwiftUI
import THCore

extension JarvisController.Phase {
    var color: Color {
        switch self {
        case .idle: Mak8rBrand.faint
        case .received: Dot.blue.color
        case .thinking: Dot.green.color
        case .speaking: Mak8rBrand.tint
        case .failed: Dot.orange.color
        }
    }

    var label: String {
        switch self {
        case .idle: "Valmis"
        case .received: "Vastaanotettu"
        case .thinking(let step): step.map { "Miettii · \($0)" } ?? "Miettii…"
        case .speaking: "Puhuu"
        case .failed: "Virhe"
        }
    }

    /// Short label for the collapsed pill.
    var pillLabel: String {
        switch self {
        case .idle: "Jarvis"
        case .received: "Kuulin"
        case .thinking: "Miettii"
        case .speaking: "Puhuu"
        case .failed: "Virhe"
        }
    }
}

/// The pill's Jarvis indicator while a command is in flight.
struct JarvisPillBadge: View {
    let jarvis: JarvisController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: Mak8rBrand.Space.s1) {
            Image(systemName: "waveform")
                .font(Mak8rBrand.sans(11, weight: .semibold))
                .symbolEffect(.variableColor.iterative, options: .repeating, isActive: animating)
            Text(jarvis.phase.pillLabel)
                .font(Mak8rBrand.sans(11, weight: .semibold))
        }
        .foregroundStyle(jarvis.phase.color)
        .contentTransition(.opacity)
    }

    private var animating: Bool {
        guard !reduceMotion else { return false }
        switch jarvis.phase {
        case .thinking, .speaking, .received: return true
        default: return false
        }
    }
}

/// Jarvis's row in the open island: what was heard, what it is doing, what it answered.
struct JarvisCard: View {
    let jarvis: JarvisController

    var body: some View {
        VStack(alignment: .leading, spacing: Mak8rBrand.Space.s2) {
            HStack(spacing: Mak8rBrand.Space.s2) {
                Image(systemName: "waveform")
                    .font(Mak8rBrand.sans(12, weight: .semibold))
                    .foregroundStyle(jarvis.phase.color)
                Text("Jarvis").font(Mak8rBrand.sans(13, weight: .semibold))
                Text(jarvis.phase.label)
                    .font(Mak8rBrand.sans(11))
                    .foregroundStyle(jarvis.phase == .idle ? Mak8rBrand.muted : jarvis.phase.color)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: Mak8rBrand.Space.s2)
                if !jarvis.queued.isEmpty {
                    Text("+\(jarvis.queued.count) jonossa").font(Mak8rBrand.sans(11, weight: .medium)).foregroundStyle(Mak8rBrand.muted)
                }
                if jarvis.isSpeaking {
                    Button("Hiljaa") { jarvis.stopSpeaking() }.buttonStyle(IslandButtonStyle())
                } else if jarvis.isBusy {
                    Button("Keskeytä") { jarvis.cancel() }.buttonStyle(IslandButtonStyle())
                }
            }
            if !jarvis.transcript.isEmpty {
                Text("”\(jarvis.transcript)”")
                    .font(Mak8rBrand.sans(12))
                    .foregroundStyle(Mak8rBrand.muted)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !jarvis.reply.isEmpty {
                ScrollView {
                    Text(jarvis.reply)
                        .font(Mak8rBrand.sans(13))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.never)
                .frame(maxHeight: 120)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Mak8rBrand.Space.s3)
        .background(Mak8rBrand.alt, in: .rect(cornerRadius: Mak8rBrand.Radius.md, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Mak8rBrand.Radius.md, style: .continuous).strokeBorder(Mak8rBrand.line))
        .contentShape(.rect)
        // A click anywhere on the card silences Satu.
        .onTapGesture { jarvis.stopSpeaking() }
    }
}
