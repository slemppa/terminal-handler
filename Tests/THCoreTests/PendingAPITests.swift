import Foundation
import Testing
@testable import THCore

private let bash = RequestKind.permission(tool: "Bash", detail: "npm test")
private let pickOne = RequestKind.question([
    AskQuestion(question: "Kumpi?", header: "Valinta",
                options: [AskOption(label: "A", description: ""), AskOption(label: "B", description: "")],
                multiSelect: false),
])
private let twoQuestions = RequestKind.question([
    AskQuestion(question: "Kumpi?", header: "", options: [AskOption(label: "A", description: ""), AskOption(label: "B", description: "")], multiSelect: false),
    AskQuestion(question: "Mitkä?", header: "", options: [AskOption(label: "X", description: ""), AskOption(label: "Y", description: "")], multiSelect: true),
])

@Suite struct PendingRouteTests {
    private let tailnet = ["host": "mac.tail1234.ts.net", "content-type": "application/json", "authorization": "Bearer k1"]

    @Test func routes() {
        #expect(JarvisAPI.route(HTTPRequest(method: "POST", path: "/jarvis/pending")) == .pendingList)
        #expect(JarvisAPI.route(HTTPRequest(method: "POST", path: "/jarvis/pending/")) == .pendingList)
        #expect(JarvisAPI.route(HTTPRequest(method: "POST", path: "/jarvis/pending/answer")) == .pendingAnswer)
        #expect(JarvisAPI.route(HTTPRequest(method: "POST", path: "/jarvis/answer")) == .remoteAnswer)
        #expect(JarvisAPI.Route.pendingList.isRemote && JarvisAPI.Route.pendingAnswer.isRemote)
        #expect(!JarvisAPI.Route.pendingAnswer.isScreen)
    }

    @Test func needTheKeyButNotScreenSharing() {
        let request = HTTPRequest(method: "POST", path: "/jarvis/pending", headers: tailnet, body: Data("{}".utf8))
        #expect(JarvisAPI.check(request, route: .pendingList, apiKey: "k1", screenEnabled: false) == nil)
        #expect(JarvisAPI.check(request, route: .pendingAnswer, apiKey: "k2") == .unauthorized)
        #expect(JarvisAPI.check(request, route: .pendingList, apiKey: nil) == .unauthorized)
    }
}

@Suite struct PendingAPITests {
    @Test func afterVersion() {
        #expect(PendingAPI.after(Data(#"{"after": 3}"#.utf8)) == 3)
        #expect(PendingAPI.after(Data(#"{"after": "4"}"#.utf8)) == 4)
        #expect(PendingAPI.after(Data("{}".utf8)) == nil)
        #expect(PendingAPI.after(Data()) == nil)
    }

    @Test func answerBodies() throws {
        let id = UUID()
        let choice = try #require(PendingAPI.answerBody(Data(#"{"id": "\#(id.uuidString)", "choice": "Salli"}"#.utf8)))
        #expect(choice == .init(id: id, reply: .choice("Salli")))
        let answers = try #require(PendingAPI.answerBody(Data(#"{"id": "\#(id.uuidString)", "answers": {"Kumpi?": "A"}}"#.utf8)))
        #expect(answers.reply == .answers(["Kumpi?": "A"]))
        #expect(PendingAPI.answerBody(Data(#"{"id": "nope", "choice": "Salli"}"#.utf8)) == nil)
        #expect(PendingAPI.answerBody(Data(#"{"id": "\#(id.uuidString)"}"#.utf8)) == nil)
        #expect(PendingAPI.answerBody(Data(#"{"id": "\#(id.uuidString)", "answers": {"Kumpi?": 1}}"#.utf8)) == nil)
    }

