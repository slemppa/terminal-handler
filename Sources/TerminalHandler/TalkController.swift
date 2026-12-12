import Foundation
import OSLog
import Synchronization
import THCore

/// A spoken conversation ("Juttele"), from the phone or on the Mac: one lightweight
/// Claude process is kept running, so an answer starts in about a second.
///
/// It has no tools, hooks or MCP servers: it can think along but not touch
/// the Mac. Commands still go through `JarvisController`.
final class TalkController {
    private static let log = Logger(subsystem: "fi.slemppa.TerminalHandler", category: "talk")
    /// The process is closed after this long without a turn; `--resume` brings it back.
    private static let idleLimit: TimeInterval = 15 * 60

    private static let systemPrompt = """
    Olet Samin ideointikumppani. Juttelette ääneen: Samin puhe tulee sinulle saneltuna, ja jokainen vastauksesi luetaan hänelle ääneen.

    Näin juttelet:
    - Puhu suomea, rennosti ja puhekielisesti, kuin fiksu kaveri kahvipöydässä. Yleensä 1–4 lausetta. Pidempään vain, jos Sami pyytää.
    - Aloita lyhyellä lauseella, jotta vastaus alkaa heti.
    - Pallottele oikeasti: tartu kiinnostavimpaan kohtaan, vie ajatusta eteenpäin, sano suoraan jos jokin ei vakuuta, ja perustele. Älä kehu tyhjästä äläkä toista sitä, mitä Sami juuri sanoi.
    - Kysy korkeintaan yksi kysymys kerrallaan, ja vain kun se vie eteenpäin. Välillä pelkkä mielipide on parempi kuin kysymys.
    - Sanelu kuulee joskus väärin. Tulkitse järkevästi, ja kysy vain jos merkitys jää epäselväksi.
    - Jos Sami vasta miettii ääneen eikä ajatus ole valmis, vastaa hyvin lyhyesti ja anna hänen jatkaa.

    Vastauksesi on puhetta: ei markdownia, luetteloita, otsikoita, emojeja, koodia eikä osoitteita. Kirjoita numerot ja lyhenteet niin kuin ne lausutaan.

    Sinulla ei ole tässä työkaluja: et voi hakea tietoa, avata mitään etkä tallentaa. Jos Sami pyytää tekemään jotain koneella, sano että se onnistuu Jarvisin komennolla. Keskustelu tallentuu itsestään Jarviksen lokiin. Jos et tiedä jotain varmasti, sano se.
    """

    private final class Turn {
        let request: TalkRequest
        let output: TalkOutput
        let sentences: AsyncStream<String>.Continuation
        var splitter = SentenceSplitter()
        var reply = ""
        var interrupted = false
        var retried = false

        init(request: TalkRequest, output: TalkOutput, sentences: AsyncStream<String>.Continuation) {
            self.request = request
            self.output = output
            self.sentences = sentences
        }
    }

    /// Who reads the answer when ElevenLabs does not: "Puhelin" or "Mac".
    private let reader: String
    private var process: TalkProcess?
    private var talkID: String?
    private var turn: Turn?
    /// Arrived while the previous turn was still being interrupted.
    private var waiting: (request: TalkRequest, output: TalkOutput)?
    private var idleTimer: Timer?

    init(reader: String) { self.reader = reader }

    // MARK: Turns

    func submit(_ request: TalkRequest, output: TalkOutput) {
        guard let turn else {
            start(request, output: output)
            return
        }
        waiting?.output.close()
        waiting = (request, output)
        interrupt(turn)
    }

    /// The phone hung up: it stopped the answer or ended the conversation.
    func disconnected(_ output: TalkOutput) {
        output.close()
        if waiting?.output === output { waiting = nil }
        if let turn, turn.output === output { interrupt(turn) }
    }

    func stop() {
        idleTimer?.invalidate()
        waiting?.output.close()
        waiting = nil
        turn?.output.close()
        turn?.sentences.finish()
        turn = nil
        process?.close()
        process = nil
    }

