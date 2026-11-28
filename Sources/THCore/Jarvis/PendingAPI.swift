import Foundation
import Synchronization

// MARK: - Every held question, on the phone

/// One question the island is holding, as the phone sees it.
public struct PhonePending: Sendable, Equatable {
    public var id: UUID
    public var repo: String
    public var branch: String?
    public var kind: RequestKind
    /// Claude's own one-line description of a command, when it gave one.
    public var description: String?
    /// Folder, diff and hosts shown with a permission.
    public var context: ApprovalContext
    /// Where the repo stood when the question arrived. An answer counts
    /// only while it still stands there.
    public var repoState: RepoState?
    public var createdAt: Date

    public init(id: UUID, repo: String, branch: String? = nil, kind: RequestKind, description: String? = nil,
                context: ApprovalContext = ApprovalContext(), repoState: RepoState? = nil, createdAt: Date) {
        self.id = id
        self.repo = repo
        self.branch = branch
        self.kind = kind
        self.description = description
        self.context = context
        self.repoState = repoState
        self.createdAt = createdAt
    }

    /// The repo has moved (another branch or commit) since the question
    /// arrived, so what the card showed no longer holds.
    public func isStale(now current: RepoState?) -> Bool {
        guard let repoState else { return false }
        return current != repoState
    }
}

/// The island's held questions, shared between the main actor (which
/// publishes them) and the HTTP threads (which long-poll for changes).
public final class PendingBoard: Sendable {
    public struct Snapshot: Sendable, Equatable {
        public var items: [PhonePending]
        /// Grows on every change, so the phone can wait for the next one.
        public var version: Int
    }

    private let state = Mutex(Snapshot(items: [], version: 0))
    /// Questions dropped because their repo moved, so a late tap on the
    /// phone hears why. The newest few are kept.
    private let stale = Mutex<[UUID]>([])

    public init() {}

    /// An unchanged list is not a change.
    public func publish(_ items: [PhonePending]) {
        state.withLock { state in
            guard state.items != items else { return }
            state.items = items
            state.version += 1
        }
    }

    public func snapshot() -> Snapshot { state.withLock { $0 } }

    public func item(_ id: UUID) -> PhonePending? {
        state.withLock { state in state.items.first { $0.id == id } }
    }

    public func markStale(_ ids: [UUID]) {
        stale.withLock { list in
            list.append(contentsOf: ids)
            if list.count > 50 { list.removeFirst(list.count - 50) }
        }
    }

    public func isStale(_ id: UUID) -> Bool { stale.withLock { $0.contains(id) } }

    /// Blocks until the list differs from `version`, or until `timeout`.
    /// Without `version` it returns at once.
    public func wait(after version: Int?, timeout: TimeInterval, poll: TimeInterval = 0.25) -> Snapshot {
        let deadline = Date.now.addingTimeInterval(timeout)
        while true {
            let current = snapshot()
            guard let version, current.version == version, Date.now < deadline else { return current }
            Thread.sleep(forTimeInterval: poll)
        }
    }
}

/// Bodies of `/jarvis/pending` and `/jarvis/pending/answer`.
///
/// `POST /jarvis/pending {"after": 3}` waits up to `RemoteAPI.waitSeconds`
/// for the list to change from version 3, then returns
/// `{"version": 4, "pending": [...]}`. Without `after` it returns at once.
///
/// `POST /jarvis/pending/answer` takes `{"id": "<uuid>", "choice": "Salli"}`
/// for a permission (or a single question), or
/// `{"id": "<uuid>", "answers": {"<question>": "<label>"}}` for questions;
/// several labels of a multi-select question are comma-joined.
public enum PendingAPI {
    public static func after(_ body: Data) -> Int? {
        switch JSONValue.parse(body)?["after"] {
        case .int(let n)?: Int(n)
        case .number(let n)?: Int(exactly: n)
        case .string(let s)?: Int(s)
        default: nil
        }
    }

    public enum Reply: Sendable, Equatable {
        case choice(String)
        case answers([String: String])
    }

    public struct AnswerBody: Sendable, Equatable {
        public var id: UUID
        public var reply: Reply
    }

