import SwiftUI

struct MenuBarView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: appState.statusIcon)
                    .foregroundStyle(appState.recordingState == .recording ? .red : .secondary)
                Text(appState.statusText)
                    .font(.headline)
            }
            .padding(.bottom, 4)

            if appState.recordingState == .recording,
               !appState.transcriptionService.currentText.isEmpty {
                Text(appState.transcriptionService.currentText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .frame(maxWidth: 250, alignment: .leading)
            }

            Divider()

            Button(appState.recordingState == .recording ? "Stop Recording" : "Start Recording") {
                appState.toggleRecording()
            }
            .keyboardShortcut("r", modifiers: [.command])
            .disabled(!appState.transcriptionService.isModelLoaded)

            if let model = appState.selectedModel {
                Text("Model: \(model.displayName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let error = appState.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            Divider()

            SettingsLink {
                Text("Settings...")
            }

            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
        .padding(12)
        .frame(width: 280)
    }
}
