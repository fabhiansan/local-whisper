import SwiftUI

struct MenuBarView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: appState.statusIcon)
                    .foregroundStyle(appState.recordingState == .recording ? .red : .secondary)
                Text(appState.statusText)
                    .font(.headline)
                Spacer()
                if let model = appState.selectedModel {
                    Text(model.displayName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if appState.recordingState == .recording,
               !appState.livePreviewText.isEmpty {
                Text(appState.livePreviewText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .frame(maxWidth: 250, alignment: .leading)
            }

            if let error = appState.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            Divider()

            Button(buttonTitle) {
                appState.toggleRecording()
            }
            .disabled(!appState.transcriptionService.isModelLoaded || appState.recordingState == .processing)

            Button("Open Dashboard") {
                NSApp.setActivationPolicy(.regular)
                openWindow(id: "dashboard")
                NSApp.activate(ignoringOtherApps: true)
            }

            Divider()

            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
        .padding(12)
        .frame(width: 260)
    }

    private var buttonTitle: String {
        switch appState.recordingState {
        case .idle:
            return "Start Recording"
        case .recording:
            return "Stop Recording"
        case .processing:
            return "Stopping..."
        }
    }
}
