import SwiftUI

struct DashboardTabView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                // Status Card
                StudioCard(title: "Status", icon: "circle.fill") {
                    VStack(spacing: 16) {
                        VoicePulseView(isActive: appState.recordingState == .recording)

                        Text(appState.statusText)
                            .font(StudioFont.heading)
                            .foregroundStyle(Color.textPrimary)

                        StudioButton(
                            title: appState.recordingState == .recording ? "Stop Recording" : "Start Recording",
                            icon: appState.recordingState == .recording ? "stop.circle.fill" : "record.circle",
                            style: .primary,
                            isDestructive: appState.recordingState == .recording,
                            fullWidth: true,
                            disabled: !appState.transcriptionService.isModelLoaded || appState.recordingState == .processing
                        ) {
                            appState.toggleRecording()
                        }

                        if let blockerText = startBlockerText {
                            Text(blockerText)
                                .font(StudioFont.caption)
                                .foregroundStyle(Color.textSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }

                // Live Preview
                if appState.recordingState == .recording {
                    StudioCard(title: "Live Preview", icon: "waveform") {
                        Text(livePreviewBody)
                            .font(StudioFont.body)
                            .foregroundStyle(appState.livePreviewText.isEmpty ? Color.textSecondary : Color.textPrimary)
                            .frame(maxWidth: .infinity, minHeight: 60, alignment: .topLeading)
                            .padding(8)
                    }
                }

                // Quick Info
                HStack(spacing: 16) {
                    // Model Info
                    StudioCard(title: "Active Model", icon: "cpu") {
                        HStack {
                            if let model = appState.selectedModel {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(model.displayName)
                                        .font(StudioFont.heading3)
                                        .foregroundStyle(Color.textPrimary)
                                    Text(model.sizeDescription)
                                        .font(StudioFont.captionMono)
                                        .foregroundStyle(Color.textSecondary)
                                }
                            } else {
                                Text("No model selected")
                                    .foregroundStyle(Color.textSecondary)
                            }
                            Spacer()
                            Image(systemName: appState.transcriptionService.isModelLoaded ? "checkmark.circle.fill" : "xmark.circle")
                                .foregroundStyle(appState.transcriptionService.isModelLoaded ? Color.studioAmber : Color.studioRed)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                    }

                    // Hotkey Info
                    StudioCard(title: "Hotkey", icon: "keyboard") {
                        HStack {
                            Text(appState.hotKeyService.hotkeyDescription)
                                .font(.system(.title3, design: .rounded))
                                .fontWeight(.medium)
                                .foregroundStyle(Color.studioAmber)
                            Spacer()
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                    }
                }

                // Permissions
                StudioCard(title: "Permissions", icon: "lock.shield") {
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
                        StudioDivider()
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
                    StudioCard {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(Color.studioRed)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(24)
        }
        .scrollContentBackground(.hidden)
        .background(Color.surfaceBase)
        .navigationTitle("Dashboard")
    }

    private var statusColor: Color {
        switch appState.recordingState {
        case .idle: return .textSecondary
        case .recording: return .studioRed
        case .processing: return .studioAmber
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
                .foregroundStyle(Color.textPrimary)
            Spacer()
            if granted {
                StatusBadge(text: "Granted", color: .studioAmber)
            } else if let action {
                StudioButton(title: "Grant Access", style: .secondary) {
                    action()
                }
            } else {
                StatusBadge(text: "Not Granted", color: .textSecondary)
            }
        }
    }
}
