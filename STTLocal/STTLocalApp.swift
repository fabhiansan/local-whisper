import SwiftUI
import AVFoundation

@main
struct STTLocalApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var appState = AppState()

    var body: some Scene {
        MenuBarExtra {
            if appState.needsModelSetup {
                ModelPickerView()
                    .environmentObject(appState)
            } else {
                MenuBarView()
                    .environmentObject(appState)
            }
        } label: {
            Image(systemName: appState.statusIcon)
        }

        Settings {
            SettingsView()
                .environmentObject(appState)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Hide dock icon (LSUIElement equivalent)
        NSApp.setActivationPolicy(.accessory)

        // Request microphone permission
        AVCaptureDevice.requestAccess(for: .audio) { _ in }
    }
}
