import SwiftUI
import AVFoundation

@main
struct STTLocalApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var appState = AppState()
    @Environment(\.openWindow) private var openWindow
    @State private var hasHandledInitialSetup = false

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
                .environmentObject(appState)
                .preferredColorScheme(.dark)
                .task {
                    await openDashboardForFirstRunIfNeeded()
                }
        } label: {
            Image(systemName: appState.statusIcon)
        }

        Window("STT Local", id: "dashboard") {
            DashboardView()
                .environmentObject(appState)
                .preferredColorScheme(.dark)
                .tint(Color.studioAmber)
                .onDisappear {
                    NSApp.setActivationPolicy(.accessory)
                }
        }
        .defaultSize(width: 700, height: 500)

        Settings {
            SettingsTabView()
                .environmentObject(appState)
                .preferredColorScheme(.dark)
                .tint(Color.studioAmber)
        }
    }

    @MainActor
    private func openDashboardForFirstRunIfNeeded() async {
        guard !hasHandledInitialSetup else { return }
        hasHandledInitialSetup = true

        guard UserDefaults.standard.string(forKey: AppState.selectedModelKey) == nil else { return }

        try? await Task.sleep(for: .milliseconds(500))
        NSApp.setActivationPolicy(.regular)
        openWindow(id: "dashboard")
        NSApp.activate(ignoringOtherApps: true)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        AVCaptureDevice.requestAccess(for: .audio) { _ in }
    }
}
