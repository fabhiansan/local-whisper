import SwiftUI

struct TranscriptionResultView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss
    let result: FileTranscriptionResult

    @State private var showReprocessAlert = false
    @State private var reprocessAlertMessage = ""
    @State private var showFileRelocator = false
    @State private var fileIsMissing = false

    private var service: FileTranscriptionService {
        appState.fileTranscriptionService
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                // Header Card
                StudioCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(result.fileName)
                                    .font(StudioFont.heading3)
                                    .foregroundStyle(Color.textPrimary)
                                Text("\(result.formattedDuration) \u{2022} \(result.speakerCount) speaker(s) \u{2022} \(result.date.formatted(.relative(presentation: .named)))")
                                    .font(StudioFont.captionMono)
                                    .foregroundStyle(Color.textSecondary)
                            }
                            Spacer()

                            // File status indicator
                            if let fileURL = result.fileURL {
                                let exists = FileManager.default.fileExists(atPath: fileURL.path)
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(exists ? Color(red: 0.4, green: 0.7, blue: 0.4) : Color.textSecondary)
                                        .frame(width: 6, height: 6)
                                    Text(exists ? "File available" : "File missing")
                                        .font(StudioFont.caption)
                                        .foregroundStyle(Color.textSecondary)
                                }
                            }
                        }

                        StudioDivider()

                        // Action Buttons
                        HStack(spacing: 8) {
                            // Export Menu
                            Menu {
                                Button("Copy All Text") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(result.fullText, forType: .string)
                                }
                                Button("Copy with Speakers") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(result.exportAsText(), forType: .string)
                                }
                                Divider()
                                Button("Export as TXT") {
                                    exportToFile(content: result.exportAsText(), ext: "txt")
                                }
                                Button("Export as SRT") {
                                    exportToFile(content: result.exportAsSRT(), ext: "srt")
                                }
                            } label: {
                                Label("Export", systemImage: "square.and.arrow.up")
                                    .font(StudioFont.subhead.weight(.medium))
                                    .padding(.horizontal, StudioSpacing.md)
                                    .padding(.vertical, StudioSpacing.sm)
                                    .foregroundStyle(Color.textPrimary)
                                    .background(Color.surfaceOverlay, in: RoundedRectangle(cornerRadius: 8))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8)
                                            .stroke(Color.borderWhisper, lineWidth: 1)
                                    )
                            }
                            .menuStyle(.borderlessButton)
                            .fixedSize()

                            // Reprocess Button
                            StudioButton(
                                title: "Reprocess",
                                icon: "arrow.clockwise",
                                style: .secondary,
                                disabled: service.phase.isProcessing
                            ) {
                                attemptReprocess()
                            }

                            Spacer()

                            // Delete Button
                            StudioButton(
                                title: "Delete",
                                icon: "trash",
                                style: .ghost,
                                isDestructive: true
                            ) {
                                service.deleteResult(result)
                                dismiss()
                            }
                        }
                    }
                }

                // Processing indicator (when reprocessing)
                if service.phase.isProcessing {
                    StudioCard(title: "Reprocessing", icon: "gear.badge") {
                        VStack(spacing: 12) {
                            if case .transcribing(let progress) = service.phase {
                                StudioProgressBar(value: progress)
                            } else {
                                ProgressView()
                                    .tint(Color.studioAmber)
                                    .controlSize(.small)
                            }
                            Text(service.phase.description)
                                .font(StudioFont.caption)
                                .foregroundStyle(Color.textSecondary)
                            StudioButton(title: "Cancel", style: .ghost) {
                                service.cancel()
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }

                // Speaker Legend
                if result.speakerCount > 1 {
                    StudioCard {
                        HStack(spacing: 12) {
                            ForEach(0..<result.speakerCount, id: \.self) { id in
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(SpeakerSegmentRow.color(for: id))
                                        .frame(width: 8, height: 8)
                                    Text("Speaker \(id + 1)")
                                        .font(.caption)
                                        .foregroundStyle(Color.textPrimary)
                                }
                            }
                            Spacer()
                        }
                    }
                }

                // Segments
                StudioCard(title: "Transcript", icon: "doc.text") {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(result.segments) { segment in
                            SpeakerSegmentRow(
                                segment: segment,
                                color: SpeakerSegmentRow.color(for: segment.speakerID)
                            )
                            if segment.id != result.segments.last?.id {
                                StudioDivider()
                            }
                        }
                    }
                }
            }
            .padding(24)
        }
        .scrollContentBackground(.hidden)
        .background(Color.surfaceBase)
        .navigationTitle(result.fileName)
        .alert("Cannot Reprocess", isPresented: $showReprocessAlert) {
            if fileIsMissing {
                Button("Locate File") {
                    showFileRelocator = true
                }
                Button("Cancel", role: .cancel) {}
            } else {
                Button("OK", role: .cancel) {}
            }
        } message: {
            Text(reprocessAlertMessage)
        }
        .fileImporter(
            isPresented: $showFileRelocator,
            allowedContentTypes: [.audio, .mpeg4Audio, .mpeg4Movie, .movie, .wav, .mp3, .aiff],
            allowsMultipleSelection: false
        ) { importResult in
            if case .success(let urls) = importResult, let url = urls.first {
                service.transcribeFile(url: url)
            }
        }
    }

    // MARK: - Reprocess

    private func attemptReprocess() {
        // Check if transcription model is loaded
        guard appState.transcriptionService.isModelLoaded else {
            fileIsMissing = false
            reprocessAlertMessage = "No transcription model is loaded. Please download or activate a model in the Models tab first."
            showReprocessAlert = true
            return
        }

        // Check if file URL exists
        guard let fileURL = result.fileURL else {
            fileIsMissing = true
            reprocessAlertMessage = "The original file location is unknown. Would you like to locate the file manually?"
            showReprocessAlert = true
            return
        }

        // Check if file is still accessible
        let hasAccess = fileURL.startAccessingSecurityScopedResource()
        defer {
            if hasAccess { fileURL.stopAccessingSecurityScopedResource() }
        }

        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            fileIsMissing = true
            reprocessAlertMessage = "The file \"\(result.fileName)\" could not be found at its original location. It may have been moved or deleted.\n\nWould you like to locate the file manually?"
            showReprocessAlert = true
            return
        }

        service.transcribeFile(url: fileURL)
    }

    // MARK: - Export

    private func exportToFile(content: String, ext: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = (result.fileName as NSString).deletingPathExtension + "." + ext
        panel.allowedContentTypes = ext == "srt" ? [.init(filenameExtension: "srt")!] : [.plainText]

        if panel.runModal() == .OK, let url = panel.url {
            try? content.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}
