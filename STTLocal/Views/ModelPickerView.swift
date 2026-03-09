import SwiftUI

struct ModelPickerView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        VStack(spacing: 16) {
            Text("Choose a Whisper Model")
                .font(StudioFont.heading)
                .foregroundStyle(Color.textPrimary)

            Text("Select a model to download for Indonesian speech recognition.")
                .font(StudioFont.subhead)
                .foregroundStyle(Color.textSecondary)
                .multilineTextAlignment(.center)

            VStack(spacing: 8) {
                ForEach(ModelInfo.allCases) { model in
                    ModelRow(model: model)
                }
            }

            if appState.isDownloading {
                VStack(spacing: 4) {
                    StudioProgressBar(value: appState.downloadProgress)
                    Text("\(Int(appState.downloadProgress * 100))%")
                        .font(StudioFont.captionMono)
                        .foregroundStyle(Color.textSecondary)
                }
            }

            if let error = appState.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(Color.studioRed)
            }
        }
        .padding(24)
        .frame(width: 400)
        .background(Color.surfaceBase)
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
                    .foregroundStyle(Color.textPrimary)
                Text("\(model.sizeDescription) — \(model.description)")
                    .font(StudioFont.caption)
                    .foregroundStyle(Color.textSecondary)
            }

            Spacer()

            StudioButton(title: "Download", style: .secondary, disabled: appState.isDownloading) {
                appState.downloadModel(model)
            }
        }
        .padding(8)
        .background(Color.surfaceRaised, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.borderWhisper))
    }
}
