import SwiftUI

struct SpeakerSegmentRow: View {
    let segment: SpeakerSegment
    let color: Color

    static let speakerColors: [Color] = [
        .blue, .green, .orange, .purple, .red, .teal, .pink, .indigo
    ]

    static func color(for speakerID: Int) -> Color {
        speakerColors[speakerID % speakerColors.count]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)

                Text(segment.speakerLabel)
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(color)

                Text(segment.formattedTimeRange)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fontDesign(.monospaced)
            }

            Text(segment.text)
                .font(.body)
                .textSelection(.enabled)
        }
        .padding(.vertical, 4)
    }
}
