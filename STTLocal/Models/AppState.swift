import AVFoundation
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

        refreshPermissions(promptForAccessibility: true)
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
                transcriptionService.resetModelState()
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
        recordingState = .processing

        Task {
            do {
                try await transcriptionService.startStreaming { text in
                    KeyboardSimulator.typeText(text)
                }
                recordingState = .recording
            } catch {
                refreshPermissions(promptForAccessibility: false)
                errorMessage = error.localizedDescription
                recordingState = .idle
            }
        }
    }

    private func stopRecording() {
        recordingState = .processing
        Task {
            let result = await transcriptionService.stopStreaming()
            if !result.finalText.isEmpty {
                KeyboardSimulator.typeText(result.finalText)
            }
            recordingState = .idle
        }
    }

    private func loadSavedModel(_ model: ModelInfo) async {
        do {
            try await transcriptionService.loadExistingModel(variant: model)
            needsModelSetup = false
        } catch {
            // Model files may need re-download
            transcriptionService.resetModelState()
            needsModelSetup = true
        }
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
        case .processing: return "Starting..."
        }
    }
}
