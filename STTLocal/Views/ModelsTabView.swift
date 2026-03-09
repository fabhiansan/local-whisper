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
                        .foregroundStyle(Color.studioRed)
                        .padding(.top, 8)
                }
            }
            .padding(24)
        }
        .scrollContentBackground(.hidden)
        .background(Color.surfaceBase)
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
        StudioCard {
            HStack(spacing: 16) {
                // Icon
                RoundedRectangle(cornerRadius: 8)
                    .fill(isActive ? Color.studioAmberSubtle : Color.surfaceOverlay)
                    .frame(width: 40, height: 40)
                    .overlay(
                        Image(systemName: isActive ? "cpu.fill" : "cpu")
                            .foregroundStyle(isActive ? Color.studioAmber : Color.textSecondary)
                    )

                // Info
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(model.displayName)
                            .font(StudioFont.heading3)
                            .foregroundStyle(Color.textPrimary)
                        if isActive {
                            StatusBadge(text: "ACTIVE")
                        }
                    }
                    Text(model.description)
                        .font(StudioFont.subhead)
                        .foregroundStyle(Color.textSecondary)
                    Text(model.sizeDescription)
                        .font(StudioFont.captionMono)
                        .foregroundStyle(Color.textSecondary)
                }

                Spacer()

                // Actions
                if isDownloaded {
                    HStack(spacing: 8) {
                        if !isActive {
                            StudioButton(title: "Use", style: .primary) { onActivate() }
                        }
                        Button { onDelete() } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(Color.studioRed.opacity(0.7))
                        }
                        .buttonStyle(.plain)
                        .disabled(isActive)
                    }
                } else if isDownloading {
                    StudioProgressBar(value: downloadProgress)
                        .frame(width: 100)
                } else if isActive {
                    Text("Checking files...")
                        .font(StudioFont.caption)
                        .foregroundStyle(Color.textSecondary)
                } else {
                    StudioButton(title: "Download", icon: "arrow.down.circle", style: .secondary, disabled: isDownloading || isActive) { onDownload() }
                }
            }
        }
    }
}
