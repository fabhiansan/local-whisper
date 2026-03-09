import SwiftUI

struct MenuBarView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.openWindow) private var openWindow
    @State private var animating = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 4) {
                    Image(systemName: appState.statusIcon)
                        .foregroundStyle(appState.recordingState == .recording ? Color.studioRed : Color.textSecondary)
                    if appState.recordingState == .recording {
                        Circle()
                            .fill(Color.studioRed)
                            .frame(width: 6, height: 6)
                            .opacity(animating ? 0.4 : 1.0)
                    }
                }
                Text(appState.statusText)
                    .font(StudioFont.heading3)
                    .foregroundStyle(Color.textPrimary)
                Spacer()
                if let model = appState.selectedModel {
                    Text(model.displayName)
                        .font(StudioFont.captionMono)
                        .foregroundStyle(Color.textSecondary)
                }
            }

            if appState.recordingState == .recording,
               !appState.livePreviewText.isEmpty {
                Text(appState.livePreviewText)
                    .font(StudioFont.caption)
                    .foregroundStyle(Color.textSecondary)
                    .lineLimit(3)
                    .frame(maxWidth: 250, alignment: .leading)
            }

            if let error = appState.errorMessage {
                Text(error)
                    .font(StudioFont.caption)
                    .foregroundStyle(Color.studioRed)
            }

            StudioDivider()

            Button(action: { appState.toggleRecording() }) {
                HStack {
                    Image(systemName: appState.recordingState == .recording ? "stop.circle.fill" : "record.circle")
                    Text(buttonTitle)
                }
                .padding(.horizontal, StudioSpacing.md)
                .padding(.vertical, StudioSpacing.sm)
                .frame(maxWidth: .infinity)
                .foregroundStyle(buttonForeground)
                .background(buttonBackground, in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .disabled(!appState.transcriptionService.isModelLoaded || appState.recordingState == .processing)

            Button(action: {
                NSApp.setActivationPolicy(.regular)
                openWindow(id: "dashboard")
                NSApp.activate(ignoringOtherApps: true)
            }) {
                HStack {
                    Text("Open Dashboard")
                    Spacer()
                }
                .padding(.vertical, 6)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.textSecondary)

            StudioDivider()

            Button(action: {
                NSApplication.shared.terminate(nil)
            }) {
                HStack {
                    Text("Quit")
                    Spacer()
                }
                .padding(.vertical, 6)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.textSecondary)
            .keyboardShortcut("q")
        }
        .padding(12)
        .frame(width: 260)
        .background(Color.surfaceBase)
        .onChange(of: appState.recordingState) { _, newState in
            if newState == .recording {
                withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) {
                    animating = true
                }
            } else {
                animating = false
            }
        }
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

    private var buttonBackground: Color {
        switch appState.recordingState {
        case .idle: return Color.studioAmber
        case .recording: return Color.studioRed
        case .processing: return Color.surfaceOverlay
        }
    }

    private var buttonForeground: Color {
        switch appState.recordingState {
        case .idle: return Color.surfaceBase
        case .recording: return .white
        case .processing: return Color.textSecondary
        }
    }
}
