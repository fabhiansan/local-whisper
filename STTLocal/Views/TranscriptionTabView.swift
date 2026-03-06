import SwiftUI
import UniformTypeIdentifiers

struct TranscriptionTabView: View {
    @EnvironmentObject var appState: AppState

    @State private var showFileImporter = false

    private var service: FileTranscriptionService {
        appState.fileTranscriptionService
    }

    private var audioService: AudioFileService {
        appState.audioFileService
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                // Input Section
                GroupBox {
                    VStack(spacing: 16) {
                        // Drag & Drop Zone
                        AudioDropZone { url in
                            service.transcribeFile(url: url)
                        }

                        HStack(spacing: 12) {
                            // Import Button
                            Button {
                                showFileImporter = true
                            } label: {
                                Label("Import Audio File", systemImage: "doc.badge.plus")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                            .disabled(service.phase.isProcessing)

                            // Record Button
                            Button {
                                toggleRecording()
                            } label: {
                                if audioService.isRecording {
                                    Label("Stop (\(audioService.formattedRecordingDuration))", systemImage: "stop.circle.fill")
                                        .frame(maxWidth: .infinity)
                                } else {
                                    Label("Record Audio", systemImage: "record.circle")
                                        .frame(maxWidth: .infinity)
                                }
                            }
                            .buttonStyle(.bordered)
                            .tint(audioService.isRecording ? .red : nil)
                            .controlSize(.large)
                            .disabled(service.phase.isProcessing && !audioService.isRecording)
                        }
                    }
                    .padding(.vertical, 4)
                } label: {
                    Label("Input", systemImage: "waveform")
                }

                // Diarization Status Banner
                if !appState.diarizationService.isModelLoaded {
                    GroupBox {
                        HStack {
                            Image(systemName: "person.2.slash")
                                .foregroundStyle(.orange)
                            Text("Speaker detection unavailable. Set up diarization models in Settings.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                            Spacer()
                        }
                    }
                }

                // Progress Section
                if service.phase.isProcessing {
                    GroupBox {
                        VStack(spacing: 12) {
                            if case .transcribing(let progress) = service.phase {
                                ProgressView(value: progress)
                            } else {
                                ProgressView()
                                    .controlSize(.small)
                            }

                            Text(service.phase.description)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)

                            Button("Cancel") {
                                service.cancel()
                            }
                            .controlSize(.small)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                    } label: {
                        Label("Processing", systemImage: "gear.badge")
                    }
                }

                // Results Section
                if let result = service.currentResult, service.phase == .complete {
                    resultsView(result)
                }

                // History Section
                if !service.results.isEmpty {
                    GroupBox {
                        VStack(spacing: 8) {
                            ForEach(service.results.prefix(10)) { result in
                                Button {
                                    service.currentResult = result
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(result.fileName)
                                                .font(.subheadline)
                                                .fontWeight(.medium)
                                            Text("\(result.formattedDuration) - \(result.speakerCount) speaker(s) - \(result.date.formatted(.relative(presentation: .named)))")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.caption)
                                            .foregroundStyle(.tertiary)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if result.id != service.results.prefix(10).last?.id {
                                    Divider()
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    } label: {
                        Label("Recent Transcriptions", systemImage: "clock")
                    }
                }
            }
            .padding(24)
        }
        .navigationTitle("Transcription")
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.audio, .mpeg4Audio, .wav, .mp3, .aiff],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                service.transcribeFile(url: url)
            }
        }
    }

    // MARK: - Results View

    @ViewBuilder
    private func resultsView(_ result: FileTranscriptionResult) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                // Header
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(result.fileName)
                            .font(.headline)
                        Text("\(result.formattedDuration) - \(result.speakerCount) speaker(s)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()

                    // Export buttons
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
                            exportToFile(content: result.exportAsText(), fileName: result.fileName, ext: "txt")
                        }
                        Button("Export as SRT") {
                            exportToFile(content: result.exportAsSRT(), fileName: result.fileName, ext: "srt")
                        }
                    } label: {
                        Label("Export", systemImage: "square.and.arrow.up")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                Divider()

                // Speaker Legend
                if result.speakerCount > 1 {
                    HStack(spacing: 12) {
                        ForEach(0..<result.speakerCount, id: \.self) { id in
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(SpeakerSegmentRow.color(for: id))
                                    .frame(width: 8, height: 8)
                                Text("Speaker \(id + 1)")
                                    .font(.caption)
                            }
                        }
                    }
                    .padding(.bottom, 4)
                }

                // Segments
                ForEach(result.segments) { segment in
                    SpeakerSegmentRow(
                        segment: segment,
                        color: SpeakerSegmentRow.color(for: segment.speakerID)
                    )
                    if segment.id != result.segments.last?.id {
                        Divider()
                    }
                }
            }
            .padding(.vertical, 4)
        } label: {
            Label("Transcription Result", systemImage: "doc.text")
        }
    }

    // MARK: - Actions

    private func toggleRecording() {
        if audioService.isRecording {
            if let url = audioService.stopRecording() {
                service.transcribeFile(url: url)
            }
        } else {
            do {
                _ = try audioService.startRecordingToFile()
            } catch {
                appState.errorMessage = error.localizedDescription
            }
        }
    }

    private func exportToFile(content: String, fileName: String, ext: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = (fileName as NSString).deletingPathExtension + "." + ext
        panel.allowedContentTypes = ext == "srt" ? [.init(filenameExtension: "srt")!] : [.plainText]

        if panel.runModal() == .OK, let url = panel.url {
            try? content.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}