    @Test func permissionNeedsAnExplicitYes() {
        #expect(PendingAPI.resolve(.choice("Salli"), for: bash) == .allow)
        #expect(PendingAPI.resolve(.choice("joo"), for: bash) == .allow)
        #expect(PendingAPI.resolve(.choice("Kiellä"), for: bash) == .deny)
        #expect(PendingAPI.resolve(.choice("ehkä"), for: bash) == .deny)
        #expect(PendingAPI.resolve(.answers(["x": "Salli"]), for: bash) == nil)
    }

    @Test func questionsTakeOnlyTheirOwnLabels() {
        #expect(PendingAPI.resolve(.choice("B"), for: pickOne) == .choices(["Kumpi?": "B"]))
        #expect(PendingAPI.resolve(.choice("C"), for: pickOne) == nil)
        #expect(PendingAPI.resolve(.choice("A"), for: twoQuestions) == nil)
        #expect(PendingAPI.resolve(.answers(["Kumpi?": "A"]), for: twoQuestions) == nil)
        #expect(PendingAPI.resolve(.answers(["Kumpi?": "A", "Mitkä?": "X, Y"]), for: twoQuestions)
                == .choices(["Kumpi?": "A", "Mitkä?": "X, Y"]))
        #expect(PendingAPI.resolve(.answers(["Kumpi?": "A, B", "Mitkä?": "X"]), for: twoQuestions) == nil)
        #expect(PendingAPI.resolve(.answers(["Kumpi?": "A", "Mitkä?": "X, Z"]), for: twoQuestions) == nil)
    }

    @Test func bodyShape() throws {
        let id = UUID()
        let now = Date(timeIntervalSince1970: 1000)
        let items = [
            PhonePending(id: id, repo: "ihmi", branch: "main", kind: bash, description: "Ajaa testit", createdAt: now.addingTimeInterval(-42)),
            PhonePending(id: UUID(), repo: "riittaa", kind: twoQuestions, createdAt: now),
        ]
        let json = try #require(JSONValue.parse(PendingAPI.body(.init(items: items, version: 7), now: now)))
        #expect(json["version"] == .int(7))
        let list = try #require(json["pending"]?.array)
        #expect(list.count == 2)
        #expect(list[0]["id"]?.string == id.uuidString)
        #expect(list[0]["kind"]?.string == "permission")
        #expect(list[0]["detail"]?.string == "npm test")
        #expect(list[0]["description"]?.string == "Ajaa testit")
        #expect(list[0]["branch"]?.string == "main")
        #expect(list[0]["age_seconds"] == .int(42))
        #expect(list[0]["options"] == .array([.string("Salli"), .string("Kiellä")]))
        #expect(list[1]["kind"]?.string == "question")
        #expect(list[1]["branch"] == nil)
        #expect(list[1]["questions"]?.array?[1]["multi_select"] == .bool(true))
        #expect(list[1]["questions"]?.array?[0]["options"]?.array?[1]["label"]?.string == "B")
    }
}

@Suite struct PendingBoardTests {
    private let item = PhonePending(id: UUID(), repo: "ihmi", kind: bash, createdAt: .now)

    @Test func versionGrowsOnlyOnChange() {
        let board = PendingBoard()
        #expect(board.snapshot().version == 0)
        board.publish([])
        #expect(board.snapshot().version == 0)
        board.publish([item])
        board.publish([item])
        #expect(board.snapshot().version == 1)
        #expect(board.item(item.id) == item)
        board.publish([])
        #expect(board.snapshot().version == 2)
        #expect(board.item(item.id) == nil)
    }

    @Test func waitReturnsOnChangeOrTimeout() async {
        let board = PendingBoard()
        // No version: at once.
        #expect(board.wait(after: nil, timeout: 5).version == 0)
        // Nothing changes: times out with the same list.
        #expect(board.wait(after: 0, timeout: 0.05, poll: 0.01).version == 0)
        // An old version: at once.
        board.publish([item])
        #expect(board.wait(after: 0, timeout: 5).items == [item])
        let waiter = Task.detached { [board] in board.wait(after: 1, timeout: 5, poll: 0.01) }
        try? await Task.sleep(for: .milliseconds(50))
        board.publish([])
        #expect(await waiter.value.version == 2)
    }
}

