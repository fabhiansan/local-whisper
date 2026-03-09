import Foundation

struct SpeakerSegment: Identifiable, Codable {
    let id: UUID
    var speakerLabel: String
    var speakerID: Int
    var startTime: Float
    var endTime: Float
    var text: String

    init(speakerLabel: String, speakerID: Int, startTime: Float, endTime: Float, text: String) {
        self.id = UUID()
        self.speakerLabel = speakerLabel
        self.speakerID = speakerID
        self.startTime = startTime
        self.endTime = endTime
        self.text = text
    }

    var formattedTimeRange: String {
        "\(Self.formatTime(startTime)) - \(Self.formatTime(endTime))"
    }

    static func formatTime(_ seconds: Float) -> String {
        let totalSeconds = Int(seconds)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let secs = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }
}

struct FileTranscriptionResult: Identifiable, Codable, Hashable {
    static func == (lhs: FileTranscriptionResult, rhs: FileTranscriptionResult) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    let id: UUID
    let fileName: String
    let fileURL: URL?
    let date: Date
    let audioDuration: Float
    var segments: [SpeakerSegment]
    var speakerCount: Int

    init(fileName: String, fileURL: URL?, audioDuration: Float, segments: [SpeakerSegment], speakerCount: Int) {
        self.id = UUID()
        self.fileName = fileName
        self.fileURL = fileURL
        self.date = Date()
        self.audioDuration = audioDuration
        self.segments = segments
        self.speakerCount = speakerCount
    }

    init(id: UUID, fileName: String, fileURL: URL?, date: Date, audioDuration: Float, segments: [SpeakerSegment], speakerCount: Int) {
        self.id = id
        self.fileName = fileName
        self.fileURL = fileURL
        self.date = date
        self.audioDuration = audioDuration
        self.segments = segments
        self.speakerCount = speakerCount
    }

    var fullText: String {
        segments.map { $0.text }.joined(separator: " ")
    }

    var formattedDuration: String {
        SpeakerSegment.formatTime(audioDuration)
    }

    func exportAsText() -> String {
        segments.map { segment in
            "[\(segment.formattedTimeRange)] \(segment.speakerLabel): \(segment.text)"
        }.joined(separator: "\n\n")
    }

    func exportAsSRT() -> String {
        segments.enumerated().map { index, segment in
            let startSRT = srtTime(segment.startTime)
            let endSRT = srtTime(segment.endTime)
            return "\(index + 1)\n\(startSRT) --> \(endSRT)\n\(segment.speakerLabel): \(segment.text)"
        }.joined(separator: "\n\n")
    }

    private func srtTime(_ seconds: Float) -> String {
        let totalMs = Int(seconds * 1000)
        let hours = totalMs / 3_600_000
        let minutes = (totalMs % 3_600_000) / 60_000
        let secs = (totalMs % 60_000) / 1000
        let ms = totalMs % 1000
        return String(format: "%02d:%02d:%02d,%03d", hours, minutes, secs, ms)
    }
}

enum FileTranscriptionPhase: Equatable {
    case idle
    case loadingAudio
    case transcribing(progress: Double)
    case diarizing
    case merging
    case complete
    case failed(String)

    var description: String {
        switch self {
        case .idle: return "Ready"
        case .loadingAudio: return "Loading audio..."
        case .transcribing(let progress): return "Transcribing (\(Int(progress * 100))%)..."
        case .diarizing: return "Identifying speakers..."
        case .merging: return "Merging results..."
        case .complete: return "Complete"
        case .failed(let msg): return "Failed: \(msg)"
        }
    }

    var isProcessing: Bool {
        switch self {
        case .idle, .complete, .failed: return false
        default: return true
        }
    }
}
