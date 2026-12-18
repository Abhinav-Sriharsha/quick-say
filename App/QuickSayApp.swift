import AppIntents
import SwiftUI
import UIKit
import UserNotifications

@main
struct QuickSayApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = Store.shared
    @StateObject private var voice = VoiceController.shared
    @StateObject private var router = Router.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        IslandActions.talk = { await VoiceController.shared.startFromIsland() }
        IslandActions.finish = { await VoiceController.shared.finish() }
        IslandActions.undo = { await VoiceController.shared.undo() }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(voice)
                .environmentObject(router)
                .preferredColorScheme(.dark)
                .onOpenURL { url in
                    if url.host() == "talk" {
                        router.wantsTalk = true
                        router.fromIsland = true
                    }
                    if url.host() == "today" { router.tab = .today }
                    talkIfReady()
                }
                .onChange(of: scenePhase, initial: true) { _, now in
                    guard now == .active, store.settings.onboarded else { return }
                    IslandController.shared.start()
                    voice.prepare()
                    talkIfReady()
                }
                .onChange(of: router.wantsTalk) { talkIfReady() }
        }
    }

    /// The microphone can only be switched on once the app is fully in front.
    private func talkIfReady() {
        guard router.wantsTalk, scenePhase == .active, store.settings.onboarded else { return }
        router.wantsTalk = false
        let jumpBack = router.fromIsland && store.settings.jumpBack
        router.fromIsland = false
        voice.startFromApp(jumpBack: jumpBack)
    }
}

@MainActor
final class Router: ObservableObject {
    static let shared = Router()
    enum Tab { case today, money, settings }
    @Published var tab: Tab = .today
    @Published var wantsTalk = false
    /// The app was opened by tapping the island, so it can hand straight back to the Home Screen.
    var fromIsland = false
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    // Show reminders even while the app is open.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}

/// Shows up in Shortcuts, Siri and the Action button list as "Start talking".
struct StartTalkingIntent: AppIntent {
    static var title: LocalizedStringResource = "Start talking"
    static var description = IntentDescription("Opens QuickSay and starts listening.")
    static var openAppWhenRun: Bool = true

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        Router.shared.wantsTalk = true
        return .result()
    }
}

struct QuickSayShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartTalkingIntent(),
                    phrases: ["Start talking in \(.applicationName)", "Log something in \(.applicationName)"],
                    shortTitle: "Start talking",
                    systemImageName: "mic.fill")
        AppShortcut(intent: TalkIntent(),
                    phrases: ["Listen with \(.applicationName)", "Talk to \(.applicationName)"],
                    shortTitle: "Listen in the island",
                    systemImageName: "waveform")
    }
}
