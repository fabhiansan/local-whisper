import SwiftUI
import HotKey
import Carbon

struct SettingsTabView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                // Hotkey
                GroupBox("Global Hotkey") {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Press the hotkey to toggle recording from any application.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        HotkeyRecorderView(hotKeyService: appState.hotKeyService)
                    }
                    .padding(.vertical, 4)
                }

                // Permissions
                GroupBox("Permissions") {
                    VStack(spacing: 12) {
                        HStack {
                            Label("Microphone", systemImage: "mic.fill")
                            Spacer()
                            if appState.hasMicrophonePermission {
                                Label("Granted", systemImage: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                            } else {
                                Button("Open System Settings") {
                                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                                        NSWorkspace.shared.open(url)
                                    }
                                }
                                .controlSize(.small)
                            }
                        }

                        Divider()

                        HStack {
                            Label("Accessibility", systemImage: "universal.access")
                            Spacer()
                            if appState.hasAccessibilityPermission {
                                Label("Granted", systemImage: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                            } else {
                                Button("Grant Access") {
                                    appState.refreshPermissions(promptForAccessibility: true)
                                }
                                .controlSize(.small)
                            }
                        }

                        Button("Refresh Permissions") {
                            appState.refreshPermissions(promptForAccessibility: false)
                        }
                        .controlSize(.small)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .padding(.vertical, 4)
                }

                // Speaker Diarization
                GroupBox("Speaker Diarization") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label("Segmentation Model", systemImage: "waveform.path")
                            Spacer()
                            if appState.diarizationService.isModelLoaded {
                                Label("Loaded", systemImage: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                                    .font(.callout)
                            } else if DiarizationService.modelsExist {
                                Label("Available", systemImage: "circle.fill")
                                    .foregroundStyle(.orange)
                                    .font(.callout)
                            } else {
                                Label("Not Installed", systemImage: "xmark.circle")
                                    .foregroundStyle(.secondary)
                                    .font(.callout)
                            }
                        }

                        HStack {
                            Label("Embedding Model", systemImage: "person.wave.2")
                            Spacer()
                            if appState.diarizationService.isModelLoaded {
                                Label("Loaded", systemImage: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                                    .font(.callout)
                            } else if DiarizationService.modelsExist {
                                Label("Available", systemImage: "circle.fill")
                                    .foregroundStyle(.orange)
                                    .font(.callout)
                            } else {
                                Label("Not Installed", systemImage: "xmark.circle")
                                    .foregroundStyle(.secondary)
                                    .font(.callout)
                            }
                        }

                        Divider()

                        if !appState.diarizationService.isModelLoaded && DiarizationService.modelsExist {
                            Button("Load Models") {
                                Task {
                                    try? await appState.diarizationService.loadModels()
                                }
                            }
                            .controlSize(.small)
                        }

                        Text("To set up speaker diarization, run the model conversion script:")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Text("python scripts/convert_models.py --hf-token YOUR_TOKEN")
                            .font(.caption)
                            .fontDesign(.monospaced)
                            .textSelection(.enabled)
                            .padding(8)
                            .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))

                        Text("Requires a HuggingFace token and acceptance of the pyannote model license.")
                            .font(.caption)
                            .foregroundStyle(.tertiary)

                        Text("Model path: \(DiarizationService.diarizationModelDir.path)")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .textSelection(.enabled)
                    }
                    .padding(.vertical, 4)
                }

                // About
                GroupBox("About") {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("STT Local")
                            .font(.headline)
                        Text("Local Indonesian speech-to-text using WhisperKit")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text("Version 1.0")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
                }
            }
            .padding(24)
        }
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

            Spacer()

            Button(action: { isRecording.toggle() }) {
                Text(isRecording ? "Press a key combo..." : (displayText.isEmpty ? hotKeyService.hotkeyDescription : displayText))
                    .font(.system(.body, design: .rounded))
                    .fontWeight(.medium)
                    .frame(minWidth: 160)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.bordered)
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(isRecording ? Color.accentColor : Color.clear, lineWidth: 2)
            )
            .background(
                HotkeyRecorderNSView(isRecording: $isRecording, onKeyCombo: { key, mods in
                    hotKeyService.updateHotKey(key: key, modifiers: mods)
                    displayText = hotKeyService.hotkeyDescription
                    isRecording = false
                })
                .frame(width: 0, height: 0)
            )

            if isRecording {
                Button("Cancel") {
                    isRecording = false
                }
                .controlSize(.small)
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
