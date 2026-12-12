import Mak8rBrand
import SwiftUI
import THCore

/// Clicks land on the first try even though the panel never becomes key.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

extension Dot {
    var color: Color {
        switch self {
        case .orange: Mak8rBrand.warning
        case .blue: Mak8rBrand.tint
        case .green: Mak8rBrand.success
        case .dimGreen: Mak8rBrand.success.opacity(0.45)
        case .grey: Mak8rBrand.faint
        }
    }
}

struct DotView: View {
    var dot: Dot
    var size: CGFloat = 7

    var body: some View {
        Circle()
            .fill(dot.color)
            .frame(width: size, height: size)
    }
}

/// The island's outline. Docked in the menu bar its top corners flare outwards
/// into the top edge, the way the hardware notch meets the bezel, so it reads
/// as part of the Mac rather than a window stuck on top of it.
nonisolated struct IslandShape: Shape {
    /// Width of the outward curve at each top corner; 0 when floating.
    var flare: CGFloat
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { .init(flare, .init(topRadius, bottomRadius)) }
        set { (flare, topRadius, bottomRadius) = (newValue.first, newValue.second.first, newValue.second.second) }
    }

    func path(in rect: CGRect) -> Path {
        let body = rect.insetBy(dx: flare, dy: 0)
        var path = UnevenRoundedRectangle(
            cornerRadii: .init(topLeading: topRadius, bottomLeading: bottomRadius,
                               bottomTrailing: bottomRadius, topTrailing: topRadius),
            style: .continuous
        ).path(in: body)
        guard flare > 0.01 else { return path }
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: body.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: body.minX, y: rect.minY + flare))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.minY), control: CGPoint(x: body.minX, y: rect.minY))
        path.closeSubpath()
        path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: body.maxX, y: rect.minY + flare), control: CGPoint(x: body.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: body.maxX, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

struct IslandView: View {
    let model: AppModel
    let state: IslandState
    let controller: IslandController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var radius: CGFloat { state.expanded ? 22 : IslandState.pillHeight / 2 }
    private var edge: UnitPoint { state.opensDownward ? .top : .bottom }
    /// Lifted while dragged, like picking something up off the desk.
    private var shadowRadius: CGFloat { state.expanded ? 18 : state.dragging ? 14 : state.docked ? 3 : 6 }
    private var shadowOpacity: CGFloat { state.expanded ? 0.2 : state.dragging ? 0.25 : 0.1 }
    private static let flare: CGFloat = 8
    private var flare: CGFloat { state.docked ? Self.flare : 0 }
    /// Docked in the menu bar the island hangs from the top edge like a notch.
    private var shape: IslandShape {
        IslandShape(flare: flare, topRadius: state.docked ? 0 : radius, bottomRadius: radius)
    }

    var body: some View {
        VStack(spacing: 0) {
            if !state.opensDownward { Spacer(minLength: 0) }
            Group {
                if state.expanded {
                    ExpandedContent(model: model, state: state, controller: controller)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.92, anchor: edge)))
                } else {
                    PillContent(model: model)
                        .frame(height: IslandState.pillHeight)
                        .contentShape(.capsule)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, flare)
            .foregroundStyle(Mak8rBrand.ink)
            .font(Mak8rBrand.sans(13))
            // Liquid Glass brings its own rim, highlights and Reduce Transparency fallback.
            // A dark tint gives it body over any wallpaper, like a system HUD,
            // so it can be found at a glance and the dots keep their contrast.
            .background(.black.opacity(0.6), in: shape)
            .glassEffect(.regular, in: shape)
            .environment(\.colorScheme, .dark)
            .shadow(color: .black.opacity(shadowOpacity), radius: shadowRadius, y: shadowRadius / 2.5)
            .scaleEffect(state.dragging ? 1.06 : 1, anchor: state.docked ? .top : .center)
            // A new question nudges the island, so it is noticed from the corner of the eye.
            .phaseAnimator([1.0, 1.08, 1.0], trigger: state.attention) { content, scale in
                content.scaleEffect(reduceMotion ? 1 : scale, anchor: state.docked ? .top : .center)
            } animation: { _ in Mak8rBrand.Motion.spring }
            .offset(x: state.expanded ? 0 : state.shiftX)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                state.islandFrame = frame
                if !state.expanded && !state.dragging { state.pillWidth = frame.width }
            }
            .contextMenu { IslandMenu(model: model) }
            if state.opensDownward { Spacer(minLength: 0) }
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Reduced motion: lyhyt ristihäivytys jousten tilalla (BRAND.md §5).
        .animation(reduceMotion ? .easeInOut(duration: 0.22) : Mak8rBrand.Motion.spring, value: state.expanded)
        .animation(reduceMotion ? nil : Mak8rBrand.Motion.spring, value: state.dragging)
        .animation(reduceMotion ? nil : Mak8rBrand.Motion.spring, value: state.docked)
        .animation(reduceMotion ? nil : Mak8rBrand.Motion.spring, value: model.rows)
        .animation(reduceMotion ? .easeInOut(duration: 0.22) : Mak8rBrand.Motion.spring, value: model.pending.map(\.id))
    }
}

