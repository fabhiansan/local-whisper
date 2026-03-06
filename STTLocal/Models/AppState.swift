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

    let transcriptionService = TranscriptionService()
    let hotKeyService = HotKeyService()

    private static let selectedModelKey = "selectedModel"

    init() {
        if let savedModel = UserDefaults.standard.string(forKey: Self.selectedModelKey),
           let model = ModelInfo(rawValue: savedModel) {
            selectedModel = model
            needsModelSetup = false
            Task { await loadSavedModel(model) }
        }

        hotKeyService.register { [weak self] in
            Task { @MainActor [weak self] in
                self?.toggleRecording()
            }
        }

        hasAccessibilityPermission = KeyboardSimulator.checkAccessibilityPermission()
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
        guard transcriptionService.isModelLoaded else {
            errorMessage = "No model loaded. Please download a model first."
            return
        }

        recordingState = .recording
        errorMessage = nil

        Task {
            do {
                try await transcriptionService.startStreaming { text in
                    KeyboardSimulator.typeText(text)
                }
            } catch {
                errorMessage = error.localizedDescription
                recordingState = .idle
            }
        }
    }

    private func stopRecording() {
        transcriptionService.stopStreaming()
        recordingState = .idle
    }

    private func loadSavedModel(_ model: ModelInfo) async {
        do {
            try await transcriptionService.setupModel(variant: model) { _ in }
        } catch {
            // Model files may need re-download
            needsModelSetup = true
        }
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
        case .processing: return "Processing..."
        }
    }
}
