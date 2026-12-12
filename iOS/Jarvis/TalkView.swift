import SwiftUI

/// The conversation: what has been said, and one big button.
struct TalkView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var talk = TalkSession()
    @AppStorage(Settings.talkPhoneVoiceKey) private var phoneVoice = false
    @AppStorage(Settings.talkPauseKey) private var pause = Settings.defaultTalkPause

    var body: some View {
        NavigationStack {
            VStack(spacing: Mak8rBrand.Space.s4) {
                conversation
                if let notice = talk.notice {
                    Text(notice)
                        .font(Mak8rBrand.sans(13))
                        .foregroundStyle(Mak8rBrand.muted)
                        .multilineTextAlignment(.center)
                }
                if case .failed(let message) = talk.phase {
                    Text(message).font(Mak8rBrand.sans(15)).foregroundStyle(Mak8rBrand.danger).multilineTextAlignment(.center)
                }
                Text(talk.phase.label)
                    .font(Mak8rBrand.sans(15, weight: .semibold))
                    .foregroundStyle(talk.phase.color)
                button
            }
            .padding(.horizontal, Mak8rBrand.Space.s5)
            .padding(.bottom, Mak8rBrand.Space.s5)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Mak8rBrand.bg.ignoresSafeArea())
            .navigationTitle("Juttele")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Lopeta juttelu")
                }
                ToolbarItem(placement: .topBarTrailing) { options }
            }
        }
        .onAppear { talk.start() }
        .onDisappear { talk.pause() }
        .onChange(of: scenePhase) { _, phase in
            // The microphone does not stay open behind other apps.
            if phase == .background { talk.pause() }
        }
    }

    private var options: some View {
        Menu {
            Picker("Ääni", selection: $phoneVoice) {
                Text("ElevenLabs").tag(false)
                Text("iPhonen oma ääni").tag(true)
            }
            Picker("Miettimistauko", selection: $pause) {
                Text("Lyhyt (1,5 s)").tag(1.5)
                Text("Tavallinen (2,5 s)").tag(2.5)
                Text("Pitkä (4 s)").tag(4.0)
            }
            Button("Aloita alusta", systemImage: "arrow.counterclockwise") {
                talk.reset()
                talk.start()
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("Asetukset")
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Mak8rBrand.Space.s4) {
                    ForEach(talk.lines) { line in
                        Text(line.text)
                            .font(Mak8rBrand.sans(17, weight: line.mine ? .regular : .medium))
                            .foregroundStyle(line.mine ? Mak8rBrand.muted : Mak8rBrand.ink)
                            .textSelection(.enabled)
                    }
                    if !talk.heard.isEmpty {
                        Text(talk.heard).font(Mak8rBrand.sans(17)).foregroundStyle(Mak8rBrand.warning)
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, Mak8rBrand.Space.s3)
            }
            .onChange(of: talk.lines) { withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
            .onChange(of: talk.heard) { proxy.scrollTo("end", anchor: .bottom) }
        }
    }

    private var button: some View {
        Button { talk.mainButton() } label: {
            Image(systemName: talk.phase.icon)
                .font(Mak8rBrand.sans(42, weight: .semibold))
                .foregroundStyle(Mak8rBrand.onInk)
                .symbolEffect(.variableColor.iterative, isActive: talk.phase == .listening || talk.phase == .speaking)
                .frame(width: 120, height: 120)
                .background(Circle().fill(talk.phase.buttonColor))
        }
        .buttonStyle(PressStyle())
        .sensoryFeedback(.impact, trigger: talk.phase)
        .accessibilityLabel(talk.phase.label)
    }
}

extension TalkSession.Phase {
    var label: String {
        switch self {
        case .idle: "Tauolla · paina jatkaaksesi"
        case .listening: "Kuuntelen · paina, kun olet valmis"
        case .thinking: "Miettii · paina jatkaaksesi puhumista"
        case .speaking: "Puhuu · paina keskeyttääksesi"
        case .failed: "Paina yrittääksesi uudelleen"
        }
    }

    var color: Color {
        switch self {
        case .idle: Mak8rBrand.muted
        case .listening: Mak8rBrand.warning
        case .thinking: Mak8rBrand.success
        case .speaking: Mak8rBrand.tint
        case .failed: Mak8rBrand.danger
        }
    }

    /// Ink when it waits for you, a state colour while the conversation runs.
    var buttonColor: Color {
        switch self {
        case .idle, .failed: Mak8rBrand.ink
        default: color
        }
    }

    var icon: String {
        switch self {
        case .idle, .failed: "mic.fill"
        case .listening: "waveform"
        case .thinking: "ellipsis"
        case .speaking: "speaker.wave.2.fill"
        }
    }
}
