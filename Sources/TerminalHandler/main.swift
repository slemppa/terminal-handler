import AppKit
import Mak8rBrand
import THCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = AppModel()
    private var island: IslandController?
    private var server: HookServer?
    private var jarvisServer: JarvisServer?
    /// The phone's conversation; the Mac's own is `model.talk`.
    private let talk = TalkController(reader: "Puhelin")

    func applicationDidFinishLaunching(_ notification: Notification) {
        Mak8rBrand.registerFonts()
        let island = IslandController(model: model)
        self.island = island
        model.onQuestionArrived = { island.questionArrived() }

        let model = model
        let server = HookServer { envelope, connection in
            model.handle(envelope, connection: connection)
        }
        server.start()
        self.server = server

        let jarvis = model.jarvis
        let talk = talk
        let jarvisServer = JarvisServer(
            port: JarvisSettings.port,
            apiKey: { JarvisSettings.requiredKey },
            remoteKey: { JarvisSettings.remoteKey },
            remoteHosts: { JarvisSettings.remoteHosts },
            screenEnabled: { JarvisSettings.screenEnabled },
            onScreenFrame: { model.screenShare.seen() },
            jobs: jarvis.remoteJobs,
            onTranscript: { transcript in jarvis.submit(transcript) },
            onRemoteCommand: { text, job in jarvis.submit(text, job: job) },
            onRemoteAnswer: { promptID, choice in model.remoteAnswer(promptID: promptID, choice: choice) },
            onTalk: { request, output in talk.submit(request, output: output) },
            onTalkDisconnected: { output in talk.disconnected(output) },
            board: model.phoneBoard,
            onPendingAnswer: { id, answer in model.phoneAnswer(id, with: answer) },
            onPendingStale: { id in model.expireMovedRepos(force: [id]) })
        JarvisSettings.listening = jarvisServer.start()
        self.jarvisServer = jarvisServer

        model.startPolling()
        Notifier.requestAuthorization()
        HookSetup.offerInstall()
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.releaseEverything()
        model.jarvis.cancel()
        talk.stop()
        model.talk.shutdown()
        server?.stop()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
