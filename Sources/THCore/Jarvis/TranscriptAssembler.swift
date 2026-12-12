import Foundation

/// Joins the pieces of one long spoken turn. Apple's recognizer stops after
/// about a minute, and on the device it may start its text over after a pause;
/// without this, the beginning of a thought would be lost.
/// Also compiled into the iPhone app (iOS/project.yml).
public struct TranscriptAssembler: Sendable, Equatable {
    private var committed = ""
    private var current = ""

    public init() {}

    public var text: String {
        [committed, current].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// The recognizer's latest text of the piece it is working on.
    public mutating func partial(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if startedOver(text) { commit() }
        current = text
    }

    /// The recognizer ended; what comes next is a new piece.
    public mutating func commit() {
        committed = text
        current = ""
    }

    /// A revision keeps most of the text; a restart is suddenly much shorter
    /// and begins with another word.
    private func startedOver(_ text: String) -> Bool {
        guard current.count >= 12, text.count * 2 < current.count else { return false }
        return Self.firstWord(text) != Self.firstWord(current)
    }

    private static func firstWord(_ text: String) -> String {
        String(text.split(separator: " ").first ?? "").lowercased()
    }
}
