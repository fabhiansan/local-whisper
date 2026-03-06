import Foundation
import WhisperKit

@MainActor
final class TranscriptionService: ObservableObject {
    private var whisperKit: WhisperKit?
    private var isRecording = false

    @Published var isModelLoaded = false
    @Published var livePreviewText = ""

    private static var modelStorageDir: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("STTLocal/Models", isDirectory: true)
    }

    static func modelURL(for variant: ModelInfo) -> URL? {
        let fileManager = FileManager.default
        let storageDir = modelStorageDir

        let candidates = [
            storageDir
                .appendingPathComponent("models", isDirectory: true)
                .appendingPathComponent("argmaxinc", isDirectory: true)
                .appendingPathComponent("whisperkit-coreml", isDirectory: true)
                .appendingPathComponent(variant.rawValue, isDirectory: true),
            storageDir.appendingPathComponent(variant.rawValue, isDirectory: true),
        ]

        return candidates.first(where: { fileManager.fileExists(atPath: $0.path) })
    }

    func setupModel(variant: ModelInfo, progressCallback: @escaping (Double) -> Void) async throws {
        let storageDir = Self.modelStorageDir
        try FileManager.default.createDirectory(at: storageDir, withIntermediateDirectories: true)

        let modelURL = try await WhisperKit.download(
            variant: variant.downloadVariant,
            downloadBase: storageDir,
            from: "argmaxinc/whisperkit-coreml",
            progressCallback: { progress in
                Task { @MainActor in
                    progressCallback(progress.fractionCompleted)
                }
            }
        )

        let config = WhisperKitConfig(
            modelFolder: modelURL.path,
            load: true,
            download: false
        )
        let pipe = try await WhisperKit(config)
        self.whisperKit = pipe
        self.isModelLoaded = true
    }

    func loadExistingModel(variant: ModelInfo) async throws {
        guard let modelURL = Self.modelURL(for: variant) else {
            throw TranscriptionError.modelNotFound
        }

        let config = WhisperKitConfig(
            modelFolder: modelURL.path,
            load: true,
            download: false
        )
        let pipe = try await WhisperKit(config)
        self.whisperKit = pipe
        self.isModelLoaded = true
    }

    func startRecording() throws {
        guard let pipe = whisperKit else {
            throw TranscriptionError.modelNotLoaded
        }

        livePreviewText = "Listening..."
        isRecording = true

        try pipe.audioProcessor.startRecordingLive(callback: { _ in })
    }

    func stopRecordingAndTranscribe() async -> String {
        guard let pipe = whisperKit, isRecording else {
            isRecording = false
            livePreviewText = ""
            return ""
        }

        pipe.audioProcessor.stopRecording()
        isRecording = false

        let samples = Array(pipe.audioProcessor.audioSamples)
        guard !samples.isEmpty else {
            livePreviewText = ""
            return ""
        }

        livePreviewText = "Transcribing..."

        let options = DecodingOptions(
            language: "id",
            temperature: 0.0,
            skipSpecialTokens: true,
            withoutTimestamps: true,
            wordTimestamps: false
        )

        let results = await pipe.transcribe(audioArrays: [samples], decodeOptions: options)
        let text = results.compactMap { $0 }
            .flatMap { $0 }
            .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            .joined(separator: " ")

        livePreviewText = text.isEmpty ? "" : text
        return text
    }

    func transcribeAudioSamples(_ samples: [Float]) async throws -> [(text: String, start: Float, end: Float)] {
        guard let pipe = whisperKit else {
            throw TranscriptionError.modelNotLoaded
        }

        let options = DecodingOptions(
            language: "id",
            temperature: 0.0,
            skipSpecialTokens: true,
            withoutTimestamps: false,
            wordTimestamps: true
        )

        let results = await pipe.transcribe(audioArrays: [samples], decodeOptions: options)
        var segments: [(text: String, start: Float, end: Float)] = []

        for resultGroup in results.compactMap({ $0 }) {
            for result in resultGroup {
                let allWords = result.segments.compactMap(\.words).flatMap { $0 }
                if !allWords.isEmpty {
                    for word in allWords {
                        let wordText = word.word.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !wordText.isEmpty else { continue }
                        segments.append((text: wordText, start: word.start, end: word.end))
                    }
                } else {
                    for segment in result.segments {
                        let text = segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !text.isEmpty else { continue }
                        segments.append((text: text, start: segment.start, end: segment.end))
                    }
                }
            }
        }

        return segments
    }

    func resetModelState() {
        whisperKit = nil
        isModelLoaded = false
        isRecording = false
        livePreviewText = ""
    }
}

enum TranscriptionError: LocalizedError {
    case modelNotFound
    case modelNotLoaded

    var errorDescription: String? {
        switch self {
        case .modelNotFound: return "Model files not found on disk."
        case .modelNotLoaded: return "No model is loaded. Please download a model first."
        }
    }
}
