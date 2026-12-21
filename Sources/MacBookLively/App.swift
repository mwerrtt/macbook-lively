import LivelyCore
import SwiftUI

@main struct MacBookLivelyApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @ObservedObject private var model = AppModel.shared

    var body: some Scene {
        Window("MacBook Lively", id: "main") {
            MainView()
                .environmentObject(model)
                .frame(minWidth: 860, minHeight: 600)
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 1120, height: 760)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(L("Add Video…", "Video Ekle…")) { model.chooseFiles() }.keyboardShortcut("o")
            }
        }

        MenuBarExtra {
            MenuContent().environmentObject(model)
        } label: {
            Image(systemName: model.userPaused ? "pause.rectangle" : "play.rectangle.on.rectangle")
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor func applicationDidFinishLaunching(_ notification: Notification) {
        AppModel.shared.start()
        // The Dock icon is only useful while a window is open.
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
            MainActor.assumeIsolated {
                guard let window = note.object as? NSWindow, window.identifier?.rawValue.contains("main") == true else { return }
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

private struct MenuContent: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if let current = model.current { Text(current.title) }
        Button(model.userPaused ? L("Resume", "Devam Et") : L("Pause", "Duraklat")) { model.userPaused.toggle() }
        Button(L("Next Wallpaper", "Sonraki Duvar Kağıdı")) { model.next() }
        Divider()
        Button(L("Open MacBook Lively", "MacBook Lively'yi Aç")) {
            NSApp.setActivationPolicy(.regular)
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button(L("Quit", "Çık")) { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
