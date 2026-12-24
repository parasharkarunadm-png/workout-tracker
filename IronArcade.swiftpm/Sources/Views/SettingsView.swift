import SwiftData
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.appTheme) private var theme
    @EnvironmentObject private var security: SecurityManager

    @AppStorage("selectedThemeID") private var selectedThemeIDRaw: String = ThemeID.ironArcade.rawValue
    @AppStorage("defaultRestSeconds") private var defaultRestSeconds: Int = 90
    @AppStorage("restNotificationsEnabled") private var restNotificationsEnabled: Bool = true
    @AppStorage("showGamification") private var showGamification: Bool = true
    @AppStorage("availableEquipmentJSON") private var availableEquipmentJSON: String = ""
    @AppStorage("excludedExerciseIDsJSON") private var excludedExerciseIDsJSON: String = ""

    @Query private var exercises: [Exercise]
    @Query private var aliases: [ExerciseAlias]
    @Query private var programs: [Program]
    @Query private var sessions: [WorkoutSession]
    @Query private var loggedSets: [LoggedSet]

    // File import / export state
    @State private var isShowingImporter = false
    @State private var isShowingExporter = false
    @State private var exportDocument: BackupFileDocument?
    @State private var exportContentType: UTType = .json
    @State private var exportDefaultFilename = "iron-arcade-backup.json"

    // Sheets
    @State private var importSheetMode: ImportSheetMode?
    @State private var isShowingEncryptSheet = false
    @State private var isShowingExcludedSheet = false
    @State private var showLastEquipmentWarning = false

    // Danger zone double confirmation
    @State private var isShowingClearStep1 = false
    @State private var isShowingClearStep2 = false

    // Status feedback
    @State private var statusBanner: StatusBanner?

    private let restTimerOptions = [60, 90, 120, 180]
    private let fallbackEquipmentTypes = ["barbell", "dumbbell", "cable", "machine", "bodyweight", "kettlebell", "band"]
    private let preferredEquipmentOrder = ["barbell", "dumbbell", "cable", "machine", "bodyweight", "kettlebell", "band"]

    private let themeColumns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    private var selectedThemeID: ThemeID {
        ThemeID(rawValue: selectedThemeIDRaw) ?? .ironArcade
    }

    var body: some View {
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 20) {
                        if let banner = statusBanner {
                            statusBannerView(banner)
                        }

                        themePickerSection
                        privacySecuritySection
                        workoutDefaultsSection
                        gymEquipmentSection
                        dataBackupsSection
                        dangerZoneSection
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 16)
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle(themedHeader("Settings"))
            .navigationBarTitleDisplayMode(.large)
            .fileImporter(
                isPresented: $isShowingImporter,
                allowedContentTypes: [.json, .data],
                allowsMultipleSelection: false,
                onCompletion: handleFileImport
            )
            .fileExporter(
                isPresented: $isShowingExporter,
                document: exportDocument,
                contentType: exportContentType,
                defaultFilename: exportDefaultFilename,
                onCompletion: handleFileExport
            )
            .sheet(item: $importSheetMode) { mode in
                switch mode {
                case .decryptPrompt(let encryptedData, let fileName):
                    DecryptBackupSheet(
                        fileName: fileName,
                        encryptedData: encryptedData,
                        onUnlocked: { bundle in
                            importSheetMode = .preview(bundle: bundle, fileName: fileName, wasEncrypted: true)
                        },
                        onCancel: {
                            importSheetMode = nil
                        }
                    )
                    .environment(\.appTheme, theme)

                case .preview(let bundle, let fileName, let wasEncrypted):
                    ImportPreviewSheet(
                        bundle: bundle,
                        fileName: fileName,
                        wasEncrypted: wasEncrypted,
                        onConfirm: {
                            performImport(bundle)
                            importSheetMode = nil
                        },
                        onCancel: {
                            importSheetMode = nil
                        }
                    )
                    .environment(\.appTheme, theme)
                }
            }
            .sheet(isPresented: $isShowingEncryptSheet) {
                EncryptBackupSheet(
                    preparePlainPayload: {
                        try BackupService.encodePlainPayload(from: modelContext)
                    },
                    onEncrypted: { encryptedData in
                        isShowingEncryptSheet = false
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(300))
                            exportDocument = BackupFileDocument(data: encryptedData)
                            exportContentType = .json
                            exportDefaultFilename = "iron-arcade-backup-\(dateStamp()).encrypted.json"
                            isShowingExporter = true
                        }
                    }
                )
                .environment(\.appTheme, theme)
            }
            .sheet(isPresented: $isShowingExcludedSheet) {
                ExcludedExercisesSheet(
                    exercises: exercises.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending },
                    excludedIDs: excludedExerciseIDsBinding
                )
                .environment(\.appTheme, theme)
            }
            .confirmationDialog(
                "Clear all workout history?",
                isPresented: $isShowingClearStep1,
                titleVisibility: .visible
            ) {
                Button("Continue…", role: .destructive) {
                    isShowingClearStep2 = true
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This will remove \(sessions.count) sessions and \(loggedSets.count) logged sets. Your programs, exercises, and aliases will be kept.")
            }
            .alert(
                "Permanently Delete All Logs?",
                isPresented: $isShowingClearStep2
            ) {
                Button("Cancel", role: .cancel) {}
                Button("Delete Forever", role: .destructive) {
                    clearAllSessionsAndSets()
                }
            } message: {
                Text("This cannot be undone unless you have a backup saved outside this app.")
            }
        }
    }

    // MARK: - Sections

    private var themePickerSection: some View {
        sectionCard(title: "Theme", icon: "paintpalette.fill") {
            LazyVGrid(columns: themeColumns, spacing: 12) {
                ForEach(ThemeID.allCases) { id in
                    let candidate = ThemeRegistry.theme(for: id)
                    let isSelected = selectedThemeID == id
                    ThemeSwatchCard(
                        candidate: candidate,
                        isSelected: isSelected,
                        activeAccent: theme.accent,
                        onSelect: {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            withAnimation(.easeInOut(duration: 0.2)) {
                                selectedThemeIDRaw = id.rawValue
                            }
                        }
                    )
                }
            }
        }
    }

    private var privacySecuritySection: some View {
        sectionCard(title: "Privacy & Security", icon: "lock.shield.fill") {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.subheadline)
                        .foregroundStyle(theme.success)
                    Text("100% Local • Zero Network Calls • Encrypted at Rest")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.primaryText)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.success.opacity(0.12))
                .overlay(
                    RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 4))
                        .strokeBorder(theme.success.opacity(0.35), lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 4)))

                Toggle(
                    isOn: Binding(
                        get: { security.isLockEnabled },
                        set: { newValue in
                            security.isLockEnabled = newValue
                            if newValue {
                                security.lastAuthError = nil
                            }
                        }
                    )
                ) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Face ID / Device Lock")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(theme.primaryText)
                        Text("Require authentication when reopening the app")
                            .font(.caption)
                            .foregroundStyle(theme.secondaryText)
                    }
                }
                .tint(theme.accent)

                if let authError = security.lastAuthError, !authError.isEmpty {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(theme.warning)
                        Text(authError)
                            .font(.caption)
                            .foregroundStyle(theme.warning)
                    }
                }
            }
        }
    }

    private var workoutDefaultsSection: some View {
        sectionCard(title: "Workout Defaults", icon: "timer") {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Default Rest Timer")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(theme.primaryText)
                        Spacer()
                        Text("\(defaultRestSeconds)s")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(theme.accent)
                    }

                    HStack(spacing: 8) {
                        ForEach(restTimerOptions, id: \.self) { seconds in
                            let selected = defaultRestSeconds == seconds
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                defaultRestSeconds = seconds
                            } label: {
                                Text("\(seconds)s")
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9)
                                    .background(selected ? theme.accent : theme.background)
                                    .foregroundStyle(selected ? theme.accentText : theme.primaryText)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 4))
                                            .strokeBorder(selected ? theme.accent : theme.surfaceBorder, lineWidth: 1)
                                    )
                                    .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 4)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Divider().overlay(theme.surfaceBorder)

                Toggle(isOn: $restNotificationsEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Rest Timer Notifications")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(theme.primaryText)
                        Text("Send a local alert when your rest period finishes")
                            .font(.caption)
                            .foregroundStyle(theme.secondaryText)
                    }
                }
                .tint(theme.accent)

                Divider().overlay(theme.surfaceBorder)

                Toggle(isOn: $showGamification) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Arcade Mode (XP & Challenges)")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(theme.primaryText)
                        Text("Shows Level, XP progress, and daily focus card on the Workout tab.")
                            .font(.caption)
                            .foregroundStyle(theme.secondaryText)
                    }
                }
                .tint(theme.accent)
            }
        }
    }

    private var gymEquipmentSection: some View {
        let allTypes = allEquipmentTypes
        let enabled = enabledEquipmentSet(allTypes: allTypes)
        let allEnabled = allTypes.allSatisfy { enabled.contains($0) }
        let excludedCount = excludedExerciseIDs.count

        return sectionCard(title: "My Gym Equipment", icon: "dumbbell.fill") {
            VStack(alignment: .leading, spacing: 14) {
                Text("Used by the Quick Ad-Hoc Workout builder to suggest exercises for your gym.")
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Available Equipment")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(theme.primaryText)
                        Spacer()
                        if !allEnabled {
                            Button("Select All") {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                showLastEquipmentWarning = false
                                availableEquipmentJSON = ""
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(theme.accent)
                            .buttonStyle(.plain)
                        }
                    }

                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 106), spacing: 8)],
                        spacing: 8
                    ) {
                        ForEach(allTypes, id: \.self) { equipment in
                            let isEnabled = enabled.contains(equipment)
                            Button {
                                toggleEquipment(equipment, allTypes: allTypes)
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: isEnabled ? "checkmark.circle.fill" : "circle")
                                        .font(.caption2.weight(.semibold))
                                    Text(formatEquipmentLabel(equipment))
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 9)
                                .frame(maxWidth: .infinity)
                                .background(isEnabled ? theme.accent : theme.background)
                                .foregroundStyle(isEnabled ? theme.accentText : theme.secondaryText)
                                .overlay(
                                    RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 4))
                                        .strokeBorder(isEnabled ? theme.accent : theme.surfaceBorder, lineWidth: 1)
                                )
                                .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 4)))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if showLastEquipmentWarning {
                        Text("At least one equipment type must remain enabled.")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(theme.warning)
                    }
                }

                Divider().overlay(theme.surfaceBorder)

                Button {
                    isShowingExcludedSheet = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "nosign")
                            .font(.body.weight(.semibold))
                            .frame(width: 24)
                            .foregroundStyle(excludedCount > 0 ? theme.warning : theme.accent)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Unavailable / Skipped Machines (\(excludedCount))")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(theme.primaryText)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Text("Exclude specific exercises from Ad-Hoc suggestions")
                                .font(.caption2)
                                .foregroundStyle(theme.secondaryText)
                        }

                        Spacer()

                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(theme.secondaryText)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.background)
                    .overlay(
                        RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 4))
                            .strokeBorder(theme.surfaceBorder, lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 4)))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var dataBackupsSection: some View {
        sectionCard(title: "Data & Backups", icon: "externaldrive.fill") {
            VStack(alignment: .leading, spacing: 14) {
                // Live database stats
                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                    spacing: 8
                ) {
                    statTile(label: "Programs", value: programs.count)
                    statTile(label: "Exercises", value: exercises.count)
                    statTile(label: "Aliases", value: aliases.count)
                    statTile(label: "Sessions", value: sessions.count)
                    statTile(label: "Logged Sets", value: loggedSets.count)
                }

                Divider().overlay(theme.surfaceBorder)

                VStack(spacing: 10) {
                    actionButton(
                        title: "Import Seed / Restore Backup",
                        subtitle: "Plain JSON or encrypted Iron Arcade backup",
                        icon: "square.and.arrow.down.fill",
                        isPrimary: true
                    ) {
                        isShowingImporter = true
                    }

                    actionButton(
                        title: "Export Encrypted Backup",
                        subtitle: "AES-256-GCM with PBKDF2-SHA256 (200k rounds)",
                        icon: "lock.doc.fill",
                        isPrimary: false
                    ) {
                        isShowingEncryptSheet = true
                    }

                    actionButton(
                        title: "Export Plain JSON Backup",
                        subtitle: "Unencrypted versioned ExportBundle JSON",
                        icon: "curlybraces.square.fill",
                        isPrimary: false
                    ) {
                        preparePlainJSONExport()
                    }

                    actionButton(
                        title: "Export Logged Sets CSV",
                        subtitle: "Spreadsheet-ready history of all sets",
                        icon: "tablecells.fill",
                        isPrimary: false
                    ) {
                        prepareCSVExport()
                    }
                }
            }
        }
    }

    private var dangerZoneSection: some View {
        sectionCard(title: "Danger Zone", icon: "exclamationmark.triangle.fill", headerTint: theme.warning) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Remove all recorded workout sessions and logged sets while keeping your programs, exercises, and aliases.")
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)

                Button(role: .destructive) {
                    isShowingClearStep1 = true
                } label: {
                    HStack {
                        Image(systemName: "trash.fill")
                        Text(themedHeader("Clear All Sessions & Logged Sets"))
                            .font(.subheadline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .foregroundStyle(Color.red)
                    .background(Color.red.opacity(0.10))
                    .overlay(
                        RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 4))
                            .strokeBorder(Color.red.opacity(0.45), lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 4)))
                }
                .buttonStyle(.plain)
                .disabled(sessions.isEmpty && loggedSets.isEmpty)
                .opacity((sessions.isEmpty && loggedSets.isEmpty) ? 0.5 : 1.0)
            }
        }
    }

    // MARK: - Reusable View Builders

    private func sectionCard<Content: View>(
        title: String,
        icon: String,
        headerTint: Color? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(headerTint ?? theme.accent)
                Text(themedHeader(title))
                    .font(.system(.headline, design: theme.headerDesign).weight(.bold))
                    .foregroundStyle(theme.primaryText)
            }

            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                .strokeBorder(theme.surfaceBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
    }

    private func statTile(label: String, value: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)")
                .font(.system(.title3, design: theme.headerDesign).weight(.bold).monospacedDigit())
                .foregroundStyle(theme.primaryText)
            Text(themedHeader(label))
                .font(.caption2)
                .foregroundStyle(theme.secondaryText)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.background)
        .overlay(
            RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 4))
                .strokeBorder(theme.surfaceBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 4)))
    }

    private func actionButton(
        title: String,
        subtitle: String,
        icon: String,
        isPrimary: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.body.weight(.semibold))
                    .frame(width: 24)
                    .foregroundStyle(isPrimary ? theme.accentText : theme.accent)

                VStack(alignment: .leading, spacing: 2) {
                    Text(themedHeader(title))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isPrimary ? theme.accentText : theme.primaryText)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(isPrimary ? theme.accentText.opacity(0.82) : theme.secondaryText)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(isPrimary ? theme.accentText.opacity(0.8) : theme.secondaryText)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isPrimary ? theme.accent : theme.background)
            .overlay(
                RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 4))
                    .strokeBorder(isPrimary ? theme.accent : theme.surfaceBorder, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 4)))
        }
        .buttonStyle(.plain)
    }

    private func statusBannerView(_ banner: StatusBanner) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: banner.isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .foregroundStyle(banner.isError ? theme.warning : theme.success)
            Text(banner.message)
                .font(.caption.weight(.medium))
                .foregroundStyle(theme.primaryText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button {
                statusBanner = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(theme.secondaryText)
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background((banner.isError ? theme.warning : theme.success).opacity(0.12))
        .overlay(
            RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 4))
                .strokeBorder((banner.isError ? theme.warning : theme.success).opacity(0.45), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 4)))
    }

    private func themedHeader(_ text: String) -> String {
        theme.usesUppercaseHeaders ? text.uppercased() : text
    }

    // MARK: - Actions

    private func handleFileImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            statusBanner = StatusBanner(message: "Import cancelled or failed: \(error.localizedDescription)", isError: true)
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed { url.stopAccessingSecurityScopedResource() }
            }
            do {
                let data = try Data(contentsOf: url)
                let fileName = url.lastPathComponent
                if BackupService.isEncryptedBackup(data) {
                    importSheetMode = .decryptPrompt(data: data, fileName: fileName)
                } else {
                    let bundle = try BackupService.decodeBackup(from: data, password: nil)
                    importSheetMode = .preview(bundle: bundle, fileName: fileName, wasEncrypted: false)
                }
            } catch {
                statusBanner = StatusBanner(message: error.localizedDescription, isError: true)
            }
        }
    }

    private func performImport(_ bundle: ExportBundle) {
        do {
            let summary = try DataService.importBundle(bundle, into: modelContext)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            statusBanner = StatusBanner(
                message: formatImportSummary(summary),
                isError: false
            )
        } catch {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            statusBanner = StatusBanner(message: "Import failed: \(error.localizedDescription)", isError: true)
        }
    }

    private func formatImportSummary(_ summary: ImportSummary) -> String {
        func plural(_ count: Int, _ singular: String, _ pluralForm: String? = nil) -> String {
            "\(count) \(count == 1 ? singular : (pluralForm ?? singular + "s"))"
        }

        let addedParts = [
            summary.programs > 0 ? plural(summary.programs, "program") : nil,
            summary.exercises > 0 ? plural(summary.exercises, "exercise") : nil,
            summary.programSets > 0 ? plural(summary.programSets, "planned set") : nil,
            summary.sessions > 0 ? plural(summary.sessions, "session") : nil,
            summary.loggedSets > 0 ? plural(summary.loggedSets, "logged set") : nil
        ].compactMap { $0 }

        let updatedParts = [
            summary.updatedPrograms > 0 ? plural(summary.updatedPrograms, "program") : nil,
            summary.updatedExercises > 0 ? plural(summary.updatedExercises, "exercise") : nil,
            summary.updatedProgramSets > 0 ? plural(summary.updatedProgramSets, "planned set") : nil,
            summary.updatedSessions > 0 ? plural(summary.updatedSessions, "session") : nil,
            summary.updatedLoggedSets > 0 ? plural(summary.updatedLoggedSets, "logged set") : nil
        ].compactMap { $0 }

        if summary.totalInserted == 0 && summary.totalUpdated == 0 {
            return "Import complete: 0 new, 0 updated."
        }
        if summary.totalInserted == 0 {
            let detail = updatedParts.isEmpty ? "\(summary.totalUpdated) records" : updatedParts.joined(separator: ", ")
            return "0 new, \(summary.totalUpdated) updated (\(detail))."
        }
        let addedText = addedParts.isEmpty ? "\(summary.totalInserted) records" : addedParts.joined(separator: ", ")
        if summary.totalUpdated == 0 {
            return "Added \(addedText)."
        }
        let updatedText = updatedParts.isEmpty ? "\(summary.totalUpdated) records" : updatedParts.joined(separator: ", ")
        return "Added \(addedText) (updated \(updatedText))."
    }

    private func preparePlainJSONExport() {
        do {
            let data = try BackupService.exportPlainJSON(from: modelContext)
            exportDocument = BackupFileDocument(data: data)
            exportContentType = .json
            exportDefaultFilename = "iron-arcade-backup-\(dateStamp()).json"
            isShowingExporter = true
        } catch {
            statusBanner = StatusBanner(message: "Export failed: \(error.localizedDescription)", isError: true)
        }
    }

    private func prepareCSVExport() {
        do {
            let data = try BackupService.exportLoggedSetsCSV(from: modelContext)
            exportDocument = BackupFileDocument(data: data)
            exportContentType = .commaSeparatedText
            exportDefaultFilename = "iron-arcade-sets-\(dateStamp()).csv"
            isShowingExporter = true
        } catch {
            statusBanner = StatusBanner(message: "CSV export failed: \(error.localizedDescription)", isError: true)
        }
    }

    private func handleFileExport(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            statusBanner = StatusBanner(message: "Saved \(url.lastPathComponent).", isError: false)
        case .failure(let error):
            let nsError = error as NSError
            if nsError.code == NSUserCancelledError {
                return
            }
            statusBanner = StatusBanner(message: "Export failed: \(error.localizedDescription)", isError: true)
        }
    }

    private func clearAllSessionsAndSets() {
        do {
            let sessionCount = sessions.count
            let setCount = loggedSets.count
            for loggedSet in loggedSets {
                modelContext.delete(loggedSet)
            }
            for session in sessions {
                modelContext.delete(session)
            }
            try modelContext.save()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            statusBanner = StatusBanner(
                message: "Cleared \(sessionCount) sessions and \(setCount) logged sets.",
                isError: false
            )
        } catch {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            statusBanner = StatusBanner(message: "Clear failed: \(error.localizedDescription)", isError: true)
        }
    }

    private var allEquipmentTypes: [String] {
        let fromDB = Set(
            exercises
                .map { $0.equipment.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty }
        )
        let pool = fromDB.isEmpty ? Set(fallbackEquipmentTypes) : fromDB
        return pool.sorted { lhs, rhs in
            let lhsRank = preferredEquipmentOrder.firstIndex(of: lhs) ?? Int.max
            let rhsRank = preferredEquipmentOrder.firstIndex(of: rhs) ?? Int.max
            if lhsRank != rhsRank { return lhsRank < rhsRank }
            return lhs < rhs
        }
    }

    private func enabledEquipmentSet(allTypes: [String]) -> Set<String> {
        let trimmed = availableEquipmentJSON.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let data = trimmed.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([String].self, from: data),
              !decoded.isEmpty else {
            return Set(allTypes)
        }
        let normalized = Set(decoded.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty })
        return normalized.isEmpty ? Set(allTypes) : normalized
    }

    private func toggleEquipment(_ equipment: String, allTypes: [String]) {
        var current = enabledEquipmentSet(allTypes: allTypes).intersection(Set(allTypes))
        if current.contains(equipment) {
            if current.count <= 1 {
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                showLastEquipmentWarning = true
                return
            }
            current.remove(equipment)
        } else {
            current.insert(equipment)
        }

        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        showLastEquipmentWarning = false

        if Set(allTypes).isSubset(of: current) {
            availableEquipmentJSON = ""
        } else {
            let sorted = current.sorted()
            if let data = try? JSONEncoder().encode(sorted),
               let json = String(data: data, encoding: .utf8) {
                availableEquipmentJSON = json
            }
        }
    }

    private func formatEquipmentLabel(_ raw: String) -> String {
        raw.replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .capitalized
    }

    private var excludedExerciseIDs: Set<Int> {
        let trimmed = excludedExerciseIDsJSON.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let data = trimmed.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([Int].self, from: data) else {
            return []
        }
        return Set(decoded)
    }

    private var excludedExerciseIDsBinding: Binding<Set<Int>> {
        Binding(
            get: { excludedExerciseIDs },
            set: { newSet in
                if newSet.isEmpty {
                    excludedExerciseIDsJSON = ""
                } else if let data = try? JSONEncoder().encode(newSet.sorted()),
                          let json = String(data: data, encoding: .utf8) {
                    excludedExerciseIDsJSON = json
                }
            }
        )
    }

    private func dateStamp() -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: .now)
    }
}

