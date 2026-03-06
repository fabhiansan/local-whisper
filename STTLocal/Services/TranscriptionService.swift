import Foundation
import WhisperKit

@MainActor
final class TranscriptionService: ObservableObject {
    struct StreamingResult {
        let didStart: Bool
        let finalText: String
    }

    private var whisperKit: WhisperKit?
    private var audioStreamTranscriber: AudioStreamTranscriber?
    private var lastConfirmedCount = 0
    private var confirmedText = ""
    private var pendingTailText = ""

    @Published var isModelLoaded = false
    @Published var currentText = ""

    private static var modelStorageDir: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("STTLocal/Models", isDirectory: true)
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
        let storageDir = Self.modelStorageDir
        let modelPath = storageDir.appendingPathComponent(variant.rawValue).path

        guard FileManager.default.fileExists(atPath: modelPath) else {
            throw TranscriptionError.modelNotFound
        }

        let config = WhisperKitConfig(
            modelFolder: modelPath,
            load: true,
            download: false
        )
        let pipe = try await WhisperKit(config)
        self.whisperKit = pipe
        self.isModelLoaded = true
    }

    func startStreaming(onNewText: @escaping (String) -> Void) async throws {
        guard let pipe = whisperKit,
              let tokenizer = pipe.tokenizer else {
            throw TranscriptionError.modelNotLoaded
        }

        lastConfirmedCount = 0
        confirmedText = ""
        pendingTailText = ""
        currentText = ""

        let transcriber = AudioStreamTranscriber(
            audioEncoder: pipe.audioEncoder,
            featureExtractor: pipe.featureExtractor,
            segmentSeeker: pipe.segmentSeeker,
            textDecoder: pipe.textDecoder,
            tokenizer: tokenizer,
            audioProcessor: pipe.audioProcessor,
            decodingOptions: DecodingOptions(
                language: "id",
                temperature: 0.0,
                wordTimestamps: false
            ),
            requiredSegmentsForConfirmation: 2,
            useVAD: true
        ) { [weak self] oldState, newState in
            Task { @MainActor [weak self] in
                guard let self else { return }

                // Update speculative text for preview
                self.currentText = newState.currentText

                // Only type newly confirmed segments
                let confirmedSegments = newState.confirmedSegments
                if confirmedSegments.count > self.lastConfirmedCount {
                    let newSegments = confirmedSegments[self.lastConfirmedCount...]
                    let newText = newSegments.map { $0.text }.joined()
                    self.lastConfirmedCount = confirmedSegments.count
                    if !newText.isEmpty {
                        self.confirmedText += newText
                        onNewText(newText)
                    }
                }

                let tailSegments = newState.unconfirmedSegments
                self.pendingTailText = tailSegments.map(\.text).joined()
            }
        }

        self.audioStreamTranscriber = transcriber
        try await transcriber.startStreamTranscription()

        if audioStreamTranscriber == nil {
            currentText = ""
            pendingTailText = ""
        }
    }

    func stopStreaming() async -> StreamingResult {
        let transcriber = audioStreamTranscriber
        audioStreamTranscriber = nil
        let didStart = transcriber != nil

        await transcriber?.stopStreamTranscription()

        let finalText = finalizedText()
        resetStreamingState()
        return StreamingResult(didStart: didStart, finalText: finalText)
    }

    func resetModelState() {
        whisperKit = nil
        isModelLoaded = false
        resetStreamingState()
    }

    private func finalizedText() -> String {
        if pendingTailText.isEmpty {
            return ""
        }

        if confirmedText.hasSuffix(pendingTailText) {
            return ""
        }

        return pendingTailText
    }

    private func resetStreamingState() {
        currentText = ""
        lastConfirmedCount = 0
        confirmedText = ""
        pendingTailText = ""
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
