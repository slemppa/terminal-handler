import Foundation

/// "Lopeta juttelu" ends the spoken conversation; "lopeta" inside a thought
/// does not. Also compiled into the iPhone app (iOS/project.yml).
public enum TalkGoodbye {
    private static let phrases: Set<String> = [
        "lopeta", "lopeta juttelu", "lopetetaan juttelu", "lopeta keskustelu", "lopetetaan tähän",
    ]

    public static func matches(_ text: String) -> Bool {
        phrases.contains(text.lowercased().filter { $0.isLetter || $0 == " " }.trimmingCharacters(in: .whitespaces))
    }
}