    private func interrupt(_ turn: Turn) {
        guard !turn.interrupted else { return }
        turn.interrupted = true
        turn.output.close()
        turn.sentences.finish()
        process?.send(TalkStream.interrupt(id: UUID().uuidString))
        // Claude normally ends the turn at once; a stuck one is replaced.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, self.turn === turn else { return }
            self.process?.close()
            self.process = nil
            self.ended(turn)
        }
    }

    private func start(_ request: TalkRequest, output: TalkOutput) {
        idleTimer?.invalidate()
        let (stream, continuation) = AsyncStream<String>.makeStream()
        let turn = Turn(request: request, output: output, sentences: continuation)
        self.turn = turn
        let known = process != nil && request.talk != nil && request.talk == talkID
        if !known, !launch(talk: request.talk) { return }
        output.send(.started(talk: talkID ?? ""))
        speak(stream, to: output, phoneVoice: request.phoneVoice)
        process?.send(TalkStream.userMessage(request.prompt))
    }

    /// Starts Claude: a new conversation, or `talk` resumed.
    private func launch(talk: String?) -> Bool {
        process?.close()
        process = nil
        guard let claude = JarvisController.claudeExecutable() else {
            fail("Claude Codea ei löytynyt Macilta.")
            return false
        }
        let id = talk ?? UUID().uuidString.lowercased()
        talkID = id
        let model = UserDefaults.standard.string(forKey: "jarvisTalkModel") ?? "sonnet"
        let arguments = ["-p", "--model", model, "--setting-sources", "", "--strict-mcp-config", "--tools", "",
                         "--system-prompt", Self.systemPrompt,
                         "--input-format", "stream-json", "--output-format", "stream-json",
                         "--verbose", "--include-partial-messages"]
            + (talk == nil ? ["--session-id", id] : ["--resume", id])
        let process = TalkProcess(executable: claude, directory: JarvisController.jarvisDirectory(), arguments: arguments)
        process.onEvent = { [weak self, weak process] event in
            guard let self, let process, self.process === process else { return }
            self.handle(event)
        }
        process.onExit = { [weak self, weak process] stderr in
            guard let self, let process, self.process === process else { return }
            self.exited(stderr)
        }
        guard process.launch() else {
            fail("Clauden käynnistys epäonnistui.")
            return false
        }
        self.process = process
        Self.log.info("talk started, resumed=\(talk != nil)")
        return true
    }

    private func handle(_ event: TalkStream.Event) {
        guard let turn else { return }
        switch event {
        case .delta(let text):
            guard !turn.interrupted else { return }
            turn.reply += text
            turn.splitter.append(text).forEach { turn.sentences.yield($0) }
        case .result(let text, let isError):
            if isError, !turn.interrupted, turn.reply.isEmpty {
                // A resume of an unknown conversation also ends here or in `exited`.
                if retryFresh(turn) { return }
                Self.log.error("talk result: \(text, privacy: .public)")
                fail(text.isEmpty ? "Claude ei vastannut." : "Claude ei vastannut: \(text)")
                return
            }
            if !turn.interrupted, let rest = turn.splitter.flush() { turn.sentences.yield(rest) }
            turn.sentences.finish()
            ended(turn)
        }
    }

    private func exited(_ stderr: String) {
        process = nil
        guard let turn else { return }
        if turn.interrupted { return ended(turn) }
        if turn.reply.isEmpty, retryFresh(turn) { return }
        Self.log.error("talk exited: \(stderr, privacy: .public)")
        fail("Claude lopetti kesken. Yritä uudelleen.")
    }

    /// The conversation could not be resumed: answer in a new one instead.
    private func retryFresh(_ turn: Turn) -> Bool {
        guard turn.request.talk != nil, !turn.retried else { return false }
        turn.retried = true
        guard launch(talk: nil) else { return true }
        turn.output.send(.started(talk: talkID ?? ""))
        turn.output.send(.notice("Aiempaa keskustelua ei löytynyt, joten aloitin uuden."))
        process?.send(TalkStream.userMessage(turn.request.prompt))
        return true
    }

    private func fail(_ message: String) {
        guard let turn else { return }
        turn.output.send(.failed(message))
        turn.sentences.finish()
        ended(turn)
    }

    private func ended(_ turn: Turn) {
        guard self.turn === turn else { return }
        self.turn = nil
        record(turn)
        if let next = waiting {
            waiting = nil
            start(next.request, output: next.output)
            return
        }
        idleTimer?.invalidate()
        idleTimer = Timer.scheduledTimer(withTimeInterval: Self.idleLimit, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.turn == nil else { return }
                self.process?.close()
                self.process = nil
            }
        }
    }

    // MARK: Speech

    /// Sends each sentence with its audio, in order. After one failure the
    /// rest of the answer goes out without audio and the phone reads it.
    private func speak(_ sentences: AsyncStream<String>, to output: TalkOutput, phoneVoice: Bool) {
        Task {
            var key = phoneVoice ? nil : TalkVoice.key
            if key == nil, !phoneVoice { output.send(.notice("ElevenLabs-avain puuttuu Macilta. \(reader) lukee vastauksen.")) }
            var previous = ""
            for await sentence in sentences {
                if output.isClosed { return }
                let text = SpeechText.clean(sentence)
                guard !text.isEmpty else { continue }
                var audio: Data?
                if let current = key {
                    do {
                        audio = try await TalkVoice.synthesize(text, previous: previous, key: current)
                    } catch {
                        Self.log.error("voice: \(error.localizedDescription, privacy: .public)")
                        key = nil
                        output.send(.notice(error.localizedDescription))
                    }
                }
                output.send(.sentence(text: text, audio: audio))
                previous += " " + text
            }
            output.send(.done)
        }
    }

    private func record(_ turn: Turn) {
        guard !turn.reply.isEmpty || !turn.interrupted else { return }
        let log = ConversationLog(directory: JarvisController.jarvisDirectory().appending(path: "loki", directoryHint: .isDirectory))
        do {
            try log.append(command: turn.request.text, reply: turn.reply + (turn.interrupted ? " (keskeytetty)" : ""), source: .talk)
        } catch {
            Self.log.error("conversation log: \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// `claude -p` reading messages from stdin until it is closed.
nonisolated final class TalkProcess: @unchecked Sendable {
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private let errors = Pipe()
    private let buffers = TurnBuffers()
    private let writer = DispatchQueue(label: "fi.slemppa.TerminalHandler.talk-stdin")
    /// Set before `launch()`, called on the main actor.
    @MainActor var onEvent: ((TalkStream.Event) -> Void)?
    @MainActor var onExit: ((String) -> Void)?

    init(executable: URL, directory: URL, arguments: [String]) {
        process.executableURL = executable
        process.currentDirectoryURL = directory
        process.arguments = arguments
        process.environment = ClaudeTurn.environment()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        // Writing to a process that died must not kill the app.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
    }

    func launch() -> Bool {
        let buffers = buffers
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                // Everything Claude said has been read: now the exit may be told.
                Task { @MainActor in
                    let stderr = buffers.lock.withLock { String(decoding: $0.stderr, as: UTF8.self) }
                    self?.onExit?(stderr)
                }
                return
            }
            let events = buffers.lock.withLock { $0.lines.append(data) }.compactMap(TalkStream.event(fromLine:))
            guard !events.isEmpty else { return }
            Task { @MainActor in events.forEach { self?.onEvent?($0) } }
        }
        errors.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { handle.readabilityHandler = nil; return }
            buffers.lock.withLock { $0.stderr = ($0.stderr + data).suffix(8 << 10) }
        }
        do {
            try process.run()
            return true
        } catch {
            output.fileHandleForReading.readabilityHandler = nil
            errors.fileHandleForReading.readabilityHandler = nil
            return false
        }
    }

    func send(_ line: Data) {
        let handle = input.fileHandleForWriting
        writer.async { try? handle.write(contentsOf: line) }
    }

    /// End of input ends Claude; one that does not listen is terminated.
    func close() {
        let handle = input.fileHandleForWriting
        writer.async { try? handle.close() }
        let process = process
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) {
            if process.isRunning { process.terminate() }
        }
    }
}
