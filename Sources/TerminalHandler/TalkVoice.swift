import AppKit
import AVFoundation
import Security
import THCore

/// Claude's voice in a conversation: ElevenLabs, one sentence at a time.
/// The key is in the Mac's Keychain and never leaves for the phone.
nonisolated enum TalkVoice {
    struct Voice: Sendable, Hashable {
        var id: String
        var name: String
    }

    /// Finnish voices from the ElevenLabs library.
    static let voices = [
        Voice(id: "RiWFFlzYFZuu4lPMig3i", name: "Soili"),
        Voice(id: "uBwJeWtV6tQa8ixtM7ZQ", name: "Petteri"),
        Voice(id: "3ubwqE3ki2fsQffhmJC3", name: "Kyösti"),
        Voice(id: "j9TYNTeQUrgjYiIG6Fpo", name: "Henri"),
        Voice(id: "v5DK1lMnDuHGxVoZ6wn9", name: "Matti"),
    ]

    /// `defaults write fi.slemppa.TerminalHandler jarvisVoiceID <id>` takes any voice.
    static var voiceID: String {
        get { UserDefaults.standard.string(forKey: "jarvisVoiceID") ?? voices[0].id }
        set { UserDefaults.standard.set(newValue, forKey: "jarvisVoiceID") }
    }

    static var model: String {
        UserDefaults.standard.string(forKey: "jarvisVoiceModel") ?? "eleven_flash_v2_5"
    }

    struct Failure: LocalizedError {
        var message: String
        var errorDescription: String? { message }
    }

    /// MP3 of `text`. `previous` keeps the intonation going between sentences.
    static func synthesize(_ text: String, previous: String, key: String) async throws -> Data {
        var url = URLComponents(string: "https://api.elevenlabs.io/v1/text-to-speech")!
        url.path += "/" + voiceID
        url.queryItems = [URLQueryItem(name: "output_format", value: "mp3_44100_64")]
        guard let url = url.url else { throw Failure(message: "ElevenLabsin ääni ei kelpaa.") }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.httpMethod = "POST"
        request.setValue(key, forHTTPHeaderField: "xi-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: JSONValue] = ["text": .string(text), "model_id": .string(model), "language_code": .string("fi")]
        if !previous.isEmpty { body["previous_text"] = .string(String(previous.suffix(500))) }
        request.httpBody = JSONValue.object(body).encoded()
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200, !data.isEmpty else {
            let detail = JSONValue.parse(data)?["detail"]
            let reason = detail?["message"]?.string ?? detail?.string ?? ""
            throw Failure(message: "ElevenLabs vastasi virheellä \(status). \(reason)")
        }
        return data
    }

    // MARK: Key

    private static var keyQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "fi.slemppa.TerminalHandler.elevenlabs",
         kSecAttrAccount as String: "apiKey"]
    }

    static var key: String? {
        var query = keyQuery
        query[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        let key = String(decoding: data, as: UTF8.self)
        return key.isEmpty ? nil : key
    }

    static func save(key: String) -> Bool {
        SecItemDelete(keyQuery as CFDictionary)
        var add = keyQuery
        add[kSecValueData as String] = Data(key.utf8)
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    static func removeKey() { SecItemDelete(keyQuery as CFDictionary) }

    // MARK: Menu

    @MainActor private static var player: AVAudioPlayer?

    /// Saves the key only once it has spoken: a wrong one would otherwise
    /// show up first in the middle of a conversation.
    @MainActor static func pasteKey() {
        let key = (NSPasteboard.general.string(forType: .string) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard (20...200).contains(key.count), key.allSatisfy({ $0.isASCII && !$0.isWhitespace }) else {
            alert("Leikepöydällä ei ole API-avainta", "Kopioi avain ElevenLabsin sivulta (Developers → API Keys) ja valitse tämä uudelleen.")
            return
        }
        trySpeaking(key: key) {
            if !save(key: key) { alert("Avain ei tallentunut avainnippuun", "") }
        }
    }

    @MainActor static func choose(_ id: String) {
        voiceID = id
        if let key { trySpeaking(key: key) {} }
    }

    @MainActor private static func trySpeaking(key: String, onSuccess: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            do {
                let audio = try await synthesize("Moi! Tällä äänellä jutellaan.", previous: "", key: key)
                onSuccess()
                player = try? AVAudioPlayer(data: audio)
                player?.play()
            } catch {
                alert("ElevenLabs ei toimi", error.localizedDescription)
            }
        }
    }

    @MainActor private static func alert(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        NSApp.activate()
        alert.runModal()
    }
}
