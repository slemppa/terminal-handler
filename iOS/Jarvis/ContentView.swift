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
                if !session.isBusy, !typing {
                    Button { session.startTalk() } label: {
                        Label("Juttele", systemImage: "bubble.left.and.bubble.right.fill")
                    }
                    .buttonStyle(Mak8rButtonStyle(.secondary))
                }
                if session.isBusy {
                    Button("Lopeta", role: .cancel) { session.cancel() }
                        .foregroundStyle(Mak8rBrand.muted)
                }
                if !typing { history }
            }
            .padding(.horizontal, Mak8rBrand.Space.s5)
            .padding(.bottom, Mak8rBrand.Space.s3)
            .frame(maxWidth: 640)  // a readable column on an iPad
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
                        .accessibilityLabel("Asetukset")
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .fullScreenCover(isPresented: $session.showScreen) { ScreenView(session: session).environment(pending) }
            .fullScreenCover(isPresented: $session.showTalk) { TalkView() }
            .onAppear { if Settings.client == nil { showSettings = true } }
        }
    }

    /// Type instead of talking: the answer comes back as text, not speech.
    private var composer: some View {
        HStack(alignment: .bottom, spacing: Mak8rBrand.Space.s2) {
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
                .padding(.horizontal, Mak8rBrand.Space.s4)
                .padding(.vertical, Mak8rBrand.Space.s3)
                .font(Mak8rBrand.sans(17))
                .background(Mak8rBrand.alt, in: .rect(cornerRadius: Mak8rBrand.Radius.lg, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Mak8rBrand.Radius.lg, style: .continuous).strokeBorder(Mak8rBrand.line))
            Button(action: sendDraft) {
                Image(systemName: "arrow.up.circle.fill").font(Mak8rBrand.sans(34))
                    .frame(width: 44, height: 44)
            }
            .disabled(!canSend)
            .accessibilityLabel("Lähetä")
        }
        .padding(.horizontal, Mak8rBrand.Space.s4)
        .padding(.vertical, Mak8rBrand.Space.s2)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
        .background { Mak8rBarBackground().ignoresSafeArea(edges: .bottom) }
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
            .animation(.timingCurve(0.2, 0.7, 0.2, 1, duration: 0.22), value: session.phase.label)
    }

    @ViewBuilder private var transcript: some View {
        VStack(spacing: Mak8rBrand.Space.s3) {
            if !session.heard.isEmpty {
                // title3: 20 pt, tracking −0.015em.
                Text("”\(session.heard)”")
                    .font(Mak8rBrand.sans(20, weight: .medium))
                    .tracking(-0.3)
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
                VStack(alignment: .leading, spacing: Mak8rBrand.Space.s1) {
                    Text(entry.command).font(Mak8rBrand.sans(15, weight: .semibold))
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            ZStack {
                // The halo breathes while Jarvis is busy; with Reduce Motion it stays still.
                Circle()
                    .fill(phase.color.opacity(0.18))
                    .frame(width: 190, height: 190)
                    .phaseAnimator([1, 1.12]) { halo, scale in
                        halo.scaleEffect(phase.animates && !reduceMotion ? scale : 1)
                    } animation: { _ in .easeInOut(duration: 0.9) }
                // Solid, no gradient: the primary button is ink, busy states keep their colour.
                Circle()
                    .fill(phase.buttonColor)
                    .frame(width: 140, height: 140)
                Image(systemName: phase.icon)
                    .font(Mak8rBrand.sans(52, weight: .semibold))
                    .foregroundStyle(Mak8rBrand.onInk)
                    .contentTransition(.symbolEffect(.replace))
            }
            .animation(Mak8rBrand.Motion.spring, value: phase.icon)
        }
        .buttonStyle(PressStyle())
        .disabled(!phase.tappable)
        // Haptics only for the moments that matter: listening starts, something failed.
        .sensoryFeedback(trigger: phase.icon) { _, _ in
            switch phase {
            case .listening: .impact(weight: .medium)
            case .failed: .error
            default: nil
            }
        }
        // A stable name with the state as its value, so VoiceOver says what the
        // button is and what it is doing, not only the state.
        .accessibilityLabel("Mikrofoni")
        .accessibilityValue(phase.label)
    }
}

/// Instant press feedback on touch-down, critically damped: no bounce.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? Mak8rBrand.Motion.pressScale : 1)
            .animation(Mak8rBrand.Motion.spring, value: configuration.isPressed)
    }
}

struct PromptCard: View {
    let question: String
    let options: [String]
    let choose: (String) -> Void

    var body: some View {
        VStack(spacing: Mak8rBrand.Space.s3) {
            Text(question)
                .font(Mak8rBrand.sans(20, weight: .semibold))
                .tracking(-0.3)
                .multilineTextAlignment(.center)
                .foregroundStyle(Mak8rBrand.ink)
            ForEach(options, id: \.self) { option in
                Button { choose(option) } label: {
                    Text(option)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(Mak8rButtonStyle(option == "Salli" ? .primary : option == "Kiellä" ? .destructive : .secondary))
            }
        }
        .padding(Mak8rBrand.Space.s4)
        .background(Mak8rBrand.surface, in: .rect(cornerRadius: Mak8rBrand.Radius.lg, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Mak8rBrand.Radius.lg, style: .continuous).strokeBorder(Mak8rBrand.line))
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

    /// The big button: ink when it waits for you, a state colour while busy.
    var buttonColor: Color {
        switch self {
        case .idle, .failed, .speaking: Mak8rBrand.ink
        case .listening, .prompt: Mak8rBrand.warning
        case .sending, .working: Mak8rBrand.success
        }
    }

    var icon: String {
        switch self {
        case .idle: "mic.fill"
        case .failed: "exclamationmark.triangle.fill"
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
