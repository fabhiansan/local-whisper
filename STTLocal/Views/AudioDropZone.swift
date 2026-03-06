import SwiftUI
import UniformTypeIdentifiers

struct AudioDropZone: View {
    let onFileDrop: (URL) -> Void
    @State private var isTargeted = false

    private static let supportedTypes: [UTType] = [.audio, .mpeg4Audio, .wav, .mp3, .aiff]

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "waveform.badge.plus")
                .font(.system(size: 36))
                .foregroundStyle(isTargeted ? Color.accentColor : .secondary)

            Text(isTargeted ? "Drop to transcribe" : "Drag & drop audio file here")
                .font(.subheadline)
                .foregroundStyle(isTargeted ? .primary : .secondary)

            Text(".wav, .mp3, .m4a, .flac")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 120)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .stroke(style: StrokeStyle(lineWidth: 2, dash: [8, 4]))
                .foregroundStyle(isTargeted ? Color.accentColor : Color.secondary.opacity(0.4))
        )
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(isTargeted ? Color.accentColor.opacity(0.08) : Color.clear)
        )
        .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
            handleDrop(providers: providers)
            return true
        }
    }

    private func handleDrop(providers: [NSItemProvider]) {
        guard let provider = providers.first else { return }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { data, _ in
            guard let data = data as? Data,
                  let url = URL(dataRepresentation: data, relativeTo: nil) else { return }

            let ext = url.pathExtension.lowercased()
            let validExtensions = ["wav", "mp3", "m4a", "flac", "aac", "ogg", "wma"]
            guard validExtensions.contains(ext) else { return }

            DispatchQueue.main.async {
                onFileDrop(url)
            }
        }
    }
}
