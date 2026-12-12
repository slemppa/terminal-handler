import Foundation
import Testing
@testable import THCore

@Suite struct SentenceSplitterTests {
    /// Feeds the text one character at a time, like the smallest deltas.
    private func split(_ text: String) -> [String] {
        var splitter = SentenceSplitter()
        var out = text.flatMap { splitter.append(String($0)) }
        if let rest = splitter.flush() { out.append(rest) }
        return out
    }

    @Test func sentencesComeOutWhenTheNextOneStarts() {
        var splitter = SentenceSplitter()
        #expect(splitter.append("Tuossa on ideaa.") == [])
        #expect(splitter.append(" ") == [])
        #expect(splitter.append("Kuka sitä käyttäisi? Ja") == ["Tuossa on ideaa.", "Kuka sitä käyttäisi?"])
        #expect(splitter.flush() == "Ja")
        #expect(splitter.flush() == nil)
    }

    @Test func finnishDatesAndAbbreviationsStayWhole() {
        #expect(split("Julkaisu on 13. joulukuuta kello 9. Sitten juhlitaan.") == ["Julkaisu on 13. joulukuuta kello 9.", "Sitten juhlitaan."])
        #expect(split("Kokeile vaikka esim. Rascalia ensin. Katso sitten.") == ["Kokeile vaikka esim. Rascalia ensin.", "Katso sitten."])
        #expect(split("Se maksaa 3.5 euroa. Halpaa.") == ["Se maksaa 3.5 euroa.", "Halpaa."])
    }

    @Test func shortOpenersJoinTheNextSentence() {
        #expect(split("Joo. Tuo voisi toimia. Entä hinta?") == ["Joo. Tuo voisi toimia.", "Entä hinta?"])
    }

    @Test func quotesAndNewlines() {
        #expect(split("Hän sanoi ”ei käy.” Mitä sitten?\n\nToinen kappale") == ["Hän sanoi ”ei käy.”", "Mitä sitten?", "Toinen kappale"])
    }
}

@Suite struct TranscriptAssemblerTests {
    @Test func revisionsReplaceAndRestartsAppend() {
        var t = TranscriptAssembler()
        t.partial("mietin että")
        t.partial("mietin että tehtäisiin uusi sovellus")
        t.partial("mietin, että tehtäisiin uusi sovellus")
        #expect(t.text == "mietin, että tehtäisiin uusi sovellus")
        t.partial("siis")
        t.partial("siis puhelimelle")
        #expect(t.text == "mietin, että tehtäisiin uusi sovellus siis puhelimelle")
    }

    @Test func commitKeepsEarlierPieces() {
        var t = TranscriptAssembler()
        t.partial("eka")
        t.commit()
        t.commit()
        t.partial("toka")
        t.partial("")
        #expect(t.text == "eka toka")
    }
}

@Suite struct TalkProtocolTests {
    @Test func claudeLines() {
        #expect(TalkStream.event(fromLine: Data(#"{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hei"}}}"#.utf8)) == .delta("Hei"))
        #expect(TalkStream.event(fromLine: Data(#"{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"hm"}}}"#.utf8)) == nil)
        #expect(TalkStream.event(fromLine: Data(#"{"type":"result","subtype":"error_during_execution","is_error":true}"#.utf8)) == .result(text: "", isError: true))
        #expect(TalkStream.event(fromLine: Data("roskaa".utf8)) == nil)
    }

    @Test func messagesAreSingleLines() {
        let data = TalkStream.userMessage("rivi\ntoinen")
        #expect(data.filter { $0 == 0x0A }.count == 1 && data.last == 0x0A)
        #expect(JSONValue.parse(data)?["message"]?["content"]?.array?.first?["text"]?.string == "rivi\ntoinen")
        #expect(JSONValue.parse(TalkStream.interrupt(id: "x"))?["request"]?["subtype"]?.string == "interrupt")
    }

    @Test func requestBody() {
        let id = UUID().uuidString
        let full = JSONValue.object(["text": .string(" Hei "), "talk": .string(id), "cut": .string("Ehkä."), "voice": .string("phone")]).encoded()
        let request = TalkRequest.parse(full)
        #expect(request == TalkRequest(text: "Hei", talk: id.lowercased(), cut: "Ehkä.", phoneVoice: true))
        #expect(request?.prompt.contains("Ehkä.") == true)
        #expect(request?.prompt.hasSuffix("Hei") == true)
        #expect(TalkRequest.parse(Data(#"{"text":"  "}"#.utf8)) == nil)
        #expect(TalkRequest.parse(Data(#"{"text":"a","talk":"--dangerously-skip-permissions"}"#.utf8))?.talk == nil)
    }

    @Test func eventsAreServerSentEvents() {
        let text = String(decoding: TalkEvent.sentence(text: "Hei", audio: Data([1, 2])).encoded(), as: UTF8.self)
        #expect(text.hasPrefix("data: {") && text.hasSuffix("}\n\n"))
        #expect(JSONValue.parse(Data(text.dropFirst(6).utf8))?["audio"]?.string == "AQI=")
        #expect(!String(decoding: TalkEvent.sentence(text: "Hei", audio: nil).encoded(), as: UTF8.self).contains("audio"))
    }

    @Test func routeNeedsTheKeyAndAllowsTheTailnet() {
        func post(_ key: String?) -> HTTPRequest {
            var headers = ["host": "mac.tail1.ts.net", "content-type": "application/json"]
            if let key { headers["authorization"] = "Bearer \(key)" }
            return HTTPRequest(method: "POST", path: "/jarvis/talk", headers: headers)
        }
        #expect(JarvisAPI.route(post(nil)) == .talk)
        #expect(JarvisAPI.check(post("k1"), route: .talk, apiKey: "k1") == nil)
        #expect(JarvisAPI.check(post(nil), route: .talk, apiKey: "k1") == .unauthorized)
        #expect(JarvisAPI.check(post("k1"), route: .talk, apiKey: nil) == .unauthorized)
    }

    @Test func outputDeliversInOrderThenTimesOutThenCloses() {
        let output = TalkOutput()
        output.send(.started(talk: "a"))
        output.send(.done)
        #expect(output.next(timeout: 1) == .event(.started(talk: "a")))
        #expect(output.next(timeout: 1) == .event(.done))
        #expect(output.next(timeout: 0.01) == .timeout)
        output.close()
        output.send(.done)
        #expect(output.next(timeout: 1) == .closed)
    }
}

@Suite struct TalkGoodbyeTests {
    @Test(arguments: ["Lopeta juttelu.", "lopeta", " Lopetetaan tähän! "])
    func endsTheConversation(_ text: String) { #expect(TalkGoodbye.matches(text)) }

    @Test(arguments: ["", "Pitäisikö meidän lopeta juttelu nappi poistaa", "lopetetaan se projekti"])
    func goesOn(_ text: String) { #expect(!TalkGoodbye.matches(text)) }
}
