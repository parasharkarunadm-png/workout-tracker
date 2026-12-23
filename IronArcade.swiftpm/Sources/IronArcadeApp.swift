import SwiftUI
import SwiftData

@main
struct IronArcadeApp: App {
    @AppStorage("selectedThemeID") private var selectedThemeIDRaw: String = ThemeID.ironArcade.rawValue
    @StateObject private var security = SecurityManager()
    @Environment(\.scenePhase) private var scenePhase

    let modelContainer: ModelContainer

    init() {
        let schema = Schema([
            Exercise.self,
            ExerciseAlias.self,
            Program.self,
            ProgramDay.self,
            ProgramSet.self,
            WorkoutSession.self,
            LoggedSet.self,
        ])

        do {
            let supportDir = try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            let storeURL = supportDir.appendingPathComponent("IronArcade.store")
            let config = ModelConfiguration(url: storeURL, cloudKitDatabase: .none)
            let container = try ModelContainer(for: schema, configurations: [config])

            // Encrypt the on-device SQLite store whenever the iPhone is locked.
            for suffix in ["", "-wal", "-shm"] {
                let path = storeURL.path + suffix
                if FileManager.default.fileExists(atPath: path) {
                    try? FileManager.default.setAttributes(
                        [.protectionKey: FileProtectionType.complete],
                        ofItemAtPath: path
                    )
                }
            }

            self.modelContainer = container
        } catch {
            fatalError("Failed to initialize Iron Arcade SwiftData container: \(error)")
        }
    }

    private var activeTheme: any AppTheme {
        let id = ThemeID(rawValue: selectedThemeIDRaw) ?? .ironArcade
        return ThemeRegistry.theme(for: id)
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                RootTabView()
                    .environment(\.appTheme, activeTheme)
                    .environmentObject(security)
                    .preferredColorScheme(activeTheme.colorScheme)
                    .tint(activeTheme.accent)

                if security.isLocked || (security.isLockEnabled && scenePhase != .active) {
                    PrivacyLockOverlay(theme: activeTheme, security: security)
                }
            }
            .onChange(of: scenePhase) { _, newPhase in
                security.handleScenePhaseChange(newPhase)
            }
            .task {
                if security.isLockEnabled && security.isLocked {
                    await security.authenticate()
                }
            }
        }
        .modelContainer(modelContainer)
    }
}

private struct PrivacyLockOverlay: View {
    let theme: any AppTheme
    @ObservedObject var security: SecurityManager

    var body: some View {
        ZStack {
            theme.background.ignoresSafeArea()
            VStack(spacing: 20) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 52))
                    .foregroundStyle(theme.accent)
                Text("IRON ARCADE")
                    .font(.title2.bold())
                    .foregroundStyle(theme.primaryText)
                Text("Your workout log is locked.")
                    .font(.subheadline)
                    .foregroundStyle(theme.secondaryText)
                Button {
                    Task { await security.authenticate() }
                } label: {
                    Label("Unlock", systemImage: "faceid")
                        .font(.headline)
                        .padding(.horizontal, 28)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(theme.accent)
            }
        }
    }
}