    public static func answerBody(_ body: Data) -> AnswerBody? {
        guard let json = JSONValue.parse(body),
              let id = json["id"]?.string.flatMap(UUID.init(uuidString:)) else { return nil }
        if let answers = json["answers"]?.object {
            let strings = answers.compactMapValues(\.string)
            guard strings.count == answers.count, !strings.isEmpty else { return nil }
            return AnswerBody(id: id, reply: .answers(strings))
        }
        guard let choice = json["choice"]?.string else { return nil }
        return AnswerBody(id: id, reply: .choice(choice))
    }

    /// What to send back to Claude, or nil when the reply does not fit the
    /// question: every question needs an answer, and only its own labels count.
    public static func resolve(_ reply: Reply, for kind: RequestKind) -> Answer? {
        switch (kind, reply) {
        case (.permission, .choice(let choice)):
            return RemotePrompt.isAllow(choice) ? .allow : .deny
        case (.permission, .answers):
            return nil
        case (.question(let questions), .choice(let choice)):
            guard questions.count == 1 else { return nil }
            return resolve(.answers([questions[0].question: choice]), for: kind)
        case (.question(let questions), .answers(let answers)):
            guard !questions.isEmpty, answers.count == questions.count else { return nil }
            for q in questions {
                guard let given = answers[q.question] else { return nil }
                let labels = Set(q.options.map(\.label))
                let picked = q.multiSelect
                    ? given.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                    : [given]
                guard !picked.isEmpty, picked.allSatisfy(labels.contains) else { return nil }
            }
            return .choices(answers)
        }
    }

    public static func body(_ snapshot: PendingBoard.Snapshot, now: Date = .now) -> Data {
        JSONValue.object([
            "version": .int(Int64(snapshot.version)),
            "pending": .array(snapshot.items.map { item(json: $0, now: now) }),
        ]).encoded()
    }

    static func item(json p: PhonePending, now: Date) -> JSONValue {
        var fields: [String: JSONValue] = [
            "id": .string(p.id.uuidString),
            "repo": .string(p.repo),
            "age_seconds": .int(Int64(max(0, now.timeIntervalSince(p.createdAt)))),
        ]
        if let branch = p.branch { fields["branch"] = .string(branch) }
        if let description = p.description, !description.isEmpty { fields["description"] = .string(description) }
        if let cwd = p.context.cwd, !cwd.isEmpty { fields["cwd"] = .string(cwd) }
        if !p.context.diff.isEmpty {
            fields["diff"] = .array(p.context.diff.map { .object(["op": .string($0.op.rawValue), "text": .string($0.text)]) })
            fields["diff_truncated"] = .bool(p.context.diffTruncated)
        }
        if !p.context.hosts.isEmpty { fields["hosts"] = .array(p.context.hosts.map { .string($0) }) }
        if let commit = p.repoState?.commit { fields["commit"] = .string(String(commit.prefix(7))) }
        switch p.kind {
        case .permission(let tool, let detail):
            fields["kind"] = .string("permission")
            fields["tool"] = .string(tool)
            fields["detail"] = .string(detail)
            fields["options"] = .array([.string(RemotePrompt.allow), .string(RemotePrompt.deny)])
        case .question(let questions):
            fields["kind"] = .string("question")
            fields["questions"] = .array(questions.map { q in
                .object([
                    "question": .string(q.question),
                    "header": .string(q.header),
                    "multi_select": .bool(q.multiSelect),
                    "options": .array(q.options.map {
                        .object(["label": .string($0.label), "description": .string($0.description)])
                    }),
                ])
            })
        }
        return .object(fields)
    }

    public static let gone = "Kysymykseen on jo vastattu."
    public static let repoMoved = "Repo muuttui kysymyksen jälkeen, joten vastausta ei käytetty. Kysymys palautettiin terminaaliin."
    public static let mismatch = "Vastaus ei sovi kysymykseen."
}

// MARK: - Is someone at the Mac?

public enum Presence {
    /// After this long without keyboard or mouse input, nobody is at the Mac.
    public static let awayAfter: TimeInterval = 120

    /// A question for the focused terminal goes straight to it only while
    /// someone is at the Mac. Input from the phone's screen view does not
    /// count: the phone answers those itself.
    public static func isAtMac(idleSeconds: TimeInterval, phoneWatchingScreen: Bool) -> Bool {
        !phoneWatchingScreen && idleSeconds < awayAfter
    }
}
