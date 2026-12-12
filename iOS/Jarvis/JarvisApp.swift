import AppIntents
import SwiftUI
import UIKit

@main
struct JarvisApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var session = Session()
    @State private var pending = PendingWatcher()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        Mak8rBrand.registerFonts()
        // Navigation titles in Geist too.
        let appearance = UINavigationBar.appearance()
        if let font = UIFont(name: "Geist-SemiBold", size: 17) {
            appearance.titleTextAttributes = [.font: font]
        }
        if let font = UIFont(name: "Geist-SemiBold", size: 34) {
            appearance.largeTitleTextAttributes = [.font: font]
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView(session: session)
                .tint(Mak8rBrand.tint)
                .environment(pending)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        pending.start()
                        startIfAsked()
                    } else {
                        pending.stop()
                    }
                }
                .onAppear { pending.start() }
                .onReceive(NotificationCenter.default.publisher(for: .jarvisListen)) { _ in startIfAsked() }
                .onReceive(NotificationCenter.default.publisher(for: .jarvisScreen)) { _ in
                    session.showTalk = false
                    session.showScreen = true
                }
        }
    }

    /// Siri ("Hei Siri, Jarvis") opens the app and asks it to listen.
    private func startIfAsked() {
        if ListenRequest.takeTalk() {
            session.startTalk()
            return
        }
        guard ListenRequest.take() else { return }
        session.showTalk = false
        // The screen may stay open: it shows what Jarvis hears and does.
        session.start()
    }
}

extension Notification.Name {
    static let jarvisListen = Notification.Name("jarvisListen")
    static let jarvisScreen = Notification.Name("jarvisScreen")
}

enum ListenRequest {
    private static var pending = false
    private static var talk = false
    @MainActor static func postTalk() {
        talk = true
        NotificationCenter.default.post(name: .jarvisListen, object: nil)
    }
    @MainActor static func takeTalk() -> Bool {
        defer { talk = false }
        return talk
    }
    @MainActor static func post() {
        pending = true
        NotificationCenter.default.post(name: .jarvisListen, object: nil)
    }
    @MainActor static func take() -> Bool {
        defer { pending = false }
        return pending
    }
}

struct ListenIntent: AppIntent {
    static let title: LocalizedStringResource = "Puhu Jarvisille"
    static let description = IntentDescription("Avaa Jarvisin kuuntelemaan komentoa.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        ListenRequest.post()
        return .result()
    }
}

struct TalkIntent: AppIntent {
    static let title: LocalizedStringResource = "Juttele Clauden kanssa"
    static let description = IntentDescription("Avaa Jarvisin keskustelemaan: ajattele ääneen, ja Claude vastaa.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        ListenRequest.postTalk()
        return .result()
    }
}

struct ScreenIntent: AppIntent {
    static let title: LocalizedStringResource = "Näytä Macin ruutu"
    static let description = IntentDescription("Avaa Macin näytön Jarvisiin, ja voit ohjata sitä puhelimella.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        NotificationCenter.default.post(name: .jarvisScreen, object: nil)
        return .result()
    }
}

struct JarvisShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ListenIntent(),
                    phrases: ["\(.applicationName)", "Puhu \(.applicationName)lle", "Kysy \(.applicationName)lta"],
                    shortTitle: "Puhu Jarvisille",
                    systemImageName: "waveform")
        AppShortcut(intent: TalkIntent(),
                    phrases: ["\(.applicationName), jutellaan", "Jutellaan \(.applicationName)", "\(.applicationName), pallotellaan"],
                    shortTitle: "Juttele",
                    systemImageName: "bubble.left.and.bubble.right")
        AppShortcut(intent: ScreenIntent(),
                    phrases: ["\(.applicationName), näytä ruutu", "\(.applicationName), näytä Macin ruutu"],
                    shortTitle: "Macin ruutu",
                    systemImageName: "display")
    }
}
