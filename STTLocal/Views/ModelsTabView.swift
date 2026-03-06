import SwiftUI

struct ModelsTabView: View {
    @EnvironmentObject var appState: AppState
    @State private var modelToDelete: ModelInfo?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ForEach(ModelInfo.allCases) { model in
                    ModelCard(
                        model: model,
                        isActive: appState.selectedModel == model,
                        isDownloaded: appState.downloadedModels.contains(model),
                        isDownloading: appState.isDownloading,
                        downloadProgress: appState.downloadProgress,
                        onDownload: { appState.downloadModel(model) },
                        onActivate: { appState.activateModel(model) },
                        onDelete: { modelToDelete = model }
                    )
                }

                if let error = appState.errorMessage {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .padding(.top, 8)
                }
            }
            .padding(24)
        }
        .navigationTitle("Models")
        .alert("Delete Model?", isPresented: Binding(
            get: { modelToDelete != nil },
            set: { if !$0 { modelToDelete = nil } }
        )) {
            Button("Cancel", role: .cancel) { modelToDelete = nil }
            Button("Delete", role: .destructive) {
                if let model = modelToDelete {
                    appState.deleteModel(model)
                }
                modelToDelete = nil
            }
        } message: {
            if let model = modelToDelete {
                Text("This will remove \(model.displayName) (\(model.sizeDescription)) from disk.")
            }
        }
    }
}

private struct ModelCard: View {
    let model: ModelInfo
    let isActive: Bool
    let isDownloaded: Bool
    let isDownloading: Bool
    let downloadProgress: Double
    let onDownload: () -> Void
    let onActivate: () -> Void
    let onDelete: () -> Void

    var body: some View {
        GroupBox {
            HStack(spacing: 16) {
                // Icon
                Image(systemName: isActive ? "cpu.fill" : "cpu")
                    .font(.title)
                    .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
                    .frame(width: 40)

                // Info
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(model.displayName)
                            .font(.headline)
                        if isActive {
                            Text("Active")
                                .font(.caption2)
                                .fontWeight(.semibold)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.tint.opacity(0.2), in: Capsule())
                                .foregroundStyle(.tint)
                        }
                    }
                    Text(model.description)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(model.sizeDescription)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }

                Spacer()

                // Actions
                if isDownloaded {
                    HStack(spacing: 8) {
                        if !isActive {
                            Button("Use") { onActivate() }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                        }
                        Button(role: .destructive) { onDelete() } label: {
                            Image(systemName: "trash")
                        }
                        .controlSize(.small)
                        .disabled(isActive)
                    }
                } else if isDownloading {
                    ProgressView(value: downloadProgress)
                        .frame(width: 100)
                } else if isActive {
                    Text("Checking files...")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Button("Download") { onDownload() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(isDownloading || isActive)
                }
            }
            .padding(.vertical, 4)
        }
    }
}
