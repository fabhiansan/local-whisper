import SwiftUI

// MARK: - Color Tokens

extension Color {
    // Surfaces
    static let surfaceBase    = Color(red: 0x1C/255, green: 0x1A/255, blue: 0x18/255)
    static let surfaceRaised  = Color(red: 0x25/255, green: 0x22/255, blue: 0x20/255)
    static let surfaceOverlay = Color(red: 0x2E/255, green: 0x2B/255, blue: 0x28/255)

    // Accent
    static let studioAmber       = Color(red: 0xE8/255, green: 0xA8/255, blue: 0x49/255)
    static let studioAmberSubtle = Color(red: 0xE8/255, green: 0xA8/255, blue: 0x49/255).opacity(0.125)

    // Text
    static let textPrimary   = Color(red: 0xF0/255, green: 0xEB/255, blue: 0xE3/255)
    static let textSecondary = Color(red: 0x9B/255, green: 0x95/255, blue: 0x90/255)

    // Semantic
    static let borderWhisper = Color.white.opacity(0.063)
    static let studioRed     = Color(red: 0xE8/255, green: 0x5D/255, blue: 0x4A/255)
}

// MARK: - Typography

enum StudioFont {
    static let heading     = Font.system(.title2, design: .rounded).weight(.semibold)
    static let heading3    = Font.system(.title3, design: .rounded).weight(.medium)
    static let body        = Font.system(.body)
    static let subhead     = Font.system(.subheadline)
    static let caption     = Font.system(.caption)
    static let captionMono = Font.system(.caption, design: .monospaced)
    static let mono        = Font.system(.body, design: .monospaced)
    static let badge       = Font.system(.caption2).weight(.semibold)
}

// MARK: - Spacing

enum StudioSpacing {
    static let xs:  CGFloat = 4
    static let sm:  CGFloat = 8
    static let md:  CGFloat = 16
    static let lg:  CGFloat = 24
    static let xl:  CGFloat = 32
    static let xxl: CGFloat = 48
}

// MARK: - Studio Card

struct StudioCard<Content: View>: View {
    var title: String? = nil
    var icon: String? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.md) {
            if let title {
                HStack(spacing: 6) {
                    if let icon {
                        Image(systemName: icon)
                            .foregroundStyle(Color.studioAmber)
                            .font(.subheadline)
                    }
                    Text(title)
                        .font(StudioFont.caption)
                        .foregroundStyle(Color.textSecondary)
                        .textCase(.uppercase)
                        .tracking(0.5)
                }
            }
            content()
        }
        .padding(StudioSpacing.md)
        .background(Color.surfaceRaised)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.borderWhisper, lineWidth: 1)
        )
    }
}

// MARK: - Studio Button

struct StudioButton: View {
    let title: String
    var icon: String? = nil
    var style: Style = .primary
    var isDestructive: Bool = false
    var fullWidth: Bool = false
    var disabled: Bool = false
    let action: () -> Void

    enum Style { case primary, secondary, ghost }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }
            .font(StudioFont.subhead.weight(.medium))
            .padding(.horizontal, StudioSpacing.md)
            .padding(.vertical, StudioSpacing.sm)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .foregroundStyle(foregroundColor)
            .background(backgroundColor, in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(borderColor, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
    }

    private var foregroundColor: Color {
        if isDestructive { return .white }
        switch style {
        case .primary: return Color.surfaceBase
        case .secondary: return Color.textPrimary
        case .ghost: return Color.textSecondary
        }
    }

    private var backgroundColor: Color {
        if isDestructive { return Color.studioRed }
        switch style {
        case .primary: return Color.studioAmber
        case .secondary: return Color.surfaceOverlay
        case .ghost: return .clear
        }
    }

    private var borderColor: Color {
        if isDestructive { return Color.studioRed }
        switch style {
        case .primary: return .clear
        case .secondary: return Color.borderWhisper
        case .ghost: return .clear
        }
    }
}

// MARK: - Status Badge

struct StatusBadge: View {
    let text: String
    var color: Color = .studioAmber

    var body: some View {
        Text(text)
            .font(StudioFont.badge)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(color)
            .background(color.opacity(0.15), in: Capsule())
    }
}

// MARK: - Voice Pulse View

struct VoicePulseView: View {
    let isActive: Bool
    @State private var animating = false

    var body: some View {
        ZStack {
            ForEach(0..<3, id: \.self) { ring in
                Circle()
                    .stroke(Color.studioRed.opacity(0.3 - Double(ring) * 0.08), lineWidth: 2)
                    .frame(
                        width: 56 + CGFloat(ring) * 24,
                        height: 56 + CGFloat(ring) * 24
                    )
                    .scaleEffect(isActive && animating ? 1.0 + 0.12 * CGFloat(ring + 1) : 1.0)
                    .opacity(isActive ? (animating ? 0.4 : 0.8) : 0.15)
            }

            Circle()
                .fill(isActive ? Color.studioRed.opacity(0.15) : Color.surfaceOverlay)
                .frame(width: 56, height: 56)

            Image(systemName: isActive ? "mic.fill" : "mic")
                .font(.system(size: 24))
                .foregroundStyle(isActive ? Color.studioRed : Color.textSecondary)
        }
        .frame(width: 120, height: 120)
        .onChange(of: isActive) { _, active in
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) {
                animating = active
            }
            if !active { animating = false }
        }
        .onAppear {
            if isActive {
                withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) {
                    animating = true
                }
            }
        }
    }
}

// MARK: - Studio Progress Bar

struct StudioProgressBar: View {
    let value: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.surfaceOverlay)
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.studioAmber)
                    .frame(width: geo.size.width * max(0, min(1, value)))
            }
        }
        .frame(height: 6)
    }
}

// MARK: - Studio Divider

struct StudioDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.borderWhisper)
            .frame(height: 1)
    }
}

// MARK: - Speaker Colors (warm palette)

enum StudioSpeakerColors {
    static let colors: [Color] = [
        .studioAmber,
        Color(red: 0.58, green: 0.78, blue: 0.68),  // sage
        Color(red: 0.78, green: 0.56, blue: 0.42),   // copper
        Color(red: 0.65, green: 0.60, blue: 0.82),   // lavender
        .studioRed,                                    // warm red
        Color(red: 0.55, green: 0.75, blue: 0.78),   // muted teal
        Color(red: 0.82, green: 0.62, blue: 0.68),   // dusty rose
        Color(red: 0.50, green: 0.58, blue: 0.75),   // steel blue
    ]

    static func color(for index: Int) -> Color {
        colors[index % colors.count]
    }
}
