import SwiftUI

struct DashboardTabView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                // Status Card
                GroupBox {
                    VStack(spacing: 16) {
                        Image(systemName: appState.statusIcon)
                            .font(.system(size: 48))
                            .foregroundStyle(statusColor)
                            .symbolEffect(.pulse, isActive: appState.recordingState == .recording)

                        Text(appState.statusText)
                            .font(.title2)
                            .fontWeight(.semibold)

                        Button(action: { appState.toggleRecording() }) {
                            Label(
                                appState.recordingState == .recording ? "Stop Recording" : "Start Recording",
                                systemImage: appState.recordingState == .recording ? "stop.circle.fill" : "record.circle"
                            )
                            .font(.title3)
                            .frame(minWidth: 180)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(appState.recordingState == .recording ? .red : .accentColor)
                        .controlSize(.large)
                        .disabled(!appState.transcriptionService.isModelLoaded || appState.recordingState == .processing)

                        if let blockerText = startBlockerText {
                            Text(blockerText)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                } label: {
                    Label("Status", systemImage: "circle.fill")
                        .foregroundStyle(statusColor)
                }

                // Live Preview
                if appState.recordingState == .recording {
                    GroupBox("Live Preview") {
                        Text(livePreviewBody)
                            .font(.body)
                            .foregroundStyle(appState.livePreviewText.isEmpty ? .secondary : .primary)
                            .frame(maxWidth: .infinity, minHeight: 60, alignment: .topLeading)
                            .padding(8)
                    }
                }

                // Quick Info
                HStack(spacing: 16) {
                    // Model Info
                    GroupBox("Active Model") {
                        HStack {
                            if let model = appState.selectedModel {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(model.displayName)
                                        .font(.headline)
                                    Text(model.sizeDescription)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            } else {
                                Text("No model selected")
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: appState.transcriptionService.isModelLoaded ? "checkmark.circle.fill" : "xmark.circle")
                                .foregroundStyle(appState.transcriptionService.isModelLoaded ? .green : .orange)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                    }

                    // Hotkey Info
                    GroupBox("Hotkey") {
                        HStack {
                            Text(appState.hotKeyService.hotkeyDescription)
                                .font(.system(.title3, design: .rounded))
                                .fontWeight(.medium)
                            Spacer()
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                    }
                }

                // Permissions
                GroupBox("Permissions") {
                    VStack(spacing: 8) {
                        PermissionRow(
                            name: "Microphone",
                            icon: "mic.fill",
                            granted: appState.hasMicrophonePermission,
                            action: {
                                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                        )
                        Divider()
                        PermissionRow(
                            name: "Accessibility",
                            icon: "universal.access",
                            granted: appState.hasAccessibilityPermission,
                            action: {
                                appState.refreshPermissions(promptForAccessibility: true)
                            }
                        )
                    }
                    .padding(.vertical, 4)
                }

                if let error = appState.errorMessage {
                    GroupBox {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(24)
        }
        .navigationTitle("Dashboard")
    }

    private var statusColor: Color {
        switch appState.recordingState {
        case .idle: return .secondary
        case .recording: return .red
        case .processing: return .orange
        }
    }

    private var startBlockerText: String? {
        if appState.recordingState == .processing {
            return "Recording is stopping."
        }

        if !appState.transcriptionService.isModelLoaded {
            if appState.selectedModel == nil {
                return "No active model. Go to Models and choose one."
            }
            return "The active model is still loading."
        }

        if !appState.hasMicrophonePermission {
            return "Microphone permission is required."
        }

        if !appState.hasAccessibilityPermission {
            return "Accessibility permission is required to type into other apps."
        }

        return nil
    }

    private var livePreviewBody: String {
        let preview = appState.livePreviewText.trimmingCharacters(in: .whitespacesAndNewlines)
        return preview.isEmpty ? "Listening..." : preview
    }
}

private struct PermissionRow: View {
    let name: String
    let icon: String
    let granted: Bool
    var action: (() -> Void)?

    var body: some View {
        HStack {
            Label(name, systemImage: icon)
            Spacer()
            if granted {
                Label("Granted", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.callout)
            } else if let action {
                Button("Grant Access", action: action)
                    .controlSize(.small)
            } else {
                Label("Not Granted", systemImage: "xmark.circle")
                    .foregroundStyle(.orange)
                    .font(.callout)
            }
        }
    }
}
