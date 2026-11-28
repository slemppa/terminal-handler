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
