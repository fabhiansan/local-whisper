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
            List(DashboardTab.allCases, selection: $selectedTab) { tab in
                Label(tab.rawValue, systemImage: tab.icon)
                    .tag(tab)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 160, ideal: 180, max: 220)
        } detail: {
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
        }
        .frame(minWidth: 700, minHeight: 500)
    }
}
