import SwiftUI
import UniformTypeIdentifiers

struct TranscriptionTabView: View {
    @EnvironmentObject var appState: AppState

    @State private var showFileImporter = false
    @State private var navigationPath = NavigationPath()

    private var service: FileTranscriptionService {
        appState.fileTranscriptionService
    }

    private var audioService: AudioFileService {
        appState.audioFileService
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            ScrollView {
                VStack(spacing: 20) {
                    inputSection
                    diarizationBanner
                    progressSection
                    errorSection
                    historySection
                }
                .padding(24)
            }
            .scrollContentBackground(.hidden)
            .background(Color.surfaceBase)
            .navigationTitle("Transcription")
            .navigationDestination(for: FileTranscriptionResult.self) { result in
                TranscriptionResultView(result: result)
                    .environmentObject(appState)
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.audio, .mpeg4Audio, .mpeg4Movie, .movie, .wav, .mp3, .aiff],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    service.transcribeFile(url: url)
                }
            }
            .onChange(of: service.phase) { _, newPhase in
                if case .complete = newPhase, let result = service.currentResult {
                    navigationPath = NavigationPath()
                    navigationPath.append(result)
                }
            }
        }
    }

    // MARK: - Sections

    @ViewBuilder
    private var inputSection: some View {
        StudioCard(title: "Input", icon: "waveform") {
            VStack(spacing: 16) {
                AudioDropZone { url in
                    service.transcribeFile(url: url)
                }

                HStack(spacing: 12) {
                    StudioButton(title: "Import Audio File", icon: "doc.badge.plus", style: .secondary, fullWidth: true, disabled: service.phase.isProcessing) {
                        showFileImporter = true
                    }

                    StudioButton(
                        title: audioService.isRecording ? "Stop (\(audioService.formattedRecordingDuration))" : "Record Audio",
                        icon: audioService.isRecording ? "stop.circle.fill" : "record.circle",
                        style: .primary,
                        isDestructive: audioService.isRecording,
                        fullWidth: true,
                        disabled: service.phase.isProcessing && !audioService.isRecording
                    ) {
                        toggleRecording()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var diarizationBanner: some View {
        if !appState.diarizationService.isModelLoaded {
            StudioCard {
                HStack {
                    Image(systemName: "person.2.slash")
                        .foregroundStyle(Color.studioAmber)
                    Text("Speaker detection unavailable. Set up diarization models in Settings.")
                        .font(StudioFont.subhead)
                        .foregroundStyle(Color.textSecondary)
                    Spacer()
                }
            }
        }
    }

    @ViewBuilder
    private var progressSection: some View {
        if service.phase.isProcessing {
            StudioCard(title: "Processing", icon: "gear.badge") {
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
    }

    @ViewBuilder
    private var errorSection: some View {
        if case .failed(let message) = service.phase {
            StudioCard {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.studioRed)
                    Text(message)
                        .font(StudioFont.subhead)
                        .foregroundStyle(Color.studioRed)
                    Spacer()
                    StudioButton(title: "Dismiss", style: .ghost) {
                        service.phase = .idle
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var historySection: some View {
        if !service.results.isEmpty {
            StudioCard(title: "Recent Transcriptions", icon: "clock") {
                VStack(spacing: 8) {
                    let items = Array(service.results.prefix(10))
                    ForEach(items) { result in
                        historyRow(result)
                        if result.id != items.last?.id {
                            StudioDivider()
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func historyRow(_ result: FileTranscriptionResult) -> some View {
        Button {
            navigationPath.append(result)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(result.fileName)
                        .font(StudioFont.subhead)
                        .foregroundStyle(Color.textPrimary)
                        .fontWeight(.medium)
                    Text("\(result.formattedDuration) \u{2022} \(result.speakerCount) speaker(s) \u{2022} \(result.date.formatted(.relative(presentation: .named)))")
                        .font(StudioFont.captionMono)
                        .foregroundStyle(Color.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(Color.textSecondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
}