// MARK: - Supporting Types

private struct StatusBanner {
    let message: String
    let isError: Bool
}

private enum ImportSheetMode: Identifiable {
    case decryptPrompt(data: Data, fileName: String)
    case preview(bundle: ExportBundle, fileName: String, wasEncrypted: Bool)

    var id: String {
        switch self {
        case .decryptPrompt(_, let fileName): return "decrypt-\(fileName)"
        case .preview(_, let fileName, let enc): return "preview-\(fileName)-\(enc)"
        }
    }
}

struct BackupFileDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json, .commaSeparatedText, .data] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let content = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = content
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

// MARK: - Theme Swatch Card

private struct ThemeSwatchCard: View {
    let candidate: any AppTheme
    let isSelected: Bool
    let activeAccent: Color
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 8) {
                // Mini UI preview rendered using the candidate theme's actual palette
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(candidate.primaryText.opacity(0.9))
                            .frame(width: 34, height: 5)
                        Spacer()
                        Circle()
                            .fill(candidate.success)
                            .frame(width: 6, height: 6)
                    }

                    RoundedRectangle(cornerRadius: max(2, candidate.cardCornerRadius / 3))
                        .fill(candidate.surface)
                        .frame(height: 22)
                        .overlay(
                            HStack(spacing: 5) {
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(candidate.secondaryText.opacity(0.55))
                                    .frame(width: 24, height: 4)
                                Spacer()
                                RoundedRectangle(cornerRadius: max(1, candidate.cardCornerRadius / 4))
                                    .fill(candidate.accent)
                                    .frame(width: 18, height: 9)
                            }
                            .padding(.horizontal, 6)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: max(2, candidate.cardCornerRadius / 3))
                                .strokeBorder(candidate.surfaceBorder, lineWidth: 1)
                        )
                }
                .padding(8)
                .background(candidate.background)
                .overlay(
                    RoundedRectangle(cornerRadius: max(4, candidate.cardCornerRadius - 2))
                        .strokeBorder(candidate.surfaceBorder, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: max(4, candidate.cardCornerRadius - 2)))

                HStack(alignment: .center, spacing: 4) {
                    Text(candidate.usesUppercaseHeaders ? candidate.id.displayName.uppercased() : candidate.id.displayName)
                        .font(.system(.caption, design: candidate.headerDesign).weight(.bold))
                        .foregroundStyle(candidate.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Spacer(minLength: 4)
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(activeAccent)
                    }
                }

                Text(candidate.id.tagline)
                    .font(.caption2)
                    .foregroundStyle(candidate.secondaryText)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(candidate.surface)
            .overlay(
                RoundedRectangle(cornerRadius: candidate.cardCornerRadius)
                    .strokeBorder(isSelected ? activeAccent : candidate.surfaceBorder, lineWidth: isSelected ? 2 : 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: candidate.cardCornerRadius))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Encrypt Backup Sheet

