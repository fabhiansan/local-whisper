import SwiftUI

struct SpeakerSegmentRow: View {
    let segment: SpeakerSegment
    let color: Color

    static func color(for speakerID: Int) -> Color {
        StudioSpeakerColors.color(for: speakerID)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Rectangle()
                .fill(color)
                .frame(width: 3)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(segment.speakerLabel)
                        .font(StudioFont.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(color)

                    Text(segment.formattedTimeRange)
                        .font(StudioFont.captionMono)
                        .foregroundStyle(Color.textSecondary)
                }

                Text(segment.text)
                    .font(.body)
                    .foregroundStyle(Color.textPrimary)
                    .textSelection(.enabled)
            }
        }
        .padding(.vertical, StudioSpacing.sm)
    }
}
