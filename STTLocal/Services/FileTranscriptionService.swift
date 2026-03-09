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

    init() {
        loadHistory()
    }

    func transcribeFile(url: URL) {
        transcriptionTask?.cancel()
        transcriptionTask = nil

        let task = Task {
            do {
                let result = try await runPipeline(url: url)
                guard !Task.isCancelled else { return }
                self.currentResult = result
                self.results.insert(result, at: 0)
                self.phase = .complete
                saveHistory()
            } catch is CancellationError {
                // Only reset phase if this task is still the active one
            } catch {
                guard !Task.isCancelled else { return }
                self.phase = .failed(error.localizedDescription)
            }
        }
        transcriptionTask = task
        phase = .loadingAudio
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
        let hasSecurityScope = url.startAccessingSecurityScopedResource()
        defer {
            if hasSecurityScope {
                url.stopAccessingSecurityScopedResource()
            }
        }

        // Phase 1: Load audio
        phase = .loadingAudio
        let audioData = try await audioService.loadAudio(from: url)
        try Task.checkCancellation()

        // Phase 2: Transcribe with WhisperKit
        let initialProgress = 0.01
        phase = .transcribing(progress: initialProgress)

        // Keep the UI moving while waiting for the first timestamp callback from Whisper.
        let heartbeatTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard let self else { return }
                guard case .transcribing(let current) = self.phase else { return }
                guard current < 0.15 else { continue }
                self.phase = .transcribing(progress: min(current + 0.01, 0.15))
            }
        }
        defer { heartbeatTask.cancel() }

        let wordSegments = try await transcription.transcribeAudioSamples(audioData.samples) { [weak self] progress in
            guard let self else { return }
            let normalized = max(progress, initialProgress)
            guard case .transcribing(let current) = self.phase else {
                self.phase = .transcribing(progress: normalized)
                return
            }
            if normalized > current {
                self.phase = .transcribing(progress: normalized)
            }
        }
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
        let maxHistory = TranscriptionHistoryStore.maxDefaultHistory
        let toSave = Array(results.prefix(maxHistory))

        if results.count > maxHistory {
            results = toSave
        }

        for result in toSave {
            TranscriptionHistoryStore.upsert(result)
        }
        TranscriptionHistoryStore.prune(keeping: maxHistory)
    }

    private func loadHistory() {
        results = TranscriptionHistoryStore.loadHistory()
    }

    func deleteResult(_ result: FileTranscriptionResult) {
        results.removeAll { $0.id == result.id }
        if currentResult?.id == result.id {
            currentResult = nil
        }
        TranscriptionHistoryStore.delete(id: result.id)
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
