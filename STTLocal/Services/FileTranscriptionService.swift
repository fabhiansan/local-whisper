import Foundation

@MainActor
final class FileTranscriptionService: ObservableObject {
    @Published var phase: FileTranscriptionPhase = .idle
    @Published var currentResult: FileTranscriptionResult?
    @Published var results: [FileTranscriptionResult] = []

    var transcriptionService: TranscriptionService?
    var diarizationService: DiarizationService?
    var audioFileService: AudioFileService?

    private var transcriptionTask: Task<Void, Never>?

    private static var historyURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("STTLocal/transcription_history.json")
    }

    init() {
        loadHistory()
    }

    func transcribeFile(url: URL) {
        cancel()

        transcriptionTask = Task {
            do {
                let result = try await runPipeline(url: url)
                self.currentResult = result
                self.results.insert(result, at: 0)
                self.phase = .complete
                saveHistory()
            } catch is CancellationError {
                self.phase = .idle
            } catch {
                self.phase = .failed(error.localizedDescription)
            }
        }
    }

    func cancel() {
        transcriptionTask?.cancel()
        transcriptionTask = nil
        phase = .idle
    }

    // MARK: - Pipeline

    private func runPipeline(url: URL) async throws -> FileTranscriptionResult {
        guard let audioService = audioFileService, let transcription = transcriptionService else {
            throw FileTranscriptionError.serviceNotConfigured
        }

        // Phase 1: Load audio
        phase = .loadingAudio
        let audioData = try await audioService.loadAudio(from: url)
        try Task.checkCancellation()

        // Phase 2: Transcribe with WhisperKit
        phase = .transcribing(progress: 0)
        let wordSegments = try await transcription.transcribeAudioSamples(audioData.samples)
        try Task.checkCancellation()

        // Phase 3: Diarize (if models available)
        var speakerRegions: [(speakerID: Int, startTime: Float, endTime: Float)] = []
        if let diarization = diarizationService, diarization.isModelLoaded {
            phase = .diarizing
            speakerRegions = try await diarization.diarize(audioSamples: audioData.samples)
            try Task.checkCancellation()
        }

        // Phase 4: Merge
        phase = .merging
        let segments = mergeTranscriptionWithDiarization(
            words: wordSegments,
            speakers: speakerRegions
        )

        let speakerCount = Set(segments.map { $0.speakerID }).count
        let fileName = url.lastPathComponent

        return FileTranscriptionResult(
            fileName: fileName,
            fileURL: url,
            audioDuration: audioData.duration,
            segments: segments,
            speakerCount: max(speakerCount, 1)
        )
    }

    // MARK: - Merge Logic

    private func mergeTranscriptionWithDiarization(
        words: [(text: String, start: Float, end: Float)],
        speakers: [(speakerID: Int, startTime: Float, endTime: Float)]
    ) -> [SpeakerSegment] {
        guard !words.isEmpty else { return [] }

        // If no diarization data, put everything under "Speaker 1"
        if speakers.isEmpty {
            return mergeWordsIntoSegments(words: words, speakerID: 0)
        }

        // Assign each word to the speaker whose region overlaps most
        var wordSpeakers: [(text: String, start: Float, end: Float, speakerID: Int)] = []
        for word in words {
            let wordMid = (word.start + word.end) / 2
            var bestSpeaker = 0
            var bestOverlap: Float = -1

            for region in speakers {
                if wordMid >= region.startTime && wordMid <= region.endTime {
                    let overlap = min(word.end, region.endTime) - max(word.start, region.startTime)
                    if overlap > bestOverlap {
                        bestOverlap = overlap
                        bestSpeaker = region.speakerID
                    }
                }
            }

            wordSpeakers.append((text: word.text, start: word.start, end: word.end, speakerID: bestSpeaker))
        }

        // Group consecutive words by speaker into segments
        var segments: [SpeakerSegment] = []
        var currentWords: [String] = []
        var currentSpeaker = wordSpeakers[0].speakerID
        var segmentStart = wordSpeakers[0].start
        var segmentEnd = wordSpeakers[0].end

        for ws in wordSpeakers {
            if ws.speakerID == currentSpeaker {
                currentWords.append(ws.text)
                segmentEnd = ws.end
            } else {
                // Flush current segment
                segments.append(SpeakerSegment(
                    speakerLabel: "Speaker \(currentSpeaker + 1)",
                    speakerID: currentSpeaker,
                    startTime: segmentStart,
                    endTime: segmentEnd,
                    text: currentWords.joined(separator: " ")
                ))
                currentWords = [ws.text]
                currentSpeaker = ws.speakerID
                segmentStart = ws.start
                segmentEnd = ws.end
            }
        }

        // Flush last segment
        if !currentWords.isEmpty {
            segments.append(SpeakerSegment(
                speakerLabel: "Speaker \(currentSpeaker + 1)",
                speakerID: currentSpeaker,
                startTime: segmentStart,
                endTime: segmentEnd,
                text: currentWords.joined(separator: " ")
            ))
        }

        return segments
    }

    private func mergeWordsIntoSegments(words: [(text: String, start: Float, end: Float)], speakerID: Int) -> [SpeakerSegment] {
        // Group words into ~30 second segments
        var segments: [SpeakerSegment] = []
        var currentWords: [String] = []
        var segmentStart: Float = words.first?.start ?? 0
        var segmentEnd: Float = 0

        for word in words {
            currentWords.append(word.text)
            segmentEnd = word.end

            if (segmentEnd - segmentStart) >= 30.0 {
                segments.append(SpeakerSegment(
                    speakerLabel: "Speaker 1",
                    speakerID: speakerID,
                    startTime: segmentStart,
                    endTime: segmentEnd,
                    text: currentWords.joined(separator: " ")
                ))
                currentWords = []
                segmentStart = segmentEnd
            }
        }

        if !currentWords.isEmpty {
            segments.append(SpeakerSegment(
                speakerLabel: "Speaker 1",
                speakerID: speakerID,
                startTime: segmentStart,
                endTime: segmentEnd,
                text: currentWords.joined(separator: " ")
            ))
        }

        return segments
    }

    // MARK: - History Persistence

    private func saveHistory() {
        let maxHistory = 50
        let toSave = Array(results.prefix(maxHistory))
        if let data = try? JSONEncoder().encode(toSave) {
            let dir = Self.historyURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? data.write(to: Self.historyURL)
        }
    }

    private func loadHistory() {
        guard let data = try? Data(contentsOf: Self.historyURL),
              let history = try? JSONDecoder().decode([FileTranscriptionResult].self, from: data) else { return }
        results = history
    }

    func deleteResult(_ result: FileTranscriptionResult) {
        results.removeAll { $0.id == result.id }
        if currentResult?.id == result.id {
            currentResult = nil
        }
        saveHistory()
    }
}

enum FileTranscriptionError: LocalizedError {
    case serviceNotConfigured

    var errorDescription: String? {
        switch self {
        case .serviceNotConfigured: return "Transcription services are not properly configured."
        }
    }
}
