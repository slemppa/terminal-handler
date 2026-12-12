import Foundation
import Observation
import THCore

/// "Juttele" on the Mac itself: listen → think → speak → listen again, shown
/// in the island. The same conversation as the phone's `TalkSession`, but the
/// Claude process and the voice are called directly instead of over HTTP.
@Observable
final class MacTalk {
    enum Phase: Equatable {
        case idle, listening, thinking, speaking
        case failed(String)
    }

    struct Line: Identifiable, Equatable {
        let id = UUID()
        var mine: Bool
        var text: String
    }

    private(set) var phase: Phase = .idle {
        didSet { if phase != oldValue { updatedAt = .now; onPhaseChange?(phase) } }
    }
    private(set) var lines: [Line] = []
    /// What is being said right now.
    private(set) var heard = ""
    private(set) var notice: String?
    private var updatedAt: Date?

    /// Called when the phase changes, so the island can open, hold and close.
    @ObservationIgnored var onPhaseChange: ((Phase) -> Void)?

    /// Its own controller: the phone may be in another conversation.
    @ObservationIgnored private let controller = TalkController(reader: "Mac")
    @ObservationIgnored private let listener = Listener()
    @ObservationIgnored private let speaker = Speaker()
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var output: TalkOutput?
    @ObservationIgnored private var talk: String?
    @ObservationIgnored private var interrupted = false
    /// The sentence being spoken, and the one an interruption cut off.
    @ObservationIgnored private var current: String?
    @ObservationIgnored private var cut: String?

    /// Nobody has said anything for this long: the microphone is closed.
    private static let patience: TimeInterval = 60

    init() {
        listener.onPartial = { [weak self] text in self?.heard = text }
    }

    /// How long a pause ends the turn (`jarvisTalkPause`, seconds).
    private static var pause: TimeInterval {
        let value = UserDefaults.standard.double(forKey: "jarvisTalkPause")
        return value > 0 ? min(max(value, 1), 10) : 2.5
    }

    /// The Mac reads the answers itself: nothing is sent to ElevenLabs.
    static var usesMacVoice: Bool {
        get { UserDefaults.standard.bool(forKey: "jarvisTalkMacVoice") }
        set { UserDefaults.standard.set(newValue, forKey: "jarvisTalkMacVoice") }
    }

    var isRunning: Bool {
        switch phase {
        case .listening, .thinking, .speaking: true
        case .idle, .failed: false
        }
    }

    /// Worth showing in the island: running, or ended within the last few minutes.
    var isRecent: Bool {
        if isRunning { return true }
        guard let updatedAt else { return false }
        return Date.now.timeIntervalSince(updatedAt) < 5 * 60
    }

    // MARK: Controls

    /// The hotkey: start, send now, or take the floor. Pressed before
    /// anything is said, it closes the microphone.
    func advance() {
        switch phase {
        case .idle, .failed: start()
        case .listening: listener.finish()
        case .thinking, .speaking: interrupt()
        }
    }

    func start() {
        guard loop == nil else { return }
        notice = nil
        phase = .listening
        loop = Task {
            await converse()
            guard !Task.isCancelled else { return }  // `pause` has cleaned up already
            loop = nil
            speaker.endConversation()
        }
    }

    /// Stops everything; `start()` goes on with the same conversation.
    func pause() {
        guard loop != nil else { return }
        loop?.cancel()
        loop = nil
        hangUp()
        listener.cancel()
        speaker.endConversation()
        heard = ""
        phase = .idle
    }

    /// Forgets the conversation; the next one starts from nothing.
    func reset() {
        pause()
        talk = nil
        cut = nil
        lines = []
        notice = nil
        updatedAt = nil
        phase = .idle
        updatedAt = nil
    }

    func shutdown() {
        pause()
        controller.stop()
    }

    // MARK: Flow

    private func interrupt() {
        cut = current
        hangUp()
        speaker.stop()
    }

    private func hangUp() {
        interrupted = true
        if let output { controller.disconnected(output) }
    }

    private func converse() async {
        while !Task.isCancelled {
            heard = ""
            phase = .listening
            let text: String
            do {
                text = try await listener.listen(pause: Self.pause, patience: Self.patience, continuous: true)
            } catch is CancellationError {
                return
            } catch {
                if !Task.isCancelled { phase = .failed(error.localizedDescription) }
                return
            }
            if Task.isCancelled { return }
            heard = ""
            guard !text.isEmpty, !TalkGoodbye.matches(text) else {
                phase = .idle
                return
            }
            lines.append(Line(mine: true, text: text))
            let failure = await answer(text)
            if Task.isCancelled { return }
            if let failure {
                phase = .failed(failure)
                return
            }
        }
    }

    /// Speaks the answer while it is still arriving. Returns what went wrong.
    private func answer(_ text: String) async -> String? {
        phase = .thinking
        interrupted = false
        current = nil
        notice = nil
        let request = TalkRequest(text: text, talk: talk, cut: cut, phoneVoice: Self.usesMacVoice)
        cut = nil
        let output = TalkOutput()
        self.output = output
        // Read ahead, so the island learns the conversation's id and notices at once.
        let (sentences, queue) = AsyncStream<(text: String, audio: Data?)>.makeStream()
        var failure: String?
        let reader = Task {
            for await event in output.events() {
                switch event {
                case .started(let id): talk = id
                case .sentence(let text, let audio): queue.yield((text, audio))
                case .notice(let text): notice = text
                case .failed(let text): failure = text
                case .done: break
                }
            }
            queue.finish()
        }
        controller.submit(request, output: output)

        var line: Line.ID?
        for await sentence in sentences {
            if interrupted || Task.isCancelled { break }
            phase = .speaking
            current = sentence.text
            if let line, let index = lines.firstIndex(where: { $0.id == line }) {
                lines[index].text += " " + sentence.text
            } else {
                let new = Line(mine: false, text: sentence.text)
                lines.append(new)
                line = new.id
            }
            await speaker.say(sentence.text, audio: sentence.audio)
        }
        reader.cancel()
        // A new answer may already be running after `pause()` and `start()`.
        if self.output === output {
            current = nil
            self.output = nil
        }
        return interrupted ? nil : failure
    }
}

private extension TalkOutput {
    /// The events off the main thread: `next` blocks while Claude thinks.
    nonisolated func events() -> AsyncStream<TalkEvent> {
        AsyncStream { continuation in
            Thread.detachNewThread {
                reading: while true {
                    switch self.next(timeout: 60) {
                    case .event(let event):
                        continuation.yield(event)
                        if event.isFinal { break reading }
                    case .timeout: continue
                    case .closed: break reading
                    }
                }
                continuation.finish()
            }
        }
    }
}