// MARK: - Pill

private struct PillContent: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: Mak8rBrand.Space.s2) {
            if model.rows.isEmpty {
                DotView(dot: .grey)
            } else {
                ForEach(model.rows) { DotView(dot: $0.dot) }
            }
            if model.jarvis.phase != .idle {
                JarvisPillBadge(jarvis: model.jarvis).padding(.leading, Mak8rBrand.Space.s1)
            }
            if model.talk.isRunning {
                TalkPillBadge(talk: model.talk).padding(.leading, Mak8rBrand.Space.s1)
            }
            if model.screenShare.active {
                Image(systemName: "iphone.radiowaves.left.and.right")
                    .font(Mak8rBrand.sans(11, weight: .semibold))
                    .foregroundStyle(Mak8rBrand.danger)
                    .padding(.leading, Mak8rBrand.Space.s1)
                    .help("Puhelin katsoo ja ohjaa ruutua")
                    .accessibilityLabel("Ruutu jaettu puhelimeen")
            }
            if model.waitingCount > 0 {
                Text("\(model.waitingCount) odottaa")
                    .font(Mak8rBrand.sans(11, weight: .semibold))
                    .foregroundStyle(Dot.orange.color)
                    .padding(.leading, Mak8rBrand.Space.s1)
                    .contentTransition(.numericText())
            }
        }
        .padding(.horizontal, Mak8rBrand.Space.s4)
        .frame(minWidth: 64)
    }
}

// MARK: - Expanded

private struct ExpandedContent: View {
    let model: AppModel
    let state: IslandState
    let controller: IslandController

    var body: some View {
        VStack(alignment: .leading, spacing: Mak8rBrand.Space.s3) {
            if model.talk.isRecent {
                TalkCard(talk: model.talk) { controller.collapse() }
            }
            if model.jarvis.isRecent {
                JarvisCard(jarvis: model.jarvis)
            }
            if let request = model.pending.first {
                QuestionCard(model: model, request: request, queued: model.pending.count - 1, controller: controller)
                    .id(request.id)
            }
            if model.rows.isEmpty, !model.jarvis.isRecent, !model.talk.isRecent {
                Text("Ei avoimia Ghostty-terminaaleja")
                    .font(Mak8rBrand.sans(12))
                    .foregroundStyle(Mak8rBrand.muted)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, Mak8rBrand.Space.s2)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                        TerminalRowView(row: row, shortcut: index < 9 ? index + 1 : nil, keyboardMode: state.keyboardMode) {
                            controller.jump(to: row.id)
                        }
                    }
                }
            }
            if !model.talk.isRecent { TalkStartRow(talk: model.talk) }
        }
        .padding(Mak8rBrand.Space.s3)
        .frame(width: 400)
    }
}

