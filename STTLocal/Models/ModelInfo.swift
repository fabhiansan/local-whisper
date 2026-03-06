import Foundation

enum ModelInfo: String, CaseIterable, Identifiable, Codable {
    case small = "openai_whisper-small"
    case medium = "openai_whisper-medium"
    case largev3Turbo = "openai_whisper-large-v3_turbo"
    case largev3 = "openai_whisper-large-v3"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .small: return "Small"
        case .medium: return "Medium"
        case .largev3Turbo: return "Large V3 Turbo"
        case .largev3: return "Large V3"
        }
    }

    var sizeDescription: String {
        switch self {
        case .small: return "~700 MB"
        case .medium: return "~2 GB"
        case .largev3Turbo: return "~2 GB"
        case .largev3: return "~4 GB"
        }
    }

    var description: String {
        switch self {
        case .small: return "Fast, lower accuracy"
        case .medium: return "Balanced speed and accuracy"
        case .largev3Turbo: return "High accuracy, optimized speed"
        case .largev3: return "Highest accuracy, slower"
        }
    }

    /// WhisperKit download variant name (without the "openai_whisper-" prefix)
    var downloadVariant: String {
        switch self {
        case .small: return "small"
        case .medium: return "medium"
        case .largev3Turbo: return "large-v3_turbo"
        case .largev3: return "large-v3"
        }
    }
}
