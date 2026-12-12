import Foundation

// The spoken conversation between the phone and Claude ("Juttele"). Unlike a
// Jarvis command it uses no tools: the answer is streamed sentence by
// sentence, each with its audio, so the phone starts speaking at once.

// MARK: - Sentences

/// Cuts streamed text into sentences as soon as each one is complete.
public struct SentenceSplitter: Sendable {
    /// Shorter pieces ("Joo.") are spoken together with the next sentence.
    public static let minimumLength = 12
    /// Abbreviations that never end a sentence.
    private static let abbreviations: Set<String> = ["esim", "mm", "ns", "vrt", "ks", "klo", "nro", "n", "ts", "dr", "prof"]
    private static let terminators: Set<Character> = [".", "!", "?", "…"]
    private static let closers: Set<Character> = ["\"", "”", "'", "’", ")", "]", "*"]

    private var pending: [Character] = []

    public init() {}

    public mutating func append(_ text: String) -> [String] {
        // Character by character would split "\r\n" and combining marks; re-segment the whole.
        pending = Array(String(pending) + text)
        var sentences: [String] = []
        while let end = boundary() {
            let sentence = Self.trim(pending[..<end])
            pending.removeFirst(end)
            if !sentence.isEmpty { sentences.append(sentence) }
        }
        return sentences
    }

    /// Whatever is left once the answer is complete.
    public mutating func flush() -> String? {
        defer { pending = [] }
        let rest = Self.trim(pending[...])
        return rest.isEmpty ? nil : rest
    }

    /// The index after the first complete sentence. A full stop counts only
    /// once the next word is seen: "13. joulukuuta" is not a boundary.
    private func boundary() -> Int? {
        var i = 0
        while i < pending.count {
            let c = pending[i]
            if c.isNewline, Self.trim(pending[..<i]).count >= Self.minimumLength { return i + 1 }
            guard Self.terminators.contains(c) else { i += 1; continue }
            var end = i + 1
            while end < pending.count, Self.terminators.contains(pending[end]) || Self.closers.contains(pending[end]) { end += 1 }
            var next = end
            while next < pending.count, pending[next].isWhitespace { next += 1 }
            guard next < pending.count else { return nil }
            if next > end, !pending[next].isLowercase, !isAbbreviation(before: i),
               Self.trim(pending[..<end]).count >= Self.minimumLength {
                return end
            }
            i = end
        }
        return nil
    }

    private func isAbbreviation(before index: Int) -> Bool {
        guard pending[index] == "." else { return false }
        let word = pending[..<index].reversed().prefix { $0.isLetter }.reversed()
        return Self.abbreviations.contains(String(word).lowercased())
    }

