@preconcurrency import AVFoundation
import Foundation

@MainActor
final class AudioFileService: ObservableObject {
    @Published var isRecording = false
    @Published var recordingDuration: TimeInterval = 0

    private var audioEngine: AVAudioEngine?
    private var outputFile: AVAudioFile?
    private var recordingURL: URL?
    private var recordingTimer: Timer?

    private static var recordingsDir: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("STTLocal/Recordings", isDirectory: true)
    }

    private static let videoContainerExtensions: Set<String> = [
        "mp4", "mov", "m4v",
    ]

    private struct SendableExportSession: @unchecked Sendable {
        let session: AVAssetExportSession
    }

    struct AudioData {
        let samples: [Float]
        let duration: Float
    }

    func loadAudio(from url: URL) async throws -> AudioData {
        do {
            return try await loadAudioWithAVAudioFile(from: url)
        } catch let primaryError {
            // Fallback path: remux/transcode to M4A through AVAssetExportSession.
            // This helps with files that AVAudioFile cannot decode directly (common with some .m4a variants).
            do {
                let extractedURL = try await extractAudioTrack(from: url)
                defer { try? FileManager.default.removeItem(at: extractedURL) }
                return try await loadAudioWithAVAudioFile(from: extractedURL)
            } catch let fallbackError {
                if Self.isCoreAudioUnspecifiedError(primaryError) || Self.isCoreAudioUnspecifiedError(fallbackError) {
                    throw AudioFileError.unsupportedOrCorruptMedia
                }
                if Self.videoContainerExtensions.contains(url.pathExtension.lowercased()) {
                    throw AudioFileError.audioExtractionFailed
                }
                throw primaryError
            }
        }
    }

    private static func isCoreAudioUnspecifiedError(_ error: Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == "com.apple.coreaudio.avaudio" && nsError.code == 2_003_334_207
    }

    private func loadAudioWithAVAudioFile(from url: URL) async throws -> AudioData {
        return try await Task.detached {
            let audioFile = try AVAudioFile(forReading: url)
            let originalFormat = audioFile.processingFormat
            let frameCount = AVAudioFrameCount(audioFile.length)

            let targetSampleRate: Double = 16000
            guard let targetFormat = AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: targetSampleRate,
                channels: 1,
                interleaved: false
            ) else {
                throw AudioFileError.invalidFormat
            }

            // Fast path: only when data is already non-interleaved Float32 mono at 16kHz
            let isDirectFloatRead =
                originalFormat.sampleRate == targetSampleRate &&
                originalFormat.channelCount == 1 &&
                originalFormat.commonFormat == .pcmFormatFloat32 &&
                !originalFormat.isInterleaved

            if isDirectFloatRead {
                guard let buffer = AVAudioPCMBuffer(pcmFormat: originalFormat, frameCapacity: frameCount) else {
                    throw AudioFileError.bufferCreationFailed
                }
                try audioFile.read(into: buffer)
                guard let channelData = buffer.floatChannelData?[0] else {
                    throw AudioFileError.invalidFormat
                }
                let samples = Array(UnsafeBufferPointer(
                    start: channelData,
                    count: Int(buffer.frameLength)
                ))
                let duration = Float(samples.count) / Float(targetSampleRate)
                return AudioData(samples: samples, duration: duration)
            }

            // Read original audio
            guard let sourceBuffer = AVAudioPCMBuffer(pcmFormat: originalFormat, frameCapacity: frameCount) else {
                throw AudioFileError.bufferCreationFailed
            }
            try audioFile.read(into: sourceBuffer)

            // Convert to target format
            guard let converter = AVAudioConverter(from: originalFormat, to: targetFormat) else {
                throw AudioFileError.converterCreationFailed
            }

            let ratio = targetSampleRate / originalFormat.sampleRate
            let outputFrameCount = AVAudioFrameCount(Double(frameCount) * ratio)
            guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outputFrameCount) else {
                throw AudioFileError.bufferCreationFailed
            }

            var error: NSError?
            converter.convert(to: outputBuffer, error: &error) { _, outStatus in
                outStatus.pointee = .haveData
                return sourceBuffer
            }

            if let error { throw error }

            guard let channelData = outputBuffer.floatChannelData?[0] else {
                throw AudioFileError.invalidFormat
            }
            let samples = Array(UnsafeBufferPointer(
                start: channelData,
                count: Int(outputBuffer.frameLength)
            ))
            let duration = Float(samples.count) / Float(targetSampleRate)
            return AudioData(samples: samples, duration: duration)
        }.value
    }

    private func extractAudioTrack(from url: URL) async throws -> URL {
        let asset = AVURLAsset(url: url)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        guard !audioTracks.isEmpty else {
            throw AudioFileError.noAudioTrack
        }
        guard let exportSession = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw AudioFileError.audioExtractionFailed
        }
        let sessionBox = SendableExportSession(session: exportSession)

        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("sttlocal_audio_\(UUID().uuidString).m4a")
        sessionBox.session.outputURL = outputURL
        sessionBox.session.outputFileType = .m4a

        try await withUnsafeThrowingContinuation { (continuation: UnsafeContinuation<Void, Error>) in
            sessionBox.session.exportAsynchronously {
                switch sessionBox.session.status {
                case .completed:
                    continuation.resume()
                case .failed:
                    continuation.resume(throwing: sessionBox.session.error ?? AudioFileError.audioExtractionFailed)
                case .cancelled:
                    continuation.resume(throwing: CancellationError())
                default:
                    continuation.resume(throwing: AudioFileError.audioExtractionFailed)
                }
            }
        }

        return outputURL
    }

    func startRecordingToFile() throws -> URL {
        let dir = Self.recordingsDir
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let fileName = "recording_\(formatter.string(from: Date())).wav"
        let fileURL = dir.appendingPathComponent(fileName)

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)

        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 16000,
            channels: 1,
            interleaved: false
        ) else {
            throw AudioFileError.invalidFormat
        }

        // Write in 16kHz mono WAV format
        let outputFile = try AVAudioFile(
            forWriting: fileURL,
            settings: targetFormat.settings,
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        )

        guard let converter = AVAudioConverter(from: inputFormat, to: targetFormat) else {
            throw AudioFileError.converterCreationFailed
        }

        inputNode.installTap(onBus: 0, bufferSize: 4096, format: inputFormat) { buffer, _ in
            let ratio = 16000.0 / inputFormat.sampleRate
            let outputFrameCount = AVAudioFrameCount(Double(buffer.frameLength) * ratio)
            guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outputFrameCount) else { return }

            var error: NSError?
            converter.convert(to: outputBuffer, error: &error) { _, outStatus in
                outStatus.pointee = .haveData
                return buffer
            }

            if error == nil {
                try? outputFile.write(from: outputBuffer)
            }
        }

        try engine.start()

        self.audioEngine = engine
        self.outputFile = outputFile
        self.recordingURL = fileURL
        self.isRecording = true
        self.recordingDuration = 0

        recordingTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.recordingDuration += 0.1
            }
        }

        return fileURL
    }

    func stopRecording() -> URL? {
        recordingTimer?.invalidate()
        recordingTimer = nil

        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop()
        audioEngine = nil
        outputFile = nil
        isRecording = false

        let url = recordingURL
        recordingURL = nil
        return url
    }

    var formattedRecordingDuration: String {
        let totalSeconds = Int(recordingDuration)
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }
}

enum AudioFileError: LocalizedError {
    case invalidFormat
    case bufferCreationFailed
    case converterCreationFailed
    case noAudioTrack
    case audioExtractionFailed
    case unsupportedOrCorruptMedia

    var errorDescription: String? {
        switch self {
        case .invalidFormat: return "Invalid audio format."
        case .bufferCreationFailed: return "Failed to create audio buffer."
        case .converterCreationFailed: return "Failed to create audio converter."
        case .noAudioTrack: return "No audio track found in media file."
        case .audioExtractionFailed: return "Failed to extract audio from media file."
        case .unsupportedOrCorruptMedia:
            return "This audio file could not be decoded by macOS (unsupported or corrupted encoding). Re-export it as WAV (16 kHz mono) or AAC (.m4a) and try again."
        }
    }
}
