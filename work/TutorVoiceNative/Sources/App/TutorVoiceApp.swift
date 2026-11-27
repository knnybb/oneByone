import SwiftUI
import AppKit
#if canImport(TutorVoiceKit)
import TutorVoiceKit
#endif

@main
struct TutorVoiceApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup("同桌老师") {
            ContentView()
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1360, height: 840)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .aqua)
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        BreezeServer.shared.ensureRunning()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        BreezeServer.shared.ensureRunning()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        MusicSynthPlayer.shared.stopMetronome()
        BreezeServer.shared.stop()
        TutorBackendServer.shared.stop()
    }
}
