import AVFoundation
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

    struct AudioData {
        let samples: [Float]
        let duration: Float
    }

    func loadAudio(from url: URL) async throws -> AudioData {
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

    var errorDescription: String? {
        switch self {
        case .invalidFormat: return "Invalid audio format."
        case .bufferCreationFailed: return "Failed to create audio buffer."
        case .converterCreationFailed: return "Failed to create audio converter."
        }
    }
}
