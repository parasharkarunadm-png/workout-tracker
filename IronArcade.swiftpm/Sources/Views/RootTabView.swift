import SwiftUI

struct RootTabView: View {
    @Environment(\.appTheme) private var theme

    var body: some View {
        TabView {
            WorkoutHomeView()
                .tabItem {
                    Label("Workout", systemImage: "figure.strengthtraining.traditional")
                }

            AnalyticsView()
                .tabItem {
                    Label("Analytics", systemImage: "chart.xyaxis.line")
                }

            ProgramsView()
                .tabItem {
                    Label("Programs", systemImage: "list.clipboard")
                }

            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gearshape")
                }
        }
        .background(theme.background)
    }
}