    private static func trim(_ characters: ArraySlice<Character>) -> String {
        String(characters).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Claude, kept running

/// Lines of `claude -p --input-format stream-json --output-format stream-json
/// --include-partial-messages`.
public enum TalkStream {
    public enum Event: Sendable, Equatable {
        case delta(String)
        case result(text: String, isError: Bool)
    }

    public static func event(fromLine line: Data) -> Event? {
        guard let json = JSONValue.parse(line) else { return nil }
        switch json["type"]?.string {
        case "stream_event":
            guard json["event"]?["type"]?.string == "content_block_delta",
                  json["event"]?["delta"]?["type"]?.string == "text_delta",
                  let text = json["event"]?["delta"]?["text"]?.string else { return nil }
            return .delta(text)
        case "result":
            let isError = json["is_error"]?.bool ?? (json["subtype"]?.string != "success")
            return .result(text: json["result"]?.string ?? "", isError: isError)
        default:
            return nil
        }
    }

    public static func userMessage(_ text: String) -> Data {
        line(["type": .string("user"), "message": .object([
            "role": .string("user"),
            "content": .array([.object(["type": .string("text"), "text": .string(text)])]),
        ])])
    }

    /// Ends the running turn; the process stays up and reports a `result`.
    public static func interrupt(id: String) -> Data {
        line(["type": .string("control_request"), "request_id": .string(id),
              "request": .object(["subtype": .string("interrupt")])])
    }

    private static func line(_ fields: [String: JSONValue]) -> Data {
        JSONValue.object(fields).encoded() + Data("\n".utf8)
    }
}

// MARK: - The phone's route

/// What the phone hears back, as server-sent events.
public enum TalkEvent: Sendable, Equatable {
    /// The conversation's id, sent back with the next turn.
    case started(talk: String)
    /// One sentence; without audio the phone reads it with its own voice.
    case sentence(text: String, audio: Data?)
    /// Something to show but not speak, e.g. why the voice changed.
    case notice(String)
    case done
    case failed(String)

    public var isFinal: Bool {
        switch self {
        case .done, .failed: true
        default: false
        }
    }

    public func encoded() -> Data {
        var fields: [String: JSONValue]
        switch self {
        case .started(let talk): fields = ["type": .string("started"), "talk": .string(talk)]
        case .sentence(let text, let audio):
            fields = ["type": .string("sentence"), "text": .string(text)]
            if let audio { fields["audio"] = .string(audio.base64EncodedString()) }
        case .notice(let text): fields = ["type": .string("notice"), "text": .string(text)]
        case .done: fields = ["type": .string("done")]
        case .failed(let text): fields = ["type": .string("failed"), "text": .string(text)]
        }
        return Data("data: ".utf8) + JSONValue.object(fields).encoded() + Data("\n\n".utf8)
    }

    /// Keeps the connection open, and reveals a phone that hung up.
    public static let heartbeat = Data(":\n\n".utf8)
}

public struct TalkRequest: Sendable, Equatable {
    public var text: String
    /// The conversation to continue, always in UUID form; nil starts one.
    public var talk: String?
    /// The sentence during which the user stopped the previous answer.
    public var cut: String?
    /// The phone reads the answer itself; nothing is sent to ElevenLabs.
    public var phoneVoice: Bool

    public init(text: String, talk: String? = nil, cut: String? = nil, phoneVoice: Bool = false) {
        self.text = text
        self.talk = talk
        self.cut = cut
        self.phoneVoice = phoneVoice
    }

    public static func parse(_ body: Data) -> TalkRequest? {
        guard let json = JSONValue.parse(body) else { return nil }
        func field(_ name: String) -> String? {
            let value = json[name]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
            return value?.isEmpty == false ? value : nil
        }
        guard let text = field("text") else { return nil }
        // The id becomes a command-line argument: nothing but a UUID will do.
        let talk = field("talk").flatMap { UUID(uuidString: $0)?.uuidString.lowercased() }
        return TalkRequest(text: text, talk: talk, cut: field("cut"), phoneVoice: field("voice") == "phone")
    }

    /// What Claude is told: it otherwise believes its whole answer was heard.
    public var prompt: String {
        guard let cut else { return text }
        return "(Keskeytin sinut, kun sanoit: ”\(cut)” En kuullut loppua.)\n\n\(text)"
    }
}

/// Events from the main actor to the HTTP thread that writes them out.
public final class TalkOutput: @unchecked Sendable {
    private let condition = NSCondition()
    private var events: [TalkEvent] = []
    private var closed = false

    public init() {}

    public var isClosed: Bool { condition.withLock { closed } }

    public func send(_ event: TalkEvent) {
        condition.withLock {
            guard !closed else { return }
            events.append(event)
            condition.signal()
        }
    }

    /// Drops what is unsent; the reader sees `.closed`.
    public func close() {
        condition.withLock {
            closed = true
            events = []
            condition.signal()
        }
    }

    public enum Next: Equatable { case event(TalkEvent), timeout, closed }

    public func next(timeout: TimeInterval) -> Next {
        let deadline = Date.now.addingTimeInterval(timeout)
        condition.lock()
        defer { condition.unlock() }
        while events.isEmpty {
            if closed { return .closed }
            if !condition.wait(until: deadline), events.isEmpty { return closed ? .closed : .timeout }
        }
        return .event(events.removeFirst())
    }
}
