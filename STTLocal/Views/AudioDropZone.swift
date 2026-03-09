import SwiftUI
import UniformTypeIdentifiers

struct AudioDropZone: View {
    let onFileDrop: (URL) -> Void
    @State private var isTargeted = false

    private static let supportedTypes: [UTType] = [
        .audio, .mpeg4Audio, .mpeg4Movie, .movie, .wav, .mp3, .aiff,
    ]

    private static let validExtensions: Set<String> = [
        "wav", "mp3", "m4a", "flac", "aac", "ogg", "wma", "caf", "mp4", "mov", "m4v",
    ]

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "waveform.badge.plus")
                .font(.system(size: 36))
                .foregroundStyle(isTargeted ? Color.studioAmber : Color.textSecondary)

            Text(isTargeted ? "Drop to transcribe" : "Drag & drop audio file here")
                .font(.subheadline)
                .foregroundStyle(isTargeted ? Color.textPrimary : Color.textSecondary)

            Text(".wav, .mp3, .m4a, .flac, .mp4")
                .font(StudioFont.captionMono)
                .foregroundStyle(Color.textSecondary.opacity(0.6))
        }
        .frame(maxWidth: .infinity)
        .frame(height: 120)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.surfaceRaised)
        )
        .background(
            RoundedRectangle(cornerRadius: 12)
                .stroke(style: StrokeStyle(lineWidth: 2, dash: [4, 3, 12, 3, 6, 3, 8, 3]))
                .foregroundStyle(isTargeted ? Color.studioAmber : Color.textSecondary.opacity(0.3))
        )
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(isTargeted ? Color.studioAmberSubtle : Color.clear)
        )
        .onDrop(of: Self.supportedTypes + [.fileURL], isTargeted: $isTargeted) { providers in
            handleDrop(providers: providers)
            return true
        }
    }

    private func handleDrop(providers: [NSItemProvider]) {
        guard let provider = providers.first else { return }

        // Try loading as file URL first
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url, Self.validExtensions.contains(url.pathExtension.lowercased()) else { return }
                DispatchQueue.main.async {
                    onFileDrop(url)
                }
            }
            return
        }

        // Fallback: try loading any audio type
        for type in Self.supportedTypes {
            if provider.hasItemConformingToTypeIdentifier(type.identifier) {
                provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, _ in
                    guard let url else { return }
                    // loadFileRepresentation provides a temporary file; copy if needed
                    let ext = url.pathExtension.lowercased()
                    guard Self.validExtensions.contains(ext) else { return }
                    DispatchQueue.main.async {
                        onFileDrop(url)
                    }
                }
                return
            }
        }
    }
}
