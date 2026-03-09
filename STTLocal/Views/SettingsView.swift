import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        Form {
            Section("Model") {
                if let model = appState.selectedModel {
                    LabeledContent("Current Model", value: model.displayName)
                }

                Picker("Switch Model", selection: modelBinding) {
                    ForEach(ModelInfo.allCases) { model in
                        Text("\(model.displayName) (\(model.sizeDescription))")
                            .tag(model as ModelInfo?)
                    }
                }

                if appState.isDownloading {
                    ProgressView(value: appState.downloadProgress) {
                        Text("Downloading...")
                    }
                    .tint(Color.studioAmber)
                }
            }

            Section("Hotkey") {
                Text("Default: Cmd + Shift + Space")
                    .foregroundStyle(.secondary)
                Text("Configure custom hotkeys in a future update.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            Section("Permissions") {
                HStack {
                    Text("Accessibility")
                    Spacer()
                    if appState.hasAccessibilityPermission {
                        Label("Granted", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Color.studioAmber)
                    } else {
                        Button("Request Permission") {
                            appState.refreshPermissions(promptForAccessibility: true)
                        }
                    }
                }

                HStack {
                    Text("Microphone")
                    Spacer()
                    if appState.hasMicrophonePermission {
                        Label("Granted", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Color.studioAmber)
                    } else {
                        Text("Check System Settings")
                            .foregroundStyle(.secondary)
                    }
                }

                Button("Refresh Permissions") {
                    appState.refreshPermissions(promptForAccessibility: false)
                }
            }

            if let error = appState.errorMessage {
                Section {
                    Text(error)
                        .foregroundStyle(Color.studioRed)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.surfaceBase)
        .formStyle(.grouped)
        .frame(width: 450, height: 350)
    }

    private var modelBinding: Binding<ModelInfo?> {
        Binding(
            get: { appState.selectedModel },
            set: { newModel in
                if let model = newModel, model != appState.selectedModel {
                    appState.downloadModel(model)
                }
            }
        )
    }
}
