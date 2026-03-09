import AVFoundation
import Combine
import Foundation
import SwiftUI

enum RecordingState {
    case idle
    case recording
    case processing
}

@MainActor
final class AppState: ObservableObject {
    @Published var recordingState: RecordingState = .idle
    @Published var needsModelSetup: Bool = true
    @Published var selectedModel: ModelInfo?
    @Published var downloadProgress: Double = 0
    @Published var isDownloading = false
    @Published var errorMessage: String?
    @Published var hasAccessibilityPermission = false
    @Published var hasMicrophonePermission = false
    @Published var showDashboard = false
    @Published var downloadedModels: Set<ModelInfo> = []
    @Published var livePreviewText: String = ""

    let transcriptionService = TranscriptionService()
    let hotKeyService = HotKeyService()
    let fileTranscriptionService = FileTranscriptionService()
    let diarizationService = DiarizationService()
    let audioFileService = AudioFileService()
    private var cancellables = Set<AnyCancellable>()

    static var modelStorageDir: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("STTLocal/Models", isDirectory: true)
    }

    static let selectedModelKey = "selectedModel"

    init() {
        transcriptionService.$livePreviewText
            .receive(on: RunLoop.main)
            .assign(to: &$livePreviewText)

        // Wire up file transcription service
        fileTranscriptionService.transcriptionService = transcriptionService
        fileTranscriptionService.diarizationService = diarizationService
        fileTranscriptionService.audioFileService = audioFileService

        if let savedModel = UserDefaults.standard.string(forKey: Self.selectedModelKey),
           let model = ModelInfo(rawValue: savedModel) {
            Task { await loadSavedModel(model) }
        }

        // Load diarization models if available
        if DiarizationService.modelsExist {
            Task { try? await diarizationService.loadModels() }
        }

        hotKeyService.register { [weak self] in
            Task { @MainActor [weak self] in
                self?.toggleRecording()
            }
        }

        fileTranscriptionService.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        audioFileService.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        diarizationService.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        refreshPermissions(promptForAccessibility: false)
        scanDownloadedModels()
    }

    func downloadModel(_ model: ModelInfo) {
        isDownloading = true
        downloadProgress = 0
        errorMessage = nil

        Task {
            do {
                try await transcriptionService.setupModel(variant: model) { [weak self] progress in
                    self?.downloadProgress = progress
                }
                selectedModel = model
                downloadedModels.insert(model)
                needsModelSetup = false
                isDownloading = false
                UserDefaults.standard.set(model.rawValue, forKey: Self.selectedModelKey)
            } catch {
                errorMessage = error.localizedDescription
                isDownloading = false
            }
        }
    }

    func toggleRecording() {
        switch recordingState {
        case .idle:
            startRecording()
        case .recording:
            stopRecording()
        case .processing:
            break
        }
    }

    private func startRecording() {
        refreshPermissions(promptForAccessibility: false)

        guard transcriptionService.isModelLoaded else {
            errorMessage = "No model loaded. Please download a model first."
            return
        }

        guard hasAccessibilityPermission else {
            errorMessage = "Accessibility permission is required to type into other apps."
            return
        }

        guard hasMicrophonePermission else {
            errorMessage = "Microphone permission is required to start transcription."
            return
        }

        errorMessage = nil

        do {
            try transcriptionService.startRecording()
            recordingState = .recording
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func stopRecording() {
        recordingState = .processing
        Task {
            let text = await transcriptionService.stopRecordingAndTranscribe()
            if !text.isEmpty {
                KeyboardSimulator.typeText(text)
            }
            recordingState = .idle
        }
    }

    private func loadSavedModel(_ model: ModelInfo) async {
        do {
            try await transcriptionService.loadExistingModel(variant: model)
            selectedModel = model
            downloadedModels.insert(model)
            needsModelSetup = false
        } catch {
            // Model files may need re-download
            transcriptionService.resetModelState()
            selectedModel = nil
            downloadedModels.remove(model)
            needsModelSetup = true
            UserDefaults.standard.removeObject(forKey: Self.selectedModelKey)
        }
    }

    func deleteModel(_ model: ModelInfo) {
        if let modelPath = TranscriptionService.modelURL(for: model) {
            try? FileManager.default.removeItem(at: modelPath)
        }
        downloadedModels.remove(model)

        if selectedModel == model {
            selectedModel = nil
            transcriptionService.resetModelState()
            needsModelSetup = true
            UserDefaults.standard.removeObject(forKey: Self.selectedModelKey)
        }
    }

    func activateModel(_ model: ModelInfo) {
        guard downloadedModels.contains(model) else { return }
        guard selectedModel != model else { return }

        errorMessage = nil
        transcriptionService.resetModelState()

        Task {
            do {
                try await transcriptionService.loadExistingModel(variant: model)
                selectedModel = model
                needsModelSetup = false
                UserDefaults.standard.set(model.rawValue, forKey: Self.selectedModelKey)
            } catch {
                errorMessage = error.localizedDescription
                needsModelSetup = selectedModel == nil
            }
        }
    }

    func scanDownloadedModels() {
        var found: Set<ModelInfo> = []
        for model in ModelInfo.allCases {
            if TranscriptionService.modelURL(for: model) != nil {
                found.insert(model)
            }
        }
        downloadedModels = found
    }

    func refreshPermissions(promptForAccessibility: Bool) {
        hasAccessibilityPermission = KeyboardSimulator.checkAccessibilityPermission(prompt: promptForAccessibility)
        hasMicrophonePermission = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }

    var statusIcon: String {
        switch recordingState {
        case .idle: return "mic.slash"
        case .recording: return "mic.fill"
        case .processing: return "waveform"
        }
    }

    var statusText: String {
        switch recordingState {
        case .idle: return "Idle"
        case .recording: return "Recording..."
        case .processing: return "Stopping..."
        }
    }
}
