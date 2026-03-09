import SwiftUI
import HotKey
import Carbon

struct SettingsTabView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                // Hotkey
                StudioCard(title: "Global Hotkey", icon: "keyboard") {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Press the hotkey to toggle recording from any application.")
                            .font(StudioFont.subhead)
                            .foregroundStyle(Color.textSecondary)

                        HotkeyRecorderView(hotKeyService: appState.hotKeyService)
                    }
                }

                // Permissions
                StudioCard(title: "Permissions", icon: "lock.shield") {
                    VStack(spacing: 12) {
                        HStack {
                            Label("Microphone", systemImage: "mic.fill")
                            Spacer()
                            if appState.hasMicrophonePermission {
                                StatusBadge(text: "Granted", color: .studioAmber)
                            } else {
                                StudioButton(title: "Open System Settings", style: .secondary) {
                                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                                        NSWorkspace.shared.open(url)
                                    }
                                }
                            }
                        }

                        StudioDivider()

                        HStack {
                            Label("Accessibility", systemImage: "universal.access")
                            Spacer()
                            if appState.hasAccessibilityPermission {
                                StatusBadge(text: "Granted", color: .studioAmber)
                            } else {
                                StudioButton(title: "Grant Access", style: .secondary) {
                                    appState.refreshPermissions(promptForAccessibility: true)
                                }
                            }
                        }

                        StudioButton(title: "Refresh Permissions", style: .ghost) {
                            appState.refreshPermissions(promptForAccessibility: false)
                        }
                    }
                }

                // Speaker Diarization
                StudioCard(title: "Speaker Diarization", icon: "person.wave.2") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label("Segmentation Model", systemImage: "waveform.path")
                            Spacer()
                            if appState.diarizationService.isModelLoaded {
                                StatusBadge(text: "Loaded", color: .studioAmber)
                            } else if DiarizationService.modelsExist {
                                StatusBadge(text: "Available", color: .studioAmber.opacity(0.6))
                            } else {
                                StatusBadge(text: "Not Installed", color: .textSecondary)
                            }
                        }

                        HStack {
                            Label("Embedding Model", systemImage: "person.wave.2")
                            Spacer()
                            if appState.diarizationService.isModelLoaded {
                                StatusBadge(text: "Loaded", color: .studioAmber)
                            } else if DiarizationService.modelsExist {
                                StatusBadge(text: "Available", color: .studioAmber.opacity(0.6))
                            } else {
                                StatusBadge(text: "Not Installed", color: .textSecondary)
                            }
                        }

                        StudioDivider()

                        if !appState.diarizationService.isModelLoaded && DiarizationService.modelsExist {
                            StudioButton(title: "Load Models", style: .secondary) {
                                Task {
                                    try? await appState.diarizationService.loadModels()
                                }
                            }
                        }

                        if !appState.diarizationService.isModelLoaded {
                            Text("To set up speaker diarization, run the model conversion script:")
                                .font(StudioFont.caption)
                                .foregroundStyle(Color.textSecondary)

                            Text("python scripts/convert_models.py --hf-token YOUR_TOKEN")
                                .font(StudioFont.captionMono)
                                .foregroundStyle(Color.studioAmber)
                                .textSelection(.enabled)
                                .padding(8)
                                .background(Color.surfaceOverlay, in: RoundedRectangle(cornerRadius: 6))

                            Text("Requires a HuggingFace token and acceptance of the pyannote model license.")
                                .font(StudioFont.caption)
                                .foregroundStyle(Color.textSecondary)

                            Text("Model path: \(DiarizationService.diarizationModelDir.path)")
                                .font(StudioFont.captionMono)
                                .foregroundStyle(Color.textSecondary)
                                .textSelection(.enabled)
                        }
                    }
                }

                // About
                StudioCard(title: "About", icon: "info.circle") {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("STT Local")
                            .font(StudioFont.heading)
                            .foregroundStyle(Color.textPrimary)
                        Text("Local Indonesian speech-to-text using WhisperKit")
                            .font(StudioFont.subhead)
                            .foregroundStyle(Color.textSecondary)
                        Text("Version 1.0")
                            .font(StudioFont.caption)
                            .foregroundStyle(Color.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(24)
        }
        .scrollContentBackground(.hidden)
        .background(Color.surfaceBase)
        .navigationTitle("Settings")
    }
}

struct HotkeyRecorderView: View {
    let hotKeyService: HotKeyService
    @State private var isRecording = false
    @State private var displayText = ""

    var body: some View {
        HStack {
            Text("Toggle Recording:")
                .fontWeight(.medium)
                .foregroundStyle(Color.textPrimary)

            Spacer()

            Button(action: { isRecording.toggle() }) {
                Text(isRecording ? "Press a key combo..." : (displayText.isEmpty ? hotKeyService.hotkeyDescription : displayText))
                    .font(.system(.body, design: .rounded))
                    .fontWeight(.medium)
                    .foregroundStyle(isRecording ? Color.studioAmber : Color.textPrimary)
                    .frame(minWidth: 160)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.surfaceOverlay, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(isRecording ? Color.studioAmber : Color.borderWhisper, lineWidth: isRecording ? 2 : 1)
                    )
            }
            .buttonStyle(.plain)
            .background(
                HotkeyRecorderNSView(isRecording: $isRecording, onKeyCombo: { key, mods in
                    hotKeyService.updateHotKey(key: key, modifiers: mods)
                    displayText = hotKeyService.hotkeyDescription
                    isRecording = false
                })
                .frame(width: 0, height: 0)
            )

            if isRecording {
                StudioButton(title: "Cancel", style: .ghost) {
                    isRecording = false
                }
            }
        }
        .onAppear {
            displayText = hotKeyService.hotkeyDescription
        }
    }
}

struct HotkeyRecorderNSView: NSViewRepresentable {
    @Binding var isRecording: Bool
    let onKeyCombo: (Key, NSEvent.ModifierFlags) -> Void

    func makeNSView(context: Context) -> KeyCaptureView {
        let view = KeyCaptureView()
        view.onKeyCombo = onKeyCombo
        return view
    }

    func updateNSView(_ nsView: KeyCaptureView, context: Context) {
        nsView.isRecordingKeys = isRecording
        nsView.onKeyCombo = onKeyCombo
        if isRecording {
            DispatchQueue.main.async {
                nsView.window?.makeFirstResponder(nsView)
            }
        }
    }

    class KeyCaptureView: NSView {
        var isRecordingKeys = false
        var onKeyCombo: ((Key, NSEvent.ModifierFlags) -> Void)?

        override var acceptsFirstResponder: Bool { true }

        override func keyDown(with event: NSEvent) {
            guard isRecordingKeys else {
                super.keyDown(with: event)
                return
            }

            let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
            guard !modifiers.isEmpty else { return }

            guard let key = Key(carbonKeyCode: UInt32(event.keyCode)) else { return }

            onKeyCombo?(key, modifiers)
        }
    }
}
