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
    @AppStorage("showGamification") private var showGamification: Bool = true

    @Query(sort: \Program.name) private var programs: [Program]
    @Query(sort: \WorkoutSession.startedAt, order: .reverse) private var sessions: [WorkoutSession]

    @State private var selectedProgramID: Int?
    @State private var selectedWeekNum: Int?
    @State private var selectedDayID: Int?
    @State private var didApplyInitialDefaults: Bool = false

    @State private var suggestedTarget: (programID: Int, weekNum: Int, dayID: Int)?
    @State private var showingPreview: Bool = false
    @State private var showingAdHocBuilder: Bool = false
    @State private var pendingAdHocDay: ProgramDay?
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

    private var sessionInputs: [SessionSummaryInput] {
        _ = homeRevision
        return sessions.compactMap { session in
            guard !session.isDeleted else { return nil }
            let logged = session.loggedSets.compactMap { ls -> LoggedSetSummaryInput? in
                guard !ls.isDeleted, let ex = ls.exercise else { return nil }
                return LoggedSetSummaryInput(
                    loggedAt: ls.loggedAt,
                    exerciseExternalID: ex.externalID,
                    exerciseName: ex.name,
                    weightLb: ls.weightLb,
                    reps: ls.reps,
                    isWarmup: ls.setType == .warmup,
                    countsTowardPR: ls.setType.countsTowardPR,
                    isPR: ls.isPR
                )
            }
            return SessionSummaryInput(
                startedAt: session.startedAt,
                endedAt: session.endedAt,
                isCompleted: !session.isOpen,
                dayLabel: session.programDay?.label ?? "Workout",
                programName: session.programDay?.program?.name,
                loggedSets: logged
            )
        }
    }

    private var plannedInputsForSelectedDay: [PlannedSetSummaryInput] {
        guard let day = selectedDay else { return [] }
        return day.sets
            .sorted { $0.externalID < $1.externalID }
            .compactMap { ps -> PlannedSetSummaryInput? in
                guard let ex = ps.exercise else { return nil }
                return PlannedSetSummaryInput(
                    exerciseExternalID: ex.externalID,
                    exerciseName: ex.name,
                    primaryMuscle: ex.primaryMuscle,
                    movementPattern: ex.movementPattern,
                    equipment: ex.equipment,
                    isWarmup: ps.setType == .warmup
                )
            }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()

                if programs.isEmpty {
                    emptyStateView
                } else {
                    let plannedInputs = plannedInputsForSelectedDay
                    let previewItems = GamificationEngine.buildPreviewItems(from: plannedInputs)
                    let snapshot = GamificationEngine.computeSnapshot(
                        sessions: sessionInputs,
                        plannedSetsForSelectedDay: plannedInputs,
                        selectedDayLabel: selectedDay?.label ?? "Workout",
                        selectedProgramName: selectedProgram?.name
                    )

                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            headerRow(snapshot: snapshot)

                            WeeklySnapshotBannerView(weekly: snapshot.weekly)

                            if let program = selectedProgram, let day = selectedDay {
                                Text(theme.heroSectionLabel)
                                    .font(.caption.weight(.bold))
                                    .tracking(theme.usesUppercaseHeaders ? 1.2 : 0)
                                    .foregroundStyle(theme.secondaryText)
                                    .padding(.top, 2)

                                WorkoutHeroCardView(
                                    programs: programs,
                                    selectedProgram: program,
                                    availableWeeks: availableWeeks,
                                    selectedWeekNum: selectedWeekNum ?? availableWeeks.first ?? 1,
                                    availableDays: availableDays,
                                    selectedDay: day,
                                    previewItems: previewItems,
                                    snapshot: snapshot,
                                    showGamification: showGamification,
                                    isShowingSuggestedSelection: isShowingSuggestedSelection,
                                    openSession: openSessionForSelectedDay,
                                    onSelectProgram: { newID in
                                        guard newID != selectedProgramID else { return }
                                        selectedProgramID = newID
                                        applyNextSuggestionForCurrentProgram()
                                    },
                                    onSelectWeek: { newWeek in
                                        guard newWeek != selectedWeekNum else { return }
                                        selectedWeekNum = newWeek
                                        selectedDayID = availableDays.first?.externalID
                                    },
                                    onSelectDay: { newDayID in
                                        selectedDayID = newDayID
                                    },
                                    onStartFresh: {
                                        activeLaunch = ActiveWorkoutLaunch(programDay: day, existingSession: nil)
                                    },
                                    onResumeSession: { session in
                                        activeLaunch = ActiveWorkoutLaunch(programDay: day, existingSession: session)
                                    },
                                    onAbandonTapped: { session in
                                        sessionToAbandon = session
                                        showAbandonDialog = true
                                    },
                                    onPreviewTapped: {
                                        showingPreview = true
                                    }
                                )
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

                            if showGamification {
                                DailyChallengeCardView(challenge: snapshot.challenge)
                            }

                            buildAdHocButton

                            if let program = selectedProgram {
                                ProgramASCIIArtDisclosureView(programName: program.name)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                        .padding(.bottom, 24)
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                if !didApplyInitialDefaults || selectedProgramID == nil {
                    applyInitialDefaults()
                    didApplyInitialDefaults = true
                }
                if sessions.isEmpty {
                    suggestedTarget = nil
                }
            }
            .onChange(of: programs.count) { _, _ in
                if selectedProgramID == nil || !programs.contains(where: { $0.externalID == selectedProgramID }) {
                    applyInitialDefaults()
                }
            }
            .onChange(of: sessions.count) { _, _ in
                if sessions.isEmpty {
                    suggestedTarget = nil
                }
            }
            .sheet(isPresented: $showingPreview) {
                if let program = selectedProgram, let day = selectedDay {
                    WorkoutPreviewSheet(programName: program.name, programDay: day)
                }
            }
            .sheet(isPresented: $showingAdHocBuilder, onDismiss: {
                if let day = pendingAdHocDay {
                    pendingAdHocDay = nil
                    activeLaunch = ActiveWorkoutLaunch(programDay: day, existingSession: nil)
                }
            }) {
                AdHocWorkoutBuilderSheet { newDay in
                    pendingAdHocDay = newDay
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

    private func headerRow(snapshot: GamificationSnapshot) -> some View {
        HStack(alignment: .center, spacing: 12) {
            IronArcadeWordmarkView()
            Spacer(minLength: 8)
            if showGamification {
                LevelXPPillView(
                    level: snapshot.level,
                    xpIntoLevel: snapshot.xpIntoLevel,
                    xpPerLevel: snapshot.xpPerLevel,
                    progressFraction: snapshot.progressFraction
                )
            }
        }
        .padding(.vertical, 4)
    }

    private var buildAdHocButton: some View {
        Button {
            showingAdHocBuilder = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "slider.horizontal.3")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.accent)
                Text(theme.usesUppercaseHeaders ? "BUILD AD-HOC WORKOUT" : "Build Ad-Hoc Workout")
                    .font(.system(.subheadline, design: theme.headerDesign).bold())
                    .foregroundStyle(theme.primaryText)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(theme.secondaryText)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(theme.surface)
            .overlay(
                RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                    .stroke(theme.surfaceBorder, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
        }
        .buttonStyle(.plain)
    }

    private var emptyStateView: some View {
        VStack(spacing: 14) {
            IronArcadeWordmarkView()
                .padding(.bottom, 8)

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
                .padding(.horizontal, 12)
        }
        .padding(28)
        .frame(maxWidth: .infinity)
        .background(theme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                .stroke(theme.surfaceBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
        .padding()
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

        let adHocID = AdHocWorkoutGenerator.reservedProgramID
        let recentProgramID =
            sessions.first(where: { !$0.isDeleted && !$0.loggedSets.isEmpty && $0.programDay?.program != nil && $0.programDay?.program?.externalID != adHocID })?.programDay?.program?.externalID
            ?? sessions.first(where: { !$0.isDeleted && !$0.loggedSets.isEmpty && $0.programDay?.program != nil })?.programDay?.program?.externalID
            ?? sessions.first(where: { !$0.isDeleted && $0.programDay?.program != nil && $0.programDay?.program?.externalID != adHocID })?.programDay?.program?.externalID
            ?? programs.first(where: { $0.externalID != adHocID })?.externalID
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

        let lastCompleted = sessions.first { session in
            !session.isDeleted &&
            session.programDay?.program?.externalID == program.externalID &&
            !session.isOpen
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