private struct TerminalRowView: View {
    let row: TerminalRow
    let shortcut: Int?
    let keyboardMode: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Mak8rBrand.Space.s3) {
                DotView(dot: row.dot, size: 8)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: Mak8rBrand.Space.s2) {
                        Text(row.repo)
                            .font(Mak8rBrand.sans(13, weight: .semibold))
                            .lineLimit(1)
                        if let branch = row.branch {
                            Text(branch)
                                .font(Mak8rBrand.mono(11))
                                .foregroundStyle(Mak8rBrand.muted)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    Text(row.activity)
                        .font(Mak8rBrand.sans(11))
                        .foregroundStyle(row.dot == .orange ? Dot.orange.color : Mak8rBrand.muted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: Mak8rBrand.Space.s2)
                if let shortcut {
                    Text("⌘\(shortcut)")
                        .font(Mak8rBrand.mono(11, weight: .medium))
                        .foregroundStyle(keyboardMode ? Mak8rBrand.muted : Mak8rBrand.faint)
                }
            }
            .padding(.horizontal, Mak8rBrand.Space.s2)
            .padding(.vertical, Mak8rBrand.Space.s2)
            .contentShape(.rect)
            .background(hovering ? Mak8rBrand.alt : .clear, in: .rect(cornerRadius: Mak8rBrand.Radius.md, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
    }
}

// MARK: - Question

private struct QuestionCard: View {
    let model: AppModel
    let request: PendingRequest
    let queued: Int
    let controller: IslandController

    var body: some View {
        let row = model.row(forTTY: request.tty)
        let isJarvis = request.tty == SessionStore.jarvisTTY
        VStack(alignment: .leading, spacing: Mak8rBrand.Space.s2) {
            HStack(spacing: Mak8rBrand.Space.s2) {
                DotView(dot: .orange, size: 8)
                Text(isJarvis ? "Jarvis" : row?.repo ?? "Claude").font(Mak8rBrand.sans(13, weight: .semibold)).lineLimit(1)
                if let branch = row?.branch {
                    Text(branch).font(Mak8rBrand.mono(11)).foregroundStyle(Mak8rBrand.muted).lineLimit(1)
                }
                Spacer()
                if queued > 0 {
                    Text("+\(queued) jonossa").font(Mak8rBrand.sans(11, weight: .medium)).foregroundStyle(Mak8rBrand.muted)
                }
            }
            switch request.kind {
            case .permission(let tool, let detail):
                PermissionBody(tool: tool, detail: detail, agent: isJarvis ? "Jarvis" : "Claude",
                               decide: { model.answer(request.id, with: $0) },
                               open: isJarvis ? nil : { open() })
            case .question(let questions):
                QuestionBody(questions: questions,
                             submit: { model.answer(request.id, with: .choices($0)) },
                             open: isJarvis ? nil : { open() })
            }
        }
        .padding(Mak8rBrand.Space.s3)
        .background(Mak8rBrand.alt, in: .rect(cornerRadius: Mak8rBrand.Radius.md, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Mak8rBrand.Radius.md, style: .continuous).strokeBorder(Mak8rBrand.line))
    }

    private func open() {
        model.openTerminal(for: request)
        controller.collapse()
    }
}

private struct PermissionBody: View {
    let tool: String
    let detail: String
    var agent = "Claude"
    let decide: (Answer) -> Void
    /// nil when there is no terminal to open (Jarvis runs headless).
    let open: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: Mak8rBrand.Space.s2) {
            Text(tool == "Bash" ? "Saako \(agent) ajaa komennon?" : "Saako \(agent) käyttää työkalua \(tool)?")
                .font(Mak8rBrand.sans(13))
            Text(detail)
                .font(Mak8rBrand.mono(11))
                .lineLimit(5)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Mak8rBrand.Space.s2)
                .background(Mak8rBrand.bg, in: .rect(cornerRadius: Mak8rBrand.Radius.sm, style: .continuous))
            HStack(spacing: Mak8rBrand.Space.s2) {
                Button("Salli") { decide(.allow) }.buttonStyle(IslandButtonStyle(prominent: true))
                Button("Kiellä") { decide(.deny) }.buttonStyle(IslandButtonStyle())
                Spacer()
                if let open { Button("Avaa ikkuna ↗", action: open).buttonStyle(IslandButtonStyle()) }
            }
        }
    }
}

private struct QuestionBody: View {
    let questions: [AskQuestion]
    let submit: ([String: String]) -> Void
    let open: (() -> Void)?
    @State private var index = 0
    @State private var answers: [String: String] = [:]
    @State private var selected: Set<String> = []

    var body: some View {
        if let question = questions[safe: index] {
            VStack(alignment: .leading, spacing: Mak8rBrand.Space.s2) {
                HStack {
                    if !question.header.isEmpty {
                        // Label-tyyli: Geist Mono, versaali, väljä kirjainväli.
                        Text(question.header.uppercased())
                            .font(Mak8rBrand.mono(11, weight: .medium))
                            .tracking(0.66)
                            .foregroundStyle(Mak8rBrand.muted)
                    }
                    Spacer()
                    if questions.count > 1 {
                        Text("\(index + 1)/\(questions.count)").font(Mak8rBrand.mono(11)).foregroundStyle(Mak8rBrand.muted)
                    }
                }
                Text(question.question).font(Mak8rBrand.sans(13))
                VStack(spacing: Mak8rBrand.Space.s1) {
                    ForEach(question.options, id: \.self) { option in
                        OptionButton(option: option, selected: selected.contains(option.label)) {
                            choose(option.label, in: question)
                        }
                    }
                }
                HStack(spacing: Mak8rBrand.Space.s2) {
                    if question.multiSelect {
                        Button("Valmis") { commit(question) }
                            .buttonStyle(IslandButtonStyle(prominent: true))
                            .disabled(selected.isEmpty)
                    }
                    Spacer()
                    if let open { Button("Avaa ikkuna ↗", action: open).buttonStyle(IslandButtonStyle()) }
                }
            }
        } else {
            HStack {
                Text("Claude kysyy jotain, mitä ei voi näyttää tässä.").font(Mak8rBrand.sans(12))
                Spacer()
                if let open { Button("Avaa ikkuna ↗", action: open).buttonStyle(IslandButtonStyle()) }
            }
        }
    }

