import Foundation
import CoreGraphics

/// One answer from the Mac's `/jarvis/*` routes (see docs/jarvis-puhelin.md).
struct JobReply: Decodable, Equatable {
    var id: String
    var status: String
    var say: String?
    var reply: String?
    var step: String?
    var question: String?
    var options: [String]?
    var promptID: String?

    enum CodingKeys: String, CodingKey {
        case id, status, say, reply, step, question, options
        case promptID = "prompt_id"
    }

    var isWorking: Bool { status == "working" }
    var isPrompt: Bool { status == "prompt" }
}

enum RemoteError: LocalizedError {
    case notConfigured
    case http(Int, String)
    /// What the Mac said went wrong in a conversation.
    case talk(String)

    static func describe(_ error: Error) -> String {
        guard let error = error as? URLError else { return error.localizedDescription }
        switch error.code {
        case .cannotFindHost, .cannotConnectToHost, .notConnectedToInternet, .timedOut, .networkConnectionLost:
            return "Mac ei vastaa. Onko Tailscale päällä puhelimessa ja Macilla?"
        default:
            return error.localizedDescription
        }
    }

    var errorDescription: String? {
        switch self {
        case .notConfigured: "Aseta ensin osoite ja API-avain."
        case .talk(let message): message
        case .http(401, _): "API-avain ei kelpaa."
        case .http(409, let message): message
        case .http(let code, let message): "Mac vastasi virheellä \(code): \(message)"
        }
    }
}

/// One spoken turn (`TalkRequest` on the Mac).
struct TalkTurn: Encodable {
    var text: String
    var talk: String?
    var cut: String?
    var voice: String
}

struct RemoteClient {
    var baseURL: URL
    var apiKey: String

    func command(_ text: String) async throws -> JobReply {
        try await post("jarvis/command", ["text": text])
    }

    func status(_ id: String) async throws -> JobReply {
        try await post("jarvis/status", ["id": id])
    }

    func answer(job: String, prompt: String, choice: String) async throws -> JobReply {
        try await post("jarvis/answer", ["id": job, "prompt_id": prompt, "choice": choice])
    }

    // MARK: Conversation

    /// The answer as it is made. Cancelling the reading task closes the
    /// connection, and the Mac then interrupts Claude.
    func talk(_ turn: TalkTurn) -> AsyncThrowingStream<TalkEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task.detached {
                do {
                    let request = makeRequest("jarvis/talk", json: try JSONEncoder().encode(turn), timeout: 30)
                    let (bytes, response) = try await URLSession.shared.bytes(for: request)
                    let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                    guard code == 200 else { throw RemoteError.http(code, code == 404 ? "Päivitä Terminal Handler" : "") }
                    var finished = false
                    for try await line in bytes.lines where line.hasPrefix("data:") {
                        guard let event = try Self.talkEvent(line) else { continue }
                        continuation.yield(event)
                        if case .done = event { finished = true; break }
                    }
                    guard finished else { throw URLError(.networkConnectionLost) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func talkEvent(_ line: String) throws -> TalkEvent? {
        struct Wire: Decodable { var type: String; var talk: String?; var text: String?; var audio: Data? }
        let wire = try JSONDecoder().decode(Wire.self, from: Data(line.dropFirst(5).utf8))
        switch wire.type {
        case "started": return wire.talk.map { .started($0) }
        case "sentence": return .sentence(TalkSentence(text: wire.text ?? "", audio: wire.audio))
        case "notice": return wire.text.map { .notice($0) }
        case "failed": throw RemoteError.talk(wire.text ?? "Claude ei vastannut.")
        case "done": return .done
        default: return nil
        }
    }

    // MARK: Every Claude session's questions

    /// Waits on the Mac until the list differs from `after` (or 25 s).
    func pending(after version: Int?) async throws -> PendingList {
        var body: [String: Any] = [:]
        if let version { body["after"] = version }
        let (data, _) = try await send("jarvis/pending", json: try JSONSerialization.data(withJSONObject: body), timeout: 60)
        return try JSONDecoder().decode(PendingList.self, from: data)
    }

    /// `{"id", "choice"}` or `{"id", "answers"}`; 404 when already answered.
    func answerPending(_ body: [String: Any]) async throws {
        _ = try await send("jarvis/pending/answer", json: try JSONSerialization.data(withJSONObject: body), timeout: 15)
    }

    // MARK: Screen

    /// One JPEG of the Mac's main display. Off until sharing is turned on
    /// on the Mac (403).
    func screenFrame(maxSide: Int, quality: Double) async throws -> ScreenFrame {
        let body = try JSONSerialization.data(withJSONObject: ["max_side": maxSide, "quality": quality])
        let (data, response) = try await send("jarvis/screen/frame", json: body, timeout: 10)
        func header(_ name: String) -> Double { Double(response.value(forHTTPHeaderField: name) ?? "") ?? 0 }
        return ScreenFrame(jpeg: data, screenSize: CGSize(width: header("X-Screen-Width"), height: header("X-Screen-Height")))
    }

    /// `body` is one of the shapes in `ScreenAPI` on the Mac, already JSON.
    func screenInput(_ body: Data) async throws {
        _ = try await send("jarvis/screen/input", json: body, timeout: 15)
    }

    // MARK: HTTP

    private func post(_ path: String, _ body: [String: String]) async throws -> JobReply {
        // The Mac waits up to 25 s per request.
        let (data, _) = try await send(path, json: try JSONEncoder().encode(body), timeout: 60)
        return try JSONDecoder().decode(JobReply.self, from: data)
    }

    private func makeRequest(_ path: String, json: Data, timeout: TimeInterval) -> URLRequest {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = json
        return request
    }

    private func send(_ path: String, json: Data, timeout: TimeInterval) async throws -> (Data, HTTPURLResponse) {
        let request = makeRequest(path, json: json, timeout: timeout)
        let (data, response) = try await URLSession.shared.data(for: request)
        let http = response as? HTTPURLResponse
        let code = http?.statusCode ?? 0
        guard code == 200, let http else {
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])
                .flatMap { ($0["error"] as? [String: Any])?["message"] as? String } ?? ""
            throw RemoteError.http(code, message)
        }
        return (data, http)
    }
}

struct ScreenFrame {
    var jpeg: Data
    /// The Mac's display in points.
    var screenSize: CGSize
}
