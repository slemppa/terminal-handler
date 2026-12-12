import AVFoundation

/// Reads answers aloud with the best Finnish voice on the device.
/// Also compiled into the iPhone app (iOS/project.yml).
@MainActor
final class Speaker: NSObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?
    private var finished: CheckedContinuation<Void, Never>?
    /// The utterance `finished` waits for; a late callback of a stopped one is ignored.
    private var current: ObjectIdentifier?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    var isSpeaking: Bool { synthesizer.isSpeaking }

    /// One sentence of a conversation: its audio, or else the device's voice.
    /// The audio session stays active between sentences, until `endConversation()`.
    func say(_ text: String, audio: Data?) async {
        guard let audio, let player = try? AVAudioPlayer(data: audio) else {
            await speak(text, keepsSession: true)
            return
        }
        stop()
        Self.activate()
        player.delegate = self
        self.player = player
        await withCheckedContinuation { continuation in
            finished = continuation
            current = ObjectIdentifier(player)
            if !player.play() { resume() }
        }
    }

    func endConversation() {
        stop()
        Self.deactivate()
    }

    /// The Mac has no audio session to share.
    private static func activate() {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
    }

    private static func deactivate() {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    /// Returns when the text has been spoken or `stop()` is called.
    func speak(_ text: String, keepsSession: Bool = false) async {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        stop()
        Self.activate()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.05
        await withCheckedContinuation { continuation in
            finished = continuation
            current = ObjectIdentifier(utterance)
            synthesizer.speak(utterance)
        }
        if !keepsSession { Self.deactivate() }
    }

    func stop() {
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        player?.stop()
        player = nil
        resume()
    }

    private func resume(_ id: ObjectIdentifier? = nil) {
        if let id, id != current { return }
        finished?.resume()
        finished = nil
        current = nil
    }

    /// Premium, then enhanced, then any Finnish voice.
    static var voice: AVSpeechSynthesisVoice? {
        let finnish = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "fi-FI" }
        return finnish.max { $0.quality.rawValue < $1.quality.rawValue } ?? AVSpeechSynthesisVoice(language: "fi-FI")
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let id = ObjectIdentifier(player)
        Task { @MainActor in self.resume(id) }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        let id = ObjectIdentifier(player)
        Task { @MainActor in self.resume(id) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.resume(id) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.resume(id) }
    }
}