    private func choose(_ label: String, in question: AskQuestion) {
        if question.multiSelect {
            if selected.contains(label) { selected.remove(label) } else { selected.insert(label) }
        } else {
            selected = [label]
            commit(question)
        }
    }

    private func commit(_ question: AskQuestion) {
        let labels = question.options.map(\.label).filter(selected.contains)
        answers[question.question] = labels.joined(separator: ", ")
        selected = []
        if index + 1 < questions.count {
            index += 1
        } else {
            submit(answers)
        }
    }
}

private struct OptionButton: View {
    let option: AskOption
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(option.label).font(Mak8rBrand.sans(12, weight: .medium))
                if !option.description.isEmpty {
                    Text(option.description).font(Mak8rBrand.sans(11)).foregroundStyle(Mak8rBrand.muted).lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Mak8rBrand.Space.s3)
            .padding(.vertical, Mak8rBrand.Space.s2)
            .contentShape(.rect)
            .background(
                selected ? Mak8rBrand.tintSoft : hovering ? Mak8rBrand.alt : Mak8rBrand.surface,
                in: .rect(cornerRadius: Mak8rBrand.Radius.sm, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Mak8rBrand.Radius.sm, style: .continuous)
                .strokeBorder(selected ? Mak8rBrand.tint : Mak8rBrand.line))
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Styles & menu

/// Instant press feedback, as on the pointer-down.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? Mak8rBrand.Motion.pressScale : 1)
            .animation(Mak8rBrand.Motion.spring, value: configuration.isPressed)
    }
}

/// The island's small buttons: the prominent one is ink, as every Mak8r primary button.
struct IslandButtonStyle: ButtonStyle {
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        Mak8rButtonStyle(prominent ? .primary : .secondary, compact: true).makeBody(configuration: configuration)
    }
}

struct IslandMenu: View {
    let model: AppModel

    var body: some View {
        if HookSetup.isInstalled {
            Button("Poista Claude-hookit") { HookSetup.uninstall() }
        } else {
            Button("Asenna Claude-hookit…") { HookSetup.offerInstall(force: true) }
        }
        Divider()
        Section("Jarvis") {
            if JarvisSettings.listening {
                Button("Kopioi osoite (\(JarvisSettings.baseURL))") { JarvisSettings.copyBaseURL() }
                Button("Kopioi API-avain") { JarvisSettings.copyKey() }
                Toggle("Salli ruudun ohjaus puhelimesta", isOn: Binding(
                    get: { JarvisSettings.screenEnabled },
                    set: { on in
                        JarvisSettings.screenEnabled = on
                        if on { ScreenShare.askForPermissions() }
                    }))
                Menu("Juttelun ääni (ElevenLabs)") {
                    Picker("Ääni", selection: Binding(get: { TalkVoice.voiceID }, set: { TalkVoice.choose($0) })) {
                        ForEach(TalkVoice.voices, id: \.id) { Text($0.name).tag($0.id) }
                    }
                    .pickerStyle(.inline)
                    Divider()
                    Toggle("Macilla Macin oma ääni", isOn: Binding(
                        get: { MacTalk.usesMacVoice }, set: { MacTalk.usesMacVoice = $0 }))
                    Button("Liitä API-avain leikepöydältä") { TalkVoice.pasteKey() }
                    Button("Poista API-avain") { TalkVoice.removeKey() }
                }
            } else {
                Text("Portti \(String(JarvisSettings.port)) on varattu")
            }
            if model.jarvis.isBusy || model.jarvis.isSpeaking {
                Button("Keskeytä Jarvis") { model.jarvis.cancel() }
            }
        }
        Divider()
        Section(Mak8rBrand.lockup) {
            Link(Mak8rBrand.lockupLinkTitle, destination: Mak8rBrand.lockupURL)
        }
        Divider()
        Button("Lopeta Terminal Handler") {
            model.releaseEverything()
            NSApp.terminate(nil)
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