private struct EncryptBackupSheet: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    let preparePlainPayload: () throws -> Data
    let onEncrypted: (Data) -> Void

    @State private var password = ""
    @State private var confirmation = ""
    @State private var isEncrypting = false
    @State private var errorMessage: String?

    private var meetsLength: Bool {
        password.count >= BackupService.minimumPasswordLength
    }

    private var matches: Bool {
        !confirmation.isEmpty && password == confirmation
    }

    private var canSubmit: Bool {
        meetsLength && matches && !isEncrypting
    }

    var body: some View {
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()

                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("AES-256-GCM Encryption", systemImage: "lock.fill")
                            .font(.headline)
                            .foregroundStyle(theme.accent)
                        Text("Your backup is encrypted on-device using PBKDF2-HMAC-SHA256 (200,000 iterations). If you forget this passphrase, the backup cannot be recovered.")
                            .font(.caption)
                            .foregroundStyle(theme.secondaryText)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                            .strokeBorder(theme.surfaceBorder, lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))

                    VStack(alignment: .leading, spacing: 10) {
                        SecureField("Passphrase (min \(BackupService.minimumPasswordLength) characters)", text: $password)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .disabled(isEncrypting)
                            .padding(12)
                            .background(theme.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 4))
                                    .strokeBorder(theme.surfaceBorder, lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 4)))

                        SecureField("Confirm passphrase", text: $confirmation)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .disabled(isEncrypting)
                            .submitLabel(.done)
                            .onSubmit { startEncryption() }
                            .padding(12)
                            .background(theme.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 4))
                                    .strokeBorder(theme.surfaceBorder, lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 4)))

                        VStack(alignment: .leading, spacing: 4) {
                            validationRow(
                                satisfied: meetsLength,
                                text: "At least \(BackupService.minimumPasswordLength) characters"
                            )
                            validationRow(
                                satisfied: matches,
                                text: "Passphrases match"
                            )
                        }
                        .padding(.top, 2)
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(theme.warning)
                    }

                    Button {
                        startEncryption()
                    } label: {
                        HStack(spacing: 8) {
                            if isEncrypting {
                                ProgressView()
                                    .tint(theme.accentText)
                            }
                            Text(isEncrypting ? "Encrypting…" : (theme.usesUppercaseHeaders ? "ENCRYPT & EXPORT" : "Encrypt & Export"))
                                .font(.headline)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(canSubmit ? theme.accent : theme.surfaceBorder)
                        .foregroundStyle(canSubmit ? theme.accentText : theme.secondaryText)
                        .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSubmit)

                    Spacer()
                }
                .padding(20)
            }
            .navigationTitle("Encrypted Backup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isEncrypting)
                }
            }
        }
        .interactiveDismissDisabled(isEncrypting)
        .presentationDetents([.medium])
    }

    private func startEncryption() {
        guard canSubmit else { return }
        errorMessage = nil

        let plaintext: Data
        do {
            plaintext = try preparePlainPayload()
        } catch {
            errorMessage = error.localizedDescription
            return
        }

        isEncrypting = true
        let enteredPassword = password

        Task.detached(priority: .userInitiated) {
            do {
                let encryptedData = try BackupService.encryptPayload(
                    plaintext,
                    password: enteredPassword,
                    iterations: BackupService.defaultIterations
                )
                await MainActor.run {
                    isEncrypting = false
                    onEncrypted(encryptedData)
                }
            } catch {
                await MainActor.run {
                    isEncrypting = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func validationRow(satisfied: Bool, text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: satisfied ? "checkmark.circle.fill" : "circle")
                .font(.caption)
                .foregroundStyle(satisfied ? theme.success : theme.secondaryText)
            Text(text)
                .font(.caption)
                .foregroundStyle(satisfied ? theme.primaryText : theme.secondaryText)
        }
    }
}

// MARK: - Decrypt Backup Sheet

private struct DecryptBackupSheet: View {
    @Environment(\.appTheme) private var theme

    let fileName: String
    let encryptedData: Data
    let onUnlocked: (ExportBundle) -> Void
    let onCancel: () -> Void

    @State private var password = ""
    @State private var errorMessage: String?
    @State private var isDecrypting = false

    var body: some View {
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()

                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Encrypted Backup Detected", systemImage: "lock.doc.fill")
                            .font(.headline)
                            .foregroundStyle(theme.accent)
                        Text(fileName)
                            .font(.caption.monospaced())
                            .foregroundStyle(theme.primaryText)
                            .lineLimit(2)
                        Text("Enter the passphrase used when this backup was created.")
                            .font(.caption)
                            .foregroundStyle(theme.secondaryText)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                            .strokeBorder(theme.surfaceBorder, lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))

                    SecureField("Passphrase", text: $password)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit { unlock() }
                        .padding(12)
                        .background(theme.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 4))
                                .strokeBorder(theme.surfaceBorder, lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 4)))

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(theme.warning)
                    }

                    Button {
                        unlock()
                    } label: {
                        HStack {
                            if isDecrypting {
                                ProgressView()
                                    .tint(theme.accentText)
                            }
                            Text(isDecrypting ? "Decrypting…" : (theme.usesUppercaseHeaders ? "UNLOCK BACKUP" : "Unlock Backup"))
                                .font(.headline)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(password.isEmpty ? theme.surfaceBorder : theme.accent)
                        .foregroundStyle(password.isEmpty ? theme.secondaryText : theme.accentText)
                        .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
                    }
                    .buttonStyle(.plain)
                    .disabled(password.isEmpty || isDecrypting)

                    Spacer()
                }
                .padding(20)
            }
            .navigationTitle("Unlock Backup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { onCancel() }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func unlock() {
        guard !password.isEmpty, !isDecrypting else { return }
        isDecrypting = true
        errorMessage = nil
        let data = encryptedData
        let enteredPassword = password

        Task.detached(priority: .userInitiated) {
            do {
                let bundle = try BackupService.decodeBackup(from: data, password: enteredPassword)
                await MainActor.run {
                    isDecrypting = false
                    onUnlocked(bundle)
                }
            } catch {
                await MainActor.run {
                    isDecrypting = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}

// MARK: - Import Preview Sheet

private struct ImportPreviewSheet: View {
    @Environment(\.appTheme) private var theme

    let bundle: ExportBundle
    let fileName: String
    let wasEncrypted: Bool
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Image(systemName: wasEncrypted ? "lock.open.fill" : "doc.text.fill")
                                    .foregroundStyle(theme.success)
                                Text(wasEncrypted ? "Decrypted Backup Ready" : "Backup Ready to Import")
                                    .font(.headline)
                                    .foregroundStyle(theme.primaryText)
                            }
                            Text(fileName)
                                .font(.caption.monospaced())
                                .foregroundStyle(theme.secondaryText)
                            HStack(spacing: 12) {
                                Label(bundle.source, systemImage: "internaldrive")
                                Label("v\(bundle.schemaVersion)", systemImage: "number")
                            }
                            .font(.caption2)
                            .foregroundStyle(theme.secondaryText)
                            Text("Exported: \(bundle.exportedAt)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(theme.secondaryText)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(theme.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                                .strokeBorder(theme.surfaceBorder, lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))

                        VStack(spacing: 8) {
                            previewRow("Programs", count: bundle.programs.count)
                            previewRow("Program Days", count: bundle.programDays.count)
                            previewRow("Program Sets", count: bundle.programSets.count)
                            previewRow("Exercises", count: bundle.exercises.count)
                            previewRow("Aliases", count: bundle.exerciseAliases.count)
                            previewRow("Sessions", count: bundle.sessions.count)
                            previewRow("Logged Sets", count: bundle.loggedSets.count)
                        }
                        .padding(14)
                        .background(theme.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                                .strokeBorder(theme.surfaceBorder, lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))

                        Text("Import is idempotent: existing records with matching IDs are updated in place, and new records are inserted.")
                            .font(.caption)
                            .foregroundStyle(theme.secondaryText)

                        Button {
                            onConfirm()
                        } label: {
                            Text(theme.usesUppercaseHeaders ? "CONFIRM IMPORT" : "Confirm Import")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(theme.accent)
                                .foregroundStyle(theme.accentText)
                                .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Import Preview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { onCancel() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func previewRow(_ label: String, count: Int) -> some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(theme.secondaryText)
            Spacer()
            Text("\(count)")
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(theme.primaryText)
        }
    }
}

// MARK: - Excluded Exercises Sheet

private struct ExcludedExercisesSheet: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    let exercises: [Exercise]
    @Binding var excludedIDs: Set<Int>

    @State private var searchText = ""
    @State private var showSkippedOnly = false

    private var filteredExercises: [Exercise] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return exercises.filter { ex in
            if showSkippedOnly && !excludedIDs.contains(ex.externalID) {
                return false
            }
            guard !query.isEmpty else { return true }
            return ex.name.lowercased().contains(query)
                || ex.equipment.lowercased().contains(query)
                || ex.primaryMuscle.lowercased().contains(query)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()

                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        filterPill(
                            title: "All (\(exercises.count))",
                            selected: !showSkippedOnly
                        ) {
                            showSkippedOnly = false
                        }
                        filterPill(
                            title: "Skipped (\(excludedIDs.count))",
                            selected: showSkippedOnly
                        ) {
                            showSkippedOnly = true
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)

                    if exercises.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "dumbbell")
                                .font(.largeTitle)
                                .foregroundStyle(theme.secondaryText)
                            Text("No exercises loaded yet")
                                .font(.headline)
                                .foregroundStyle(theme.primaryText)
                            Text("Import a seed or program backup in Settings to manage skipped machines.")
                                .font(.caption)
                                .foregroundStyle(theme.secondaryText)
                                .multilineTextAlignment(.center)
                        }
                        .padding(32)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if filteredExercises.isEmpty {
                        VStack(spacing: 8) {
                            Text(showSkippedOnly ? "No skipped exercises" : "No matches")
                                .font(.headline)
                                .foregroundStyle(theme.primaryText)
                            Text(showSkippedOnly ? "Tap any exercise in All to exclude it from Ad-Hoc suggestions." : "Try a different search term.")
                                .font(.caption)
                                .foregroundStyle(theme.secondaryText)
                                .multilineTextAlignment(.center)
                        }
                        .padding(32)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        List(filteredExercises, id: \.externalID) { exercise in
                            let isExcluded = excludedIDs.contains(exercise.externalID)
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                if isExcluded {
                                    excludedIDs.remove(exercise.externalID)
                                } else {
                                    excludedIDs.insert(exercise.externalID)
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: isExcluded ? "nosign" : "checkmark.circle.fill")
                                        .font(.body)
                                        .foregroundStyle(isExcluded ? theme.warning : theme.success)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(exercise.name)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(isExcluded ? theme.secondaryText : theme.primaryText)
                                            .strikethrough(isExcluded, color: theme.secondaryText)
                                        Text("\(exercise.primaryMuscle.replacingOccurrences(of: "_", with: " ").capitalized) • \(exercise.equipment.replacingOccurrences(of: "_", with: " ").capitalized)")
                                            .font(.caption2)
                                            .foregroundStyle(theme.secondaryText)
                                    }

                                    Spacer()

                                    if isExcluded {
                                        Text("Skipped")
                                            .font(.caption2.weight(.semibold))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .foregroundStyle(theme.warning)
                                            .background(theme.warning.opacity(0.14))
                                            .clipShape(Capsule())
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(theme.surface)
                        }
                        .listStyle(.plain)
                        .scrollContentBackground(.hidden)
                    }
                }
            }
            .navigationTitle("Skipped Machines")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "Search exercises or equipment")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    if !excludedIDs.isEmpty {
                        Button("Clear All") {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            excludedIDs = []
                        }
                        .foregroundStyle(theme.accent)
                    }
                }
            }
        }
    }

    private func filterPill(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold).monospacedDigit())
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(selected ? theme.accent : theme.surface)
                .foregroundStyle(selected ? theme.accentText : theme.primaryText)
                .overlay(
                    Capsule()
                        .strokeBorder(selected ? theme.accent : theme.surfaceBorder, lineWidth: 1)
                )
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
