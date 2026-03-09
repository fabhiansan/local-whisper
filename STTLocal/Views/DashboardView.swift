import SwiftUI

enum DashboardTab: String, CaseIterable, Identifiable {
    case dashboard = "Dashboard"
    case transcription = "Transcription"
    case models = "Models"
    case settings = "Settings"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .dashboard: return "gauge.with.dots.needle.33percent"
        case .transcription: return "doc.text.magnifyingglass"
        case .models: return "cpu"
        case .settings: return "gearshape"
        }
    }
}

struct DashboardView: View {
    @EnvironmentObject var appState: AppState
    @State private var selectedTab: DashboardTab = .dashboard

    var body: some View {
        NavigationSplitView {
            List(selection: $selectedTab) {
                ForEach(DashboardTab.allCases) { tab in
                    HStack(spacing: 10) {
                        Label(tab.rawValue, systemImage: tab.icon)
                        Spacer(minLength: 8)
                        if tab == .transcription && appState.fileTranscriptionService.phase.isProcessing {
                            if case .transcribing(let progress) = appState.fileTranscriptionService.phase {
                                Text("\(Int(progress * 100))%")
                                    .font(StudioFont.captionMono)
                                    .foregroundStyle(Color.studioAmber)
                            } else {
                                ProgressView()
                                    .tint(Color.studioAmber)
                                    .controlSize(.mini)
                            }
                        }
                    }
                    .tag(tab)
                    .foregroundStyle(selectedTab == tab ? Color.studioAmber : Color.textSecondary)
                    .listRowBackground(
                        selectedTab == tab
                            ? RoundedRectangle(cornerRadius: 6).fill(Color.studioAmberSubtle)
                            : RoundedRectangle(cornerRadius: 6).fill(Color.clear)
                    )
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .background(Color.surfaceBase)
            .navigationSplitViewColumnWidth(min: 160, ideal: 180, max: 220)
        } detail: {
            ZStack {
                Color.surfaceBase.ignoresSafeArea()
                switch selectedTab {
                case .dashboard:
                    DashboardTabView()
                        .environmentObject(appState)
                case .transcription:
                    TranscriptionTabView()
                        .environmentObject(appState)
                case .models:
                    ModelsTabView()
                        .environmentObject(appState)
                case .settings:
                    SettingsTabView()
                        .environmentObject(appState)
                }

                if appState.fileTranscriptionService.phase.isProcessing, selectedTab != .transcription {
                    VStack {
                        globalTranscriptionProgressCard
                            .padding(.horizontal, 24)
                            .padding(.top, 16)
                        Spacer()
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
        }
        .frame(minWidth: 700, minHeight: 500)
        .animation(.easeInOut(duration: 0.2), value: appState.fileTranscriptionService.phase.isProcessing)
        .animation(.easeInOut(duration: 0.2), value: selectedTab)
    }

    @ViewBuilder
    private var globalTranscriptionProgressCard: some View {
        StudioCard(title: "Transcription Running", icon: "waveform.path.ecg") {
            VStack(alignment: .leading, spacing: 10) {
                if case .transcribing(let progress) = appState.fileTranscriptionService.phase {
                    StudioProgressBar(value: progress)
                    Text("Transcribing (\(Int(progress * 100))%)")
                        .font(StudioFont.captionMono)
                        .foregroundStyle(Color.textSecondary)
                } else {
                    ProgressView()
                        .tint(Color.studioAmber)
                        .controlSize(.small)
                    Text(appState.fileTranscriptionService.phase.description)
                        .font(StudioFont.captionMono)
                        .foregroundStyle(Color.textSecondary)
                }

                HStack(spacing: 8) {
                    StudioButton(title: "Open", style: .secondary) {
                        selectedTab = .transcription
                    }
                    StudioButton(title: "Cancel", style: .ghost) {
                        appState.fileTranscriptionService.cancel()
                    }
                }
            }
        }
    }
}