@Suite struct PresenceTests {
    @Test func awayAfterTwoMinutesOrWhileThePhoneWatches() {
        #expect(Presence.isAtMac(idleSeconds: 5, phoneWatchingScreen: false))
        #expect(!Presence.isAtMac(idleSeconds: 5, phoneWatchingScreen: true))
        #expect(!Presence.isAtMac(idleSeconds: Presence.awayAfter, phoneWatchingScreen: false))
    }
}

@Suite struct ApprovalContextTests {
    @Test func editShowsOnlyTheChangeWithContext() {
        let old = "a\nb\nc\nd\ne\nf\n"
        let new = "a\nb\nc\nD\ne\nf\n"
        let lines = ApprovalContext.make(tool: "Edit", input: .object(["old_string": .string(old), "new_string": .string(new)]), cwd: "/r").diff
        #expect(lines == [.init(.context, "b"), .init(.context, "c"), .init(.removed, "d"), .init(.added, "D"),
                          .init(.context, "e"), .init(.context, "f")])
    }

    @Test func insertionHasNoRemovedLines() {
        let lines = ApprovalContext.compactDiff(old: "x", new: "x\ny")
        #expect(lines == [.init(.context, "x"), .init(.added, "y")])
    }

    @Test func writeShowsTheFileCapped() {
        let content = (1...60).map { "rivi \($0)" }.joined(separator: "\n")
        let ctx = ApprovalContext.make(tool: "Write", input: .object(["content": .string(content)]), cwd: nil)
        #expect(ctx.diff.count == ApprovalContext.maxLines)
        #expect(ctx.diffTruncated)
        #expect(ctx.diff.first == .init(.added, "rivi 1"))
    }

    @Test func multiEditSeparatesEdits() {
        let edits: JSONValue = .array([
            .object(["old_string": .string("a"), "new_string": .string("b")]),
            .object(["old_string": .string("c"), "new_string": .string("d")]),
        ])
        let lines = ApprovalContext.make(tool: "MultiEdit", input: .object(["edits": edits]), cwd: nil).diff
        #expect(lines.map(\.op.rawValue).joined() == "-+ -+")
    }

    @Test func hosts() {
        func bash(_ c: String) -> [String] { ApprovalContext.make(tool: "Bash", input: .object(["command": .string(c)]), cwd: nil).hosts }
        #expect(bash("curl -s https://api.example.com/v1/x | jq .") == ["api.example.com"])
        #expect(bash("git push git@github.com:me/repo.git && curl http://user:pw@Example.org:8080/") == ["example.org", "github.com"])
        #expect(bash("ssh deploy@server.local 'ls'") == ["server.local"])
        #expect(bash("npm test") == [])
        let fetch = ApprovalContext.make(tool: "WebFetch", input: .object(["url": .string("https://docs.swift.org/x")]), cwd: nil)
        #expect(fetch.hosts == ["docs.swift.org"])
    }

    @Test func bodyCarriesContext() throws {
        let ctx = ApprovalContext(cwd: "/Users/me/ihmi", diff: [.init(.removed, "a"), .init(.added, "b")], diffTruncated: false, hosts: ["x.com"])
        let item = PhonePending(id: UUID(), repo: "ihmi", kind: bash, context: ctx,
                                repoState: RepoState(branch: "main", commit: "0123456789abcdef"), createdAt: .now)
        let json = try #require(JSONValue.parse(PendingAPI.body(.init(items: [item], version: 1))))
        let first = try #require(json["pending"]?.array?.first)
        #expect(first["cwd"]?.string == "/Users/me/ihmi")
        #expect(first["diff"]?.array?[1]["op"]?.string == "+")
        #expect(first["diff_truncated"] == .bool(false))
        #expect(first["hosts"] == .array([.string("x.com")]))
        #expect(first["commit"]?.string == "0123456")
    }
}

