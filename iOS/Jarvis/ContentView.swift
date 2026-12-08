import SwiftUI

struct ContentView: View {
    @Bindable var session: Session
    @Environment(PendingWatcher.self) private var pending
    @State private var showSettings = false
    @State private var draft = ""
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                if !typing { PendingSection() }
                Spacer(minLength: 8)
                statusText
                transcript
                Spacer(minLength: 8)
                if case .prompt(let question, let options) = session.phase {
                    PromptCard(question: question, options: options) { session.choose($0) }
                } else {
                    MicButton(phase: session.phase) { session.mainButton() }
                }
                if session.isBusy {
                    Button("Lopeta", role: .cancel) { session.cancel() }
                        .foregroundStyle(Mak8rBrand.muted)
                }
                if !typing { history }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { typing = false }
            .safeAreaInset(edge: .bottom) { composer }
            .background(Mak8rBrand.bg.ignoresSafeArea())
            .navigationTitle("Jarvis")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { session.showScreen = true } label: { Image(systemName: "display") }
                        .accessibilityLabel("Macin ruutu")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .fullScreenCover(isPresented: $session.showScreen) { ScreenView().environment(pending) }
            .onAppear { if Settings.client == nil { showSettings = true } }
        }
    }

    /// Type instead of talking: the answer comes back as text, not speech.
    private var composer: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Kirjoita viesti", text: $draft, axis: .vertical)
                .lineLimit(1...5)
                .focused($typing)
                .submitLabel(.send)
                .onChange(of: draft) { _, new in
                    // Return sends; a multi-line field would otherwise add a newline.
                    if new.last == "\n" {
                        draft.removeLast()
                        sendDraft()
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .font(Mak8rBrand.sans(17))
                .background(RoundedRectangle(cornerRadius: 20).fill(Mak8rBrand.alt))
                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Mak8rBrand.line))
            Button(action: sendDraft) {
                Image(systemName: "arrow.up.circle.fill").font(Mak8rBrand.sans(34))
            }
            .disabled(!canSend)
            .accessibilityLabel("Lähetä")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Mak8rBrand.bg)
    }

    private var canSend: Bool {
        !session.isBusy && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func sendDraft() {
        if session.send(draft) {
            draft = ""
            typing = false
        }
    }

    private var statusText: some View {
        Text(session.phase.label)
            .font(Mak8rBrand.sans(15, weight: .semibold))
            .foregroundStyle(session.phase.color)
            .contentTransition(.opacity)
            .animation(.easeOut(duration: 0.2), value: session.phase.label)
    }

    @ViewBuilder private var transcript: some View {
        VStack(spacing: 14) {
            if !session.heard.isEmpty {
                Text("”\(session.heard)”")
                    .font(Mak8rBrand.sans(20, weight: .medium))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Mak8rBrand.ink)
            }
            if !session.reply.isEmpty {
                ScrollView {
                    Text(session.reply)
                        .font(Mak8rBrand.sans(17))
                        .foregroundStyle(Mak8rBrand.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(maxHeight: 260)
            }
            if case .failed(let message) = session.phase, session.reply != message {
                Text(message).font(Mak8rBrand.sans(15)).foregroundStyle(Mak8rBrand.danger).multilineTextAlignment(.center)
            }
        }
    }

    @ViewBuilder private var history: some View {
        if !session.history.isEmpty, !session.isBusy {
            List(session.history.dropFirst()) { entry in
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.command).font(Mak8rBrand.sans(14, weight: .semibold))
                    Text(entry.reply).font(Mak8rBrand.sans(13)).foregroundStyle(entry.failed ? Mak8rBrand.danger : Mak8rBrand.muted).lineLimit(2)
                }
                .listRowBackground(Mak8rBrand.alt)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .frame(maxHeight: 180)
        }
    }
}

struct MicButton: View {
    let phase: Session.Phase
    let action: () -> Void
    @State private var pulse = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(phase.color.opacity(0.18))
                    .frame(width: 190, height: 190)
                    .scaleEffect(pulse && phase.animates ? 1.12 : 1)
                Circle()
                    .fill(phase.color.gradient)
                    .frame(width: 140, height: 140)
                Image(systemName: phase.icon)
                    .font(Mak8rBrand.sans(52, weight: .semibold))
                    .foregroundStyle(Mak8rBrand.onInk)
            }
        }
        .buttonStyle(PressStyle())
        .disabled(!phase.tappable)
        .sensoryFeedback(.impact, trigger: phase.label)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true }
        }
        .accessibilityLabel(phase.label)
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.3), value: configuration.isPressed)
    }
}

struct PromptCard: View {
    let question: String
    let options: [String]
    let choose: (String) -> Void

    var body: some View {
        VStack(spacing: 14) {
            Text(question)
                .font(Mak8rBrand.sans(18, weight: .semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(Mak8rBrand.ink)
            ForEach(options, id: \.self) { option in
                Button { choose(option) } label: {
                    Text(option)
                        .frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(Mak8rButtonStyle(option == "Salli" ? .primary : option == "Kiellä" ? .destructive : .secondary))
            }
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: Mak8rBrand.Radius.lg).fill(Mak8rBrand.surface))
        .overlay(RoundedRectangle(cornerRadius: Mak8rBrand.Radius.lg).strokeBorder(Mak8rBrand.line))
    }
}

extension Session.Phase {
    var label: String {
        switch self {
        case .idle: "Paina ja puhu tai kirjoita"
        case .listening: "Kuuntelen…"
        case .sending: "Lähetän Macille…"
        case .working(let step): step.map { "Miettii · \($0)" } ?? "Miettii…"
        case .prompt: "Jarvis kysyy"
        case .speaking: "Puhuu · paina hiljentääksesi"
        case .failed: "Jokin meni pieleen"
        }
    }

    var color: Color {
        switch self {
        case .idle: Mak8rBrand.tint
        case .listening: Mak8rBrand.warning
        case .sending, .working: Mak8rBrand.success
        case .prompt: Mak8rBrand.warning
        case .speaking: Mak8rBrand.tint
        case .failed: Mak8rBrand.danger
        }
    }

    var icon: String {
        switch self {
        case .idle, .failed: "mic.fill"
        case .listening: "waveform"
        case .sending, .working: "ellipsis"
        case .prompt: "questionmark"
        case .speaking: "speaker.wave.2.fill"
        }
    }

    var animates: Bool {
        switch self {
        case .listening, .sending, .working, .speaking: true
        default: false
        }
    }

    var tappable: Bool {
        switch self {
        case .idle, .failed, .listening, .speaking: true
        default: false
        }
    }
}
