import AVFoundation
import Speech
#if canImport(THCore)
import THCore
#endif

/// Finnish dictation that stops by itself after a short silence.
/// Also compiled into the iPhone app (iOS/project.yml).
@MainActor
final class Listener {
    var onPartial: ((String) -> Void)?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "fi-FI"))
    /// A new engine for every listen: the input format changes after speech
    /// playback or when headphones connect, and a stale one crashes installTap.
    private var engine: AVAudioEngine?
    private var observer: (any NSObjectProtocol)?
    /// The tap feeds whatever request is inside, so a long turn can change it.
    private let request = RequestBox()
    private var task: SFSpeechRecognitionTask?
    private var silenceTimer: Timer?
    private var transcript = TranscriptAssembler()
    private var text: String { transcript.text }
    private var pause = Listener.silence
    private var continuous = false
    /// Callbacks of an earlier recognition task are ignored.
    private var generation = 0
    /// Recognizer failures in a row without any text.
    private var failures = 0
    private var continuation: CheckedContinuation<String, Error>?

    /// How long a pause ends the command.
    nonisolated static let silence: TimeInterval = 1.6

    enum Failure: LocalizedError {
        case denied, unavailable, noMicrophone
        var errorDescription: String? {
            switch self {
            case .denied: "Salli mikrofoni ja puheentunnistus asetuksista."
            case .unavailable: "Suomen puheentunnistus ei ole käytettävissä."
            case .noMicrophone: "Mikrofoni ei ole käytettävissä. Yritä uudelleen."
            }
        }
    }

    /// The answers arrive on a background queue, so nothing here may belong to the main actor.
    nonisolated static func requestAccess() async -> Bool {
        let speech = await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) }
        }
        let mic = await AVAudioApplication.requestRecordPermission()
        return speech && mic
    }

    /// Listens until a pause, `finish()` or `cancel()`. Returns the text heard.
    /// `patience` is how long to wait for the first word. `continuous` keeps
    /// going when the recognizer ends by itself, as it does after a minute.
    func listen(pause: TimeInterval = Listener.silence, patience: TimeInterval = 6, continuous: Bool = false) async throws -> String {
        guard await Self.requestAccess() else { throw Failure.denied }
        guard let recognizer, recognizer.isAvailable else { throw Failure.unavailable }
        try Task.checkCancellation()
        stopAudio()
        transcript = TranscriptAssembler()
        self.pause = pause
        self.continuous = continuous
        failures = 0

        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetoothHFP])
        try session.setActive(true, options: .notifyOthersOnDeactivation)
        #endif

        do {
            try startEngine()
        } catch {
            stopAudio()
            throw error
        }

        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            recognize(with: recognizer)
            armSilenceTimer(patience)
        }
    }

    /// Ends listening now and returns what was heard.
    func finish() { complete(.success(text)) }

    func cancel() { complete(.failure(CancellationError())) }

    // MARK: Private

    private func startEngine() throws {
        let engine = AVAudioEngine()
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw Failure.noMicrophone }
        Self.installTap(on: engine.inputNode, format: format, request: request)
        self.engine = engine
        engine.prepare()
        try engine.start()
        // Headphones that connect, or switch on their microphone, stop the engine.
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil,
            using: Self.onChange { [weak self] in self?.inputChanged() })
    }

    private func stopEngine() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        if let engine {
            if engine.isRunning { engine.stop() }
            engine.inputNode.removeTap(onBus: 0)
        }
        engine = nil
    }

    /// Goes on with the new microphone, keeping what was heard so far.
    private func inputChanged() {
        guard continuation != nil, let engine, !engine.isRunning, let recognizer else { return }
        stopEngine()
        transcript.commit()
        task?.cancel()
        do {
            try startEngine()
            recognize(with: recognizer)
        } catch {
            complete(text.isEmpty ? .failure(Failure.noMicrophone) : .success(text))
        }
    }

    private func recognize(with recognizer: SFSpeechRecognizer) {
        generation += 1
        let generation = generation
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        self.request.replace(with: request)
        task = recognizer.recognitionTask(with: request, resultHandler: Self.handler { [weak self] text, isFinal, error in
            guard let self, self.generation == generation else { return }
            self.received(text: text, isFinal: isFinal, error: error)
        })
    }

    /// The recognizer ended but the speaker has not: keep the text so far and
    /// start a new piece. The silence timer still decides when the turn ends.
    private func resumeRecognition() {
        transcript.commit()
        failures += 1
        guard failures <= 10, let recognizer, recognizer.isAvailable else {
            complete(text.isEmpty ? .failure(Failure.unavailable) : .success(text))
            return
        }
        generation += 1
        let generation = generation
        task = nil
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard let self, self.generation == generation, self.continuation != nil else { return }
            self.recognize(with: recognizer)
        }
    }

    private func received(text: String?, isFinal: Bool, error: Error?) {
        if let text, !text.isEmpty {
            let before = self.text
            transcript.partial(text)
            failures = 0
            // A final result repeats what was already heard; only new words restart the wait.
            if self.text != before {
                onPartial?(self.text)
                armSilenceTimer(pause)
            }
        }
        if continuous {
            if isFinal || error != nil { resumeRecognition() }
            return
        }
        if isFinal { complete(.success(self.text)) }
        else if error != nil, continuation != nil { complete(.success(self.text)) }
    }

    private func armSilenceTimer(_ delay: TimeInterval) {
        silenceTimer?.invalidate()
        silenceTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.finish() }
        }
    }

    private func complete(_ result: Result<String, Error>) {
        guard let continuation else { return }
        self.continuation = nil
        stopAudio()
        continuation.resume(with: result.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) })
    }

    private func stopAudio() {
        silenceTimer?.invalidate()
        silenceTimer = nil
        stopEngine()
        generation += 1
        request.replace(with: nil)
        task?.cancel()
        task = nil
    }

    /// Audio and recognition callbacks run off the main thread.
    nonisolated private static func installTap(on node: AVAudioInputNode, format: AVAudioFormat, request: RequestBox) {
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
    }

    nonisolated private static func onChange(_ deliver: @escaping @MainActor () -> Void) -> @Sendable (Notification) -> Void {
        { _ in Task { @MainActor in deliver() } }
    }

    nonisolated private static func handler(_ deliver: @escaping @MainActor (String?, Bool, Error?) -> Void)
        -> @Sendable (SFSpeechRecognitionResult?, Error?) -> Void {
        { result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            Task { @MainActor in deliver(text, isFinal, error) }
        }
    }
}

/// The recognition request the microphone feeds, swapped from the main
/// thread while the audio thread appends to it.
nonisolated private final class RequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.withLock { request?.append(buffer) }
    }

    func replace(with new: SFSpeechAudioBufferRecognitionRequest?) {
        let old = lock.withLock {
            defer { request = new }
            return request
        }
        old?.endAudio()
    }
}
