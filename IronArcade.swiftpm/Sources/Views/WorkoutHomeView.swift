import SwiftUI
import SwiftData

private struct ActiveWorkoutLaunch: Identifiable {
    let id = UUID()
    let programDay: ProgramDay
    let existingSession: WorkoutSession?
}

struct WorkoutHomeView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Program.name) private var programs: [Program]
    @Query(sort: \WorkoutSession.startedAt, order: .reverse) private var sessions: [WorkoutSession]

    @State private var selectedProgramID: Int?
    @State private var selectedWeekNum: Int?
    @State private var selectedDayID: Int?
    @State private var didApplyInitialDefaults: Bool = false

    @State private var suggestedTarget: (programID: Int, weekNum: Int, dayID: Int)?
    @State private var showingPreview: Bool = false
    @State private var activeLaunch: ActiveWorkoutLaunch?
    @State private var sessionToAbandon: WorkoutSession?
    @State private var showAbandonDialog: Bool = false
    @State private var abandonError: String?
    @State private var homeRevision: Int = 0

    private var selectedProgram: Program? {
        if let selectedProgramID {
            return programs.first { $0.externalID == selectedProgramID }
        }
        return programs.first
    }

    private var availableWeeks: [Int] {
        guard let program = selectedProgram else { return [] }
        return Array(Set(program.days.map(\.weekNum))).sorted()
    }

    private var availableDays: [ProgramDay] {
        guard let program = selectedProgram, let week = selectedWeekNum else { return [] }
        return program.days
            .filter { $0.weekNum == week }
            .sorted {
                if $0.dayNum != $1.dayNum { return $0.dayNum < $1.dayNum }
                return $0.externalID < $1.externalID
            }
    }

    private var selectedDay: ProgramDay? {
        if let selectedDayID {
            return availableDays.first { $0.externalID == selectedDayID }
        }
        return availableDays.first
    }

    private var isShowingSuggestedSelection: Bool {
        guard let suggested = suggestedTarget,
              let program = selectedProgram,
              let week = selectedWeekNum,
              let day = selectedDay else {
            return false
        }
        return suggested.programID == program.externalID &&
            suggested.weekNum == week &&
            suggested.dayID == day.externalID
    }

    private var openSessionForSelectedDay: WorkoutSession? {
        _ = homeRevision
        guard let day = selectedDay else { return nil }
        return sessions.first { session in
            !session.isDeleted &&
            session.programDay?.externalID == day.externalID &&
            session.isOpen &&
            !session.loggedSets.isEmpty &&
            WorkoutLogic.isSameLocalDay(session.startedAt)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()

                if programs.isEmpty {
                    emptyStateView
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            Text(theme.usesUppercaseHeaders ? "SELECT YOUR BATTLE" : "Start a Workout")
                                .font(.system(.title2, design: theme.headerDesign).bold())
                                .foregroundStyle(theme.primaryText)
                                .tracking(theme.usesUppercaseHeaders ? 1.5 : 0)

                            pickerCard

                            if isShowingSuggestedSelection {
                                Label("Suggested based on your last session", systemImage: "lightbulb.fill")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(theme.secondaryText)
                                    .padding(.horizontal, 4)
                            }

                            if let day = selectedDay, let program = selectedProgram {
                                actionSection(program: program, day: day)
                            }

                            if let abandonError {
                                Text(abandonError)
                                    .font(.caption)
                                    .foregroundStyle(theme.warning)
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(theme.warning.opacity(0.12))
                                    .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
                            }

                            if let program = selectedProgram {
                                ProgramASCIIArtView(programName: program.name)
                                    .padding(.top, 4)
                            }
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle("Iron Arcade")
            .toolbarColorScheme(theme.colorScheme, for: .navigationBar)
            .onAppear {
                if !didApplyInitialDefaults || selectedProgramID == nil {
                    applyInitialDefaults()
                    didApplyInitialDefaults = true
                }
            }
            .onChange(of: programs.count) { _, _ in
                if selectedProgramID == nil || !programs.contains(where: { $0.externalID == selectedProgramID }) {
                    applyInitialDefaults()
                }
            }
            .sheet(isPresented: $showingPreview) {
                if let program = selectedProgram, let day = selectedDay {
                    WorkoutPreviewSheet(programName: program.name, programDay: day)
                }
            }
            .fullScreenCover(item: $activeLaunch) { launch in
                ActiveWorkoutView(
                    programDay: launch.programDay,
                    initialSession: launch.existingSession
                ) {
                    applyNextSuggestionForCurrentProgram()
                }
            }
            .confirmationDialog(
                "Abandon Open Session?",
                isPresented: $showAbandonDialog,
                titleVisibility: .visible,
                presenting: sessionToAbandon
            ) { session in
                Button("Abandon Session", role: .destructive) {
                    abandonOpenSession(session)
                }
                Button("Cancel", role: .cancel) {
                    sessionToAbandon = nil
                }
            } message: { session in
                let count = session.loggedSets.count
                let noun = count == 1 ? "set" : "sets"
                Text("This permanently deletes the unfinished session and its \(count) logged \(noun). It will no longer appear as open or affect your analytics, PR history, or suggestions.")
            }
        }
    }

    // MARK: - Subviews

    private var emptyStateView: some View {
        VStack(spacing: 14) {
            Image(systemName: "tray.and.arrow.down.fill")
                .font(.system(size: 46))
                .foregroundStyle(theme.accent)

            Text(theme.usesUppercaseHeaders ? "NO PROGRAMS YET" : "No Programs Yet")
                .font(.system(.title3, design: theme.headerDesign).bold())
                .foregroundStyle(theme.primaryText)

            Text("Go to Settings → Import JSON Seed / Backup to load your training programs and exercise library locally.")
                .font(.subheadline)
                .foregroundStyle(theme.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .padding(28)
        .background(theme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                .stroke(theme.surfaceBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
        .padding()
    }

    private var pickerCard: some View {
        VStack(spacing: 14) {
            pickerRow(title: "Program") {
                Picker("Program", selection: Binding(
                    get: { selectedProgram?.externalID ?? -1 },
                    set: { newID in
                        guard newID != selectedProgramID else { return }
                        selectedProgramID = newID
                        applyNextSuggestionForCurrentProgram()
                    }
                )) {
                    ForEach(programs, id: \.externalID) { program in
                        Text(program.name).tag(program.externalID)
                    }
                }
                .pickerStyle(.menu)
                .tint(theme.primaryText)
            }

            Divider().overlay(theme.surfaceBorder)

            pickerRow(title: "Week") {
                Picker("Week", selection: Binding(
                    get: { selectedWeekNum ?? availableWeeks.first ?? 1 },
                    set: { newWeek in
                        guard newWeek != selectedWeekNum else { return }
                        selectedWeekNum = newWeek
                        selectedDayID = availableDays.first?.externalID
                    }
                )) {
                    ForEach(availableWeeks, id: \.self) { week in
                        Text("Week \(week)").tag(week)
                    }
                }
                .pickerStyle(.menu)
                .tint(theme.primaryText)
            }

            Divider().overlay(theme.surfaceBorder)

            pickerRow(title: "Day") {
                Picker("Day", selection: Binding(
                    get: { selectedDay?.externalID ?? -1 },
                    set: { newDayID in
                        selectedDayID = newDayID
                    }
                )) {
                    ForEach(availableDays, id: \.externalID) { day in
                        Text(day.label).tag(day.externalID)
                    }
                }
                .pickerStyle(.menu)
                .tint(theme.primaryText)
            }
        }
        .padding()
        .background(theme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                .stroke(theme.surfaceBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
    }

    private func pickerRow<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack {
            Text(theme.usesUppercaseHeaders ? title.uppercased() : title)
                .font(.caption.weight(.bold))
                .foregroundStyle(theme.secondaryText)
            Spacer()
            content()
        }
    }

    private func actionSection(program: Program, day: ProgramDay) -> some View {
        VStack(spacing: 12) {
            if let openSession = openSessionForSelectedDay {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(theme.warning)
                        Text("Open session from today • \(openSession.loggedSets.count) sets logged")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(theme.primaryText)
                    }

                    HStack(spacing: 10) {
                        Button {
                            activeLaunch = ActiveWorkoutLaunch(programDay: day, existingSession: openSession)
                        } label: {
                            Text(theme.usesUppercaseHeaders ? "RESUME SESSION" : "Resume Session")
                                .font(.system(.subheadline, design: theme.headerDesign).bold())
                                .foregroundStyle(theme.accentText)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(theme.accent)
                                .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
                        }

                        Button {
                            activeLaunch = ActiveWorkoutLaunch(programDay: day, existingSession: nil)
                        } label: {
                            Text(theme.usesUppercaseHeaders ? "START FRESH" : "Start Fresh")
                                .font(.system(.subheadline, design: theme.headerDesign).bold())
                                .foregroundStyle(theme.primaryText)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(theme.surface)
                                .overlay(
                                    RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                                        .stroke(theme.surfaceBorder, lineWidth: 1)
                                )
                                .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
                        }
                    }

                    Button(role: .destructive) {
                        sessionToAbandon = openSession
                        showAbandonDialog = true
                    } label: {
                        Label(
                            theme.usesUppercaseHeaders ? "ABANDON SESSION" : "Abandon Session",
                            systemImage: "trash"
                        )
                        .font(.system(.subheadline, design: theme.headerDesign).weight(.semibold))
                        .foregroundStyle(Color.red)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Color.red.opacity(0.08))
                        .overlay(
                            RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                                .stroke(Color.red.opacity(0.35), lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
                    }
                }
                .padding()
                .background(theme.warning.opacity(0.1))
                .overlay(
                    RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                        .stroke(theme.warning.opacity(0.45), lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
            } else {
                Button {
                    activeLaunch = ActiveWorkoutLaunch(programDay: day, existingSession: nil)
                } label: {
                    Text(theme.usesUppercaseHeaders ? "START SESSION" : "Start Session")
                        .font(.system(.headline, design: theme.headerDesign).bold())
                        .tracking(theme.usesUppercaseHeaders ? 1.5 : 0)
                        .foregroundStyle(theme.accentText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(theme.accent)
                        .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
                }
            }

            Button {
                showingPreview = true
            } label: {
                Label(
                    theme.usesUppercaseHeaders ? "WORKOUT PREVIEW" : "Workout Preview",
                    systemImage: "eye"
                )
                .font(.system(.subheadline, design: theme.headerDesign).bold())
                .foregroundStyle(theme.accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(theme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                        .stroke(theme.accent.opacity(0.55), lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
            }
            .accessibilityHint("Preview \(program.name) \(day.label)")
        }
    }

    // MARK: - Smart Defaults & Session Actions

    private func abandonOpenSession(_ session: WorkoutSession) {
        RestNotificationManager.shared.cancelRestNotification()
        modelContext.delete(session)
        do {
            try modelContext.save()
            abandonError = nil
            sessionToAbandon = nil
            homeRevision += 1
        } catch {
            abandonError = "Could not abandon session: \(error.localizedDescription)"
            sessionToAbandon = nil
        }
    }

    private func applyInitialDefaults() {
        guard !programs.isEmpty else {
            selectedProgramID = nil
            selectedWeekNum = nil
            selectedDayID = nil
            suggestedTarget = nil
            return
        }

        // Most recently used program (prefer sessions with logged sets, then any session).
        let recentProgramID =
            sessions.first(where: { !$0.loggedSets.isEmpty && $0.programDay?.program != nil })?.programDay?.program?.externalID
            ?? sessions.first(where: { $0.programDay?.program != nil })?.programDay?.program?.externalID
            ?? programs.first?.externalID

        selectedProgramID = recentProgramID
        applyNextSuggestionForCurrentProgram()
    }

    private func applyNextSuggestionForCurrentProgram() {
        guard let program = selectedProgram else {
            selectedWeekNum = nil
            selectedDayID = nil
            suggestedTarget = nil
            return
        }

        let weeks = Array(Set(program.days.map(\.weekNum))).sorted()
        guard !weeks.isEmpty else {
            selectedWeekNum = nil
            selectedDayID = nil
            suggestedTarget = nil
            return
        }

        // Find the most recently completed session in this program.
        let lastCompleted = sessions.first { session in
            session.programDay?.program?.externalID == program.externalID && !session.isOpen
        }

        if let lastDay = lastCompleted?.programDay {
            let daysInWeek = program.days
                .filter { $0.weekNum == lastDay.weekNum }
                .sorted { $0.dayNum < $1.dayNum }

            if let nextInWeek = daysInWeek.first(where: { $0.dayNum > lastDay.dayNum }) {
                selectedWeekNum = nextInWeek.weekNum
                selectedDayID = nextInWeek.externalID
                suggestedTarget = (program.externalID, nextInWeek.weekNum, nextInWeek.externalID)
                return
            }

            let nextWeek: Int
            if let idx = weeks.firstIndex(of: lastDay.weekNum), idx + 1 < weeks.count {
                nextWeek = weeks[idx + 1]
            } else {
                nextWeek = weeks[0]
            }

            let firstNextDay = program.days
                .filter { $0.weekNum == nextWeek }
                .sorted { $0.dayNum < $1.dayNum }
                .first

            selectedWeekNum = nextWeek
            selectedDayID = firstNextDay?.externalID
            if let firstNextDay {
                suggestedTarget = (program.externalID, nextWeek, firstNextDay.externalID)
            } else {
                suggestedTarget = nil
            }
        } else {
            // No completed sessions yet for this program.
            let firstWeek = weeks[0]
            let firstDay = program.days
                .filter { $0.weekNum == firstWeek }
                .sorted { $0.dayNum < $1.dayNum }
                .first
            selectedWeekNum = firstWeek
            selectedDayID = firstDay?.externalID
            suggestedTarget = nil
        }
    }
}