@Suite struct RepoStateTests {
    private func repo() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "repostate-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir.appending(path: ".git/refs/heads"), withIntermediateDirectories: true)
        try "ref: refs/heads/main\n".write(to: dir.appending(path: ".git/HEAD"), atomically: true, encoding: .utf8)
        try "aaaa1111\n".write(to: dir.appending(path: ".git/refs/heads/main"), atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(at: dir.appending(path: "src"), withIntermediateDirectories: true)
        return dir
    }

    @Test func readsBranchAndCommit() throws {
        let dir = try repo()
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(RepoState.read(cwd: dir.appending(path: "src").path) == RepoState(branch: "main", commit: "aaaa1111"))
        #expect(RepoState.read(cwd: "/") == nil)
    }

    @Test func packedRefs() throws {
        let dir = try repo()
        defer { try? FileManager.default.removeItem(at: dir) }
        try "ref: refs/heads/feature\n".write(to: dir.appending(path: ".git/HEAD"), atomically: true, encoding: .utf8)
        try "# pack-refs with: peeled\nbbbb2222 refs/heads/feature\n".write(to: dir.appending(path: ".git/packed-refs"), atomically: true, encoding: .utf8)
        #expect(RepoState.read(cwd: dir.path) == RepoState(branch: "feature", commit: "bbbb2222"))
    }

    /// The suggested test: leave a question open, switch branches, and the
    /// old answer no longer counts.
    @Test func switchingBranchMakesTheQuestionStale() throws {
        let dir = try repo()
        defer { try? FileManager.default.removeItem(at: dir) }
        let item = PhonePending(id: UUID(), repo: "r", kind: bash, context: ApprovalContext(cwd: dir.path),
                                repoState: RepoState.read(cwd: dir.path), createdAt: .now)
        #expect(!item.isStale(now: RepoState.read(cwd: dir.path)))
        try "cccc3333\n".write(to: dir.appending(path: ".git/refs/heads/other"), atomically: true, encoding: .utf8)
        try "ref: refs/heads/other\n".write(to: dir.appending(path: ".git/HEAD"), atomically: true, encoding: .utf8)
        #expect(item.isStale(now: RepoState.read(cwd: dir.path)))
        // A new commit on the same branch counts too.
        try "ref: refs/heads/main\n".write(to: dir.appending(path: ".git/HEAD"), atomically: true, encoding: .utf8)
        #expect(!item.isStale(now: RepoState.read(cwd: dir.path)))
        try "dddd4444\n".write(to: dir.appending(path: ".git/refs/heads/main"), atomically: true, encoding: .utf8)
        #expect(item.isStale(now: RepoState.read(cwd: dir.path)))
        // Outside a repo nothing is bound.
        #expect(!PhonePending(id: UUID(), repo: "r", kind: bash, createdAt: .now).isStale(now: nil))
    }

    @Test func boardRemembersStaleIDs() {
        let board = PendingBoard()
        let id = UUID()
        #expect(!board.isStale(id))
        board.markStale([id])
        #expect(board.isStale(id))
    }

    @Test func storeReleasesOneRequest() {
        var store = SessionStore()
        _ = store.updateTerminals([TerminalSnapshot(id: "t1", tty: "ttys009")]) { _ in true }
        let env = HookEnvelope(tty: "ttys009", claudePID: nil, payload: .object([
            "hook_event_name": .string("PermissionRequest"), "session_id": .string("s"),
            "tool_name": .string("Bash"), "tool_input": .object(["command": .string("ls")]),
        ]))
        guard case .hold(let req) = store.apply(env).disposition else { Issue.record("expected hold"); return }
        #expect(store.release([UUID()]).isEmpty)
        #expect(store.release([req.id]) == [req.id])
        #expect(store.pending.isEmpty)
        #expect(store.sessions["ttys009"]?.status.isWaiting == true)
    }
}
