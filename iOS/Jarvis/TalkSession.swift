import Foundation
import Observation
import UIKit

/// One event of the Mac's `/jarvis/talk` stream.
enum TalkEvent {
    case started(String)
    case sentence(TalkSentence)
    case notice(String)
    case done
}

struct TalkSentence {
    var text: String
    /// MP3 from the Mac; nil when the phone reads the sentence itself.
    var audio: Data?
}

/// A conversation with Claude: listen → think → speak → listen again,
/// without touching the phone, until a long silence or "lopeta juttelu".
@MainActor
@Observable
final class TalkSession {
    enum Phase: Equatable {
        case idle, listening, thinking, speaking
        case failed(String)
    }

    struct Line: Identifiable, Equatable {
        let id = UUID()
        var mine: Bool
        var text: String
    }

    private(set) var phase: Phase = .idle
    private(set) var lines: [Line] = []
    /// What is being said right now.
    private(set) var heard = ""
    private(set) var notice: String?

    private let listener = Listener()
    private let speaker = Speaker()
    private var loop: Task<Void, Never>?
    private var reader: Task<Void, Never>?
    /// The Mac's id of this conversation, so that it remembers the earlier turns.
    private var talk: String?
    private var interrupted = false
    /// The sentence being spoken, and the one an interruption cut off.
    private var current: String?
    private var cut: String?

    /// Nobody has said anything for this long: the microphone is closed.
    private static let patience: TimeInterval = 60

    init() {
        listener.onPartial = { [weak self] text in self?.heard = text }
    }

    var isRunning: Bool { loop != nil }

    func start() {
        guard loop == nil else { return }
        guard let client = Settings.client else {
            phase = .failed(RemoteError.notConfigured.localizedDescription)
            return
        }
        UIApplication.shared.isIdleTimerDisabled = true
        loop = Task {
            await converse(client)
            guard !Task.isCancelled else { return }  // `pause` has cleaned up already
            loop = nil
            release()
        }
    }

    /// Stops everything; `start()` goes on with the same conversation.
    func pause() {
        loop?.cancel()
        loop = nil
        interrupted = true
        reader?.cancel()
        listener.cancel()
        speaker.stop()
        phase = .idle
        release()
    }

    /// Forgets the conversation; the next one starts from nothing.
    func reset() {
        pause()
        talk = nil
        cut = nil
        lines = []
        heard = ""
        notice = nil
    }

    /// The big button: send now, take the floor, or go on.
    func mainButton() {
        switch phase {
        case .idle, .failed: start()
        case .listening: listener.finish()
        case .thinking, .speaking: interrupt()
        }
    }

    // MARK: Flow

    private func interrupt() {
        interrupted = true
        cut = current
        reader?.cancel()
        speaker.stop()
    }

    private func release() {
        speaker.endConversation()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func converse(_ client: RemoteClient) async {
        while !Task.isCancelled {
            heard = ""
            phase = .listening
            let text: String
            do {
                text = try await listener.listen(pause: Settings.talkPause, patience: Self.patience, continuous: true)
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
            if let failure = await answer(text, client: client) {
                if Task.isCancelled { return }
                phase = .failed(failure)
                await speaker.speak("Yhteys katkesi.")
                return
            }
        }
    }

    /// Speaks the answer while it is still arriving. Returns what went wrong.
    private func answer(_ text: String, client: RemoteClient) async -> String? {
        phase = .thinking
        interrupted = false
        current = nil
        notice = nil
        let request = TalkTurn(text: text, talk: talk, cut: cut, voice: Settings.talkPhoneVoice ? "phone" : "mac")
        cut = nil
        var failure: String?
        var line: Int?
        let (sentences, queue) = AsyncStream<TalkSentence>.makeStream()
        let reader = Task {
            do {
                for try await event in client.talk(request) {
                    switch event {
                    case .started(let id): talk = id
                    case .sentence(let sentence): queue.yield(sentence)
                    case .notice(let text): notice = text
                    case .done: break
                    }
                }
            } catch {
                if !Task.isCancelled { failure = RemoteError.describe(error) }
            }
            queue.finish()
        }
        self.reader = reader
        for await sentence in sentences {
            if interrupted || Task.isCancelled { break }
            phase = .speaking
            current = sentence.text
            if let line { lines[line].text += " " + sentence.text } else {
                lines.append(Line(mine: false, text: sentence.text))
                line = lines.count - 1
            }
            await speaker.say(sentence.text, audio: sentence.audio)
        }
        current = nil
        reader.cancel()
        return interrupted ? nil : failure
    }
}
