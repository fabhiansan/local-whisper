import SwiftUI

struct ModelPickerView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        VStack(spacing: 16) {
            Text("Choose a Whisper Model")
                .font(.title2)
                .fontWeight(.semibold)

            Text("Select a model to download for Indonesian speech recognition.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            VStack(spacing: 8) {
                ForEach(ModelInfo.allCases) { model in
                    ModelRow(model: model)
                }
            }

            if appState.isDownloading {
                VStack(spacing: 4) {
                    ProgressView(value: appState.downloadProgress)
                    Text("\(Int(appState.downloadProgress * 100))%")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if let error = appState.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(24)
        .frame(width: 400)
    }
}

private struct ModelRow: View {
    let model: ModelInfo
    @EnvironmentObject var appState: AppState

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.displayName)
                    .fontWeight(.medium)
                Text("\(model.sizeDescription) — \(model.description)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Download") {
                appState.downloadModel(model)
            }
            .disabled(appState.isDownloading)
        }
        .padding(8)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
    }
}
