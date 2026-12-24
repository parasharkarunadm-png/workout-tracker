import SwiftUI
import SwiftData
import UIKit

struct ActiveWorkoutView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @AppStorage("defaultRestSeconds") private var defaultRestSeconds: Int = 90
    @AppStorage("restNotificationsEnabled") private var restNotificationsEnabled: Bool = true
    @StateObject private var notifications = RestNotificationManager.shared

    let programDay: ProgramDay
    let initialSession: WorkoutSession?
    let onFinished: () -> Void

    @State private var activeSession: WorkoutSession?
    @State private var pendingStartedAt: Date = .now
    @State private var pendingSwaps: [Int: Int] = [:]
    @State private var swappedExercisesByID: [Int: Exercise] = [:]
    @State private var lastSetTime: Date?
    @State private var lastSetTimeByExercise: [Int: Date] = [:]
    @State private var expandedSlotIDs: Set<Int> = []
    @State private var stateRevision: Int = 0

    @State private var swapTargetSlot: ExerciseSlot?
    @State private var showSkippedAlert: Bool = false
    @State private var skippedExerciseNames: [String] = []
    @State private var showDiscardEmptyAlert: Bool = false
    @State private var showLeaveDialog: Bool = false
    @State private var showAbandonConfirm: Bool = false
    @State private var showPermissionInfoAlert: Bool = false
    @State private var completedSummary: WorkoutSummaryData?
    @State private var didInitialize: Bool = false
    @State private var errorMessage: String?

    private let restPresets = [60, 90, 120, 180]

    private var slots: [ExerciseSlot] {
        var bucket: [Int: (Exercise, [ProgramSet], Int)] = [:]
        for ps in programDay.sets {
            guard let ex = ps.exercise else { continue }
            if var entry = bucket[ex.externalID] {
                entry.1.append(ps)
                if ps.externalID < entry.2 { entry.2 = ps.externalID }
                bucket[ex.externalID] = entry
            } else {
                bucket[ex.externalID] = (ex, [ps], ps.externalID)
            }
        }

        let orderedEntries = bucket.values.sorted { $0.2 < $1.2 }

        return orderedEntries.map { ex, sets, _ in
            let sortedSets = sets.sorted {
                if $0.setType.sortPriority != $1.setType.sortPriority {
                    return $0.setType.sortPriority < $1.setType.sortPriority
                }
                if $0.setNum != $1.setNum { return $0.setNum < $1.setNum }
                return $0.externalID < $1.externalID
            }
            let labels = WorkoutLogic.labelSets(sortedSets.map(\.setType))
            return ExerciseSlot(
                id: ex.externalID,
                originalExercise: ex,
                plannedSets: sortedSets,
                setLabels: labels
            )
        }
    }

    private var sessionStartDate: Date {
        activeSession?.startedAt ?? pendingStartedAt
    }

    private var sessionLoggedSets: [LoggedSet] {
        _ = stateRevision
        return activeSession?.loggedSets ?? []
    }

    private func effectiveExercise(for slot: ExerciseSlot) -> Exercise {
        guard let swappedID = pendingSwaps[slot.id],
              let cached = swappedExercisesByID[swappedID] else {
            return slot.originalExercise
        }
        return cached
    }

    private var loggedExerciseIDs: Set<Int> {
        Set(sessionLoggedSets.compactMap { $0.exercise?.externalID })
    }

    var body: some View {
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()

                VStack(spacing: 0) {
                    persistentTimerHeader

                    ScrollView {
                        VStack(spacing: 12) {
                            if let errorMessage {
                                Text(errorMessage)
                                    .font(.caption)
                                    .foregroundStyle(theme.warning)
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(theme.warning.opacity(0.12))
                                    .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
                            }

                            ForEach(slots) { slot in
                                let effective = effectiveExercise(for: slot)
                                let isSwapped = effective.externalID != slot.originalExercise.externalID
                                let plannedIDs = Set(slot.plannedSets.map(\.externalID))

                                let loggedPlannedByPSID: [Int: LoggedSet] = sessionLoggedSets.reduce(into: [:]) { acc, ls in
                                    if let psid = ls.programSetExternalID, plannedIDs.contains(psid) {
                                        acc[psid] = ls
                                    }
                                }

                                let adHocForSlot = sessionLoggedSets
                                    .filter {
                                        $0.programSetExternalID == nil &&
                                        $0.exercise?.externalID == effective.externalID
                                    }
                                    .sorted {
                                        if $0.loggedAt != $1.loggedAt { return $0.loggedAt < $1.loggedAt }
                                        return $0.externalID < $1.externalID
                                    }

                                let slotHasLoggedSets = !loggedPlannedByPSID.isEmpty || !adHocForSlot.isEmpty

                                ExerciseCardView(
                                    slot: slot,
                                    effectiveExercise: effective,
                                    isSwapped: isSwapped,
                                    loggedPlannedByPSID: loggedPlannedByPSID,
                                    adHocLoggedSets: adHocForSlot,
                                    historicalBest: historicalBest(for: effective),
                                    isExpanded: expandedSlotIDs.contains(slot.id),
                                    canSwap: !slotHasLoggedSets,
                                    onToggleExpand: {
                                        withAnimation(.easeInOut(duration: 0.2)) {
                                            if expandedSlotIDs.contains(slot.id) {
                                                expandedSlotIDs.remove(slot.id)
                                            } else {
                                                expandedSlotIDs.insert(slot.id)
                                            }
                                        }
                                    },
                                    onSwapTapped: {
                                        guard !slotHasLoggedSets else { return }
                                        swapTargetSlot = slot
                                    },
                                    onUndoLastSet: {
                                        undoLastSet(for: slot, effectiveExercise: effective)
                                    },
                                    onLogPlannedSet: { ps, weight, reps, rir in
                                        logSet(
                                            exercise: effective,
                                            programSet: ps,
                                            setNum: ps.setNum,
                                            setType: ps.setType,
                                            weightLb: weight,
                                            reps: reps,
                                            rir: rir
                                        )
                                    },
                                    onLogAdHocSet: { setType, weight, reps, rir in
                                        let nextNum = adHocForSlot.count + 1
                                        logSet(
                                            exercise: effective,
                                            programSet: nil,
                                            setNum: nextNum,
                                            setType: setType,
                                            weightLb: weight,
                                            reps: reps,
                                            rir: rir
                                        )
                                    }
                                )
                            }

                            finishSection
                        }
                        .padding()
                    }
                    .scrollDismissesKeyboard(.interactively)
                }
            }
            .navigationTitle(programDay.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(theme.colorScheme, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        handleExitTapped()
                    } label: {
                        Text((activeSession == nil || sessionLoggedSets.isEmpty) ? "Close" : "Leave")
                            .foregroundStyle(theme.secondaryText)
                    }
                }

                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        dismissKeyboard()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(theme.accent)
                }
            }
            .onAppear {
                guard !didInitialize else { return }
                didInitialize = true
                initializeState()
            }
            .sheet(item: $swapTargetSlot) { slot in
                SwapExerciseSheet(
                    originalExercise: slot.originalExercise,
                    currentExercise: effectiveExercise(for: slot),
                    programDay: programDay,
                    currentSwaps: pendingSwaps,
                    loggedExerciseIDs: loggedExerciseIDs
                ) { chosen in
                    applySwap(slot: slot, newExercise: chosen)
                }
            }
            .alert("Skipped Exercises", isPresented: $showSkippedAlert) {
                Button("Keep Lifting", role: .cancel) {}
                Button("Finish Anyway") { finishSession() }
            } message: {
                Text("No sets logged for:\n• \(skippedExerciseNames.joined(separator: "\n• "))")
            }
            .alert("Leave Without Saving?", isPresented: $showDiscardEmptyAlert) {
                Button("Stay", role: .cancel) {}
                Button("Leave", role: .destructive) {
                    notifications.cancelRestNotification()
                    if let session = activeSession, session.loggedSets.isEmpty {
                        modelContext.delete(session)
                        saveContext()
                        activeSession = nil
                    }
                    dismiss()
                }
            } message: {
                Text("No sets have been logged yet, so no workout session will be saved.")
            }
            .confirmationDialog(
                "Leave Workout?",
                isPresented: $showLeaveDialog,
                titleVisibility: .visible
            ) {
                Button("Save & Leave (Resume Later)") {
                    notifications.cancelRestNotification()
                    dismiss()
                }
                Button("Abandon Session", role: .destructive) {
                    abandonSession()
                }
                Button("Keep Working Out", role: .cancel) {}
            } message: {
                let count = sessionLoggedSets.count
                let noun = count == 1 ? "set" : "sets"
                Text("You have \(count) logged \(noun). Save to resume later, or abandon to permanently delete this session and its sets.")
            }
            .confirmationDialog(
                "Abandon Session?",
                isPresented: $showAbandonConfirm,
                titleVisibility: .visible
            ) {
                Button("Abandon Session", role: .destructive) {
                    abandonSession()
                }
                Button("Keep Working Out", role: .cancel) {}
            } message: {
                let count = sessionLoggedSets.count
                let noun = count == 1 ? "set" : "sets"
                Text("This permanently deletes this unfinished session and its \(count) logged \(noun) so they won't affect your analytics, PR history, or next-day suggestions.")
            }
            .alert("Rest Notifications Disabled", isPresented: $showPermissionInfoAlert) {
                Button("OK", role: .cancel) {}
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    Button("Open Settings") {
                        UIApplication.shared.open(url)
                    }
                }
            } message: {
                Text("Notifications are turned off for Iron Arcade. The in-app rest timer still tracks elapsed time accurately.")
            }
            .fullScreenCover(item: $completedSummary) { summary in
                WorkoutSummaryView(summary: summary) {
                    completedSummary = nil
                    onFinished()
                    dismiss()
                }
            }
        }
    }

    // MARK: - Persistent Timer Header

    private var persistentTimerHeader: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { context in
            let now = context.date
            let sessionElapsed = max(0, Int(now.timeIntervalSince(sessionStartDate)))
            let restElapsed = lastSetTime.map { max(0, Int(now.timeIntervalSince($0))) }
            let restReady = restElapsed.map { $0 >= defaultRestSeconds && defaultRestSeconds > 0 } ?? false

            VStack(spacing: 8) {
                HStack(spacing: 16) {
                    timerBlock(
                        label: theme.usesUppercaseHeaders ? "SESSION" : "Session",
                        value: WorkoutLogic.formatDuration(seconds: sessionElapsed),
                        color: theme.primaryText
                    )

                    Divider()
                        .frame(height: 30)
                        .overlay(theme.surfaceBorder)

                    timerBlock(
                        label: restReady
                            ? (theme.usesUppercaseHeaders ? "REST • READY" : "Rest • Ready")
                            : (theme.usesUppercaseHeaders ? "REST" : "Rest"),
                        value: restElapsed.map { WorkoutLogic.formatDuration(seconds: $0) } ?? "--:--",
                        color: restReady ? theme.success : (restElapsed == nil ? theme.secondaryText : theme.accent)
                    )
                }

                HStack(spacing: 10) {
                    Button {
                        restNotificationsEnabled.toggle()
                        if !restNotificationsEnabled {
                            notifications.cancelRestNotification()
                        } else if notifications.authorizationStatus == .denied {
                            showPermissionInfoAlert = true
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: restNotificationsEnabled && notifications.authorizationStatus != .denied ? "bell.fill" : "bell.slash")
                            Text(restNotificationsEnabled ? "Alert On" : "Alert Off")
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(restNotificationsEnabled ? theme.accent : theme.secondaryText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(theme.background.opacity(0.65))
                        .clipShape(Capsule())
                    }

                    Menu {
                        ForEach(restPresets, id: \.self) { secs in
                            Button {
                                defaultRestSeconds = secs
                            } label: {
                                if defaultRestSeconds == secs {
                                    Label("\(secs)s", systemImage: "checkmark")
                                } else {
                                    Text("\(secs)s")
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "timer")
                            Text("Target \(defaultRestSeconds)s")
                                .monospacedDigit()
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(theme.primaryText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(theme.background.opacity(0.65))
                        .clipShape(Capsule())
                    }

                    Spacer()

                    Text("\(sessionLoggedSets.count) logged")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(theme.secondaryText)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 10)
            .background(theme.surface)
            .overlay(alignment: .bottom) {
                Divider().overlay(theme.surfaceBorder)
            }
        }
    }

    private func timerBlock(label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(theme.secondaryText)
            Text(value)
                .font(.system(.title2, design: theme.headerDesign).bold().monospacedDigit())
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var finishSection: some View {
        VStack(spacing: 10) {
            Button {
                handleFinishTapped()
            } label: {
                Text(theme.usesUppercaseHeaders ? "FINISH SESSION" : "Finish Session")
                    .font(.system(.headline, design: theme.headerDesign).bold())
                    .foregroundStyle(theme.accentText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(activeSession == nil || sessionLoggedSets.isEmpty ? theme.secondaryText.opacity(0.4) : theme.accent)
                    .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
            }
            .padding(.top, 6)

            if activeSession == nil || sessionLoggedSets.isEmpty {
                Text("Log your first set to start saving this session.")
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)
            } else {
                Button(role: .destructive) {
                    showAbandonConfirm = true
                } label: {
                    Text(theme.usesUppercaseHeaders ? "ABANDON SESSION" : "Abandon Session")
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
        }
        .padding(.bottom, 24)
    }

    // MARK: - Initialization & Helpers

    private func initializeState() {
        if let existing = initialSession {
            activeSession = existing
            pendingStartedAt = existing.startedAt
            pendingSwaps = existing.swaps
            loadSwappedExercises(for: existing.swaps)
            recomputeRestTimers(from: existing.loggedSets)
        } else {
            activeSession = nil
            pendingStartedAt = .now
            pendingSwaps = [:]
            swappedExercisesByID = [:]
            lastSetTime = nil
            lastSetTimeByExercise = [:]
        }

        if let firstSlot = slots.first {
            expandedSlotIDs = [firstSlot.id]
        }

        Task {
            await notifications.refreshAuthorizationStatus()
        }
    }

    private func recomputeRestTimers(from sets: [LoggedSet]) {
        lastSetTime = sets.map(\.loggedAt).max()
        var byEx: [Int: Date] = [:]
        for ls in sets {
            guard let exID = ls.exercise?.externalID else { continue }
            if let existing = byEx[exID] {
                if ls.loggedAt > existing { byEx[exID] = ls.loggedAt }
            } else {
                byEx[exID] = ls.loggedAt
            }
        }
        lastSetTimeByExercise = byEx
    }

    private func nextSessionExternalID() -> Int {
        var descriptor = FetchDescriptor<WorkoutSession>(
            sortBy: [SortDescriptor(\.externalID, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        let maxID = (try? modelContext.fetch(descriptor).first?.externalID) ?? 0
        return maxID + 1
    }

    private func nextLoggedSetExternalID() -> Int {
        var descriptor = FetchDescriptor<LoggedSet>(
            sortBy: [SortDescriptor(\.externalID, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        let maxID = (try? modelContext.fetch(descriptor).first?.externalID) ?? 0
        return maxID + 1
    }

    private func allPriorSnapshots(for exercise: Exercise, excludingSessionID: Int? = nil) -> [SetPerformanceSnapshot] {
        return exercise.loggedSets.compactMap { ls in
            if let excludingSessionID, ls.session?.externalID == excludingSessionID {
                return nil
            }
            return SetPerformanceSnapshot(weightLb: ls.weightLb, reps: ls.reps, setType: ls.setType)
        }
    }

    private func historicalBest(for exercise: Exercise) -> SetPerformanceSnapshot? {
        let snapshots = allPriorSnapshots(
            for: exercise,
            excludingSessionID: activeSession?.externalID
        )
        return WorkoutLogic.bestSet(from: snapshots)
    }

    // MARK: - Actions

    private func ensureSession() -> WorkoutSession {
        if let activeSession {
            return activeSession
        }
        let session = WorkoutSession(
            externalID: nextSessionExternalID(),
            startedAt: pendingStartedAt,
            swaps: pendingSwaps,
            programDay: programDay
        )
        modelContext.insert(session)
        activeSession = session
        return session
    }

    private func loadSwappedExercises(for swapMap: [Int: Int]) {
        var cache: [Int: Exercise] = [:]
        for swappedID in Set(swapMap.values) {
            let descriptor = FetchDescriptor<Exercise>(
                predicate: #Predicate { $0.externalID == swappedID }
            )
            if let exercise = try? modelContext.fetch(descriptor).first {
                cache[swappedID] = exercise
            }
        }
        swappedExercisesByID = cache
    }

    private func applySwap(slot: ExerciseSlot, newExercise: Exercise) {
        if newExercise.externalID == slot.originalExercise.externalID {
            pendingSwaps.removeValue(forKey: slot.id)
        } else {
            pendingSwaps[slot.id] = newExercise.externalID
            swappedExercisesByID[newExercise.externalID] = newExercise
        }

        let activeIDs = Set(pendingSwaps.values)
        swappedExercisesByID = swappedExercisesByID.filter { activeIDs.contains($0.key) }

        if let activeSession {
            activeSession.swaps = pendingSwaps
            saveContext()
        }
        stateRevision += 1
    }

    private func logSet(
        exercise: Exercise,
        programSet: ProgramSet?,
        setNum: Int,
        setType: SetType,
        weightLb: Double,
        reps: Int,
        rir: Int?
    ) {
        // Compute PR against ALL strictly prior logged sets for this exercise before inserting.
        let priorSnapshots = allPriorSnapshots(for: exercise)
        let isPR = WorkoutLogic.isPR(
            weightLb: weightLb,
            reps: reps,
            setType: setType,
            previousSets: priorSnapshots
        )

        // Create session only on the very first logged set (no orphan empty sessions!).
        let session = ensureSession()
        let now = Date.now
        let previousForEx = lastSetTimeByExercise[exercise.externalID]
        let restSecs = previousForEx.map { max(0, Int(now.timeIntervalSince($0))) }

        let loggedSet = LoggedSet(
            externalID: nextLoggedSetExternalID(),
            programSetExternalID: programSet?.externalID,
            setNum: setNum,
            weightLb: weightLb,
            reps: reps,
            rir: rir,
            restSecs: restSecs,
            isPR: isPR,
            setType: setType,
            loggedAt: now,
            session: session,
            exercise: exercise
        )
        modelContext.insert(loggedSet)
        saveContext()

        lastSetTime = now
        lastSetTimeByExercise[exercise.externalID] = now
        stateRevision += 1
        dismissKeyboard()

        if isPR {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } else {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }

        if restNotificationsEnabled && defaultRestSeconds > 0 {
            let exName = exercise.name
            let targetSecs = defaultRestSeconds
            Task {
                await notifications.scheduleRestNotification(afterSeconds: targetSecs, exerciseName: exName)
            }
        }
    }

    private func undoLastSet(for slot: ExerciseSlot, effectiveExercise: Exercise) {
        guard let session = activeSession else { return }
        let plannedIDs = Set(slot.plannedSets.map(\.externalID))

        let candidates = session.loggedSets.filter { ls in
            if let psid = ls.programSetExternalID, plannedIDs.contains(psid) {
                return true
            }
            if ls.programSetExternalID == nil && ls.exercise?.externalID == effectiveExercise.externalID {
                return true
            }
            return false
        }

        guard let latest = candidates.max(by: {
            if $0.loggedAt != $1.loggedAt { return $0.loggedAt < $1.loggedAt }
            return $0.externalID < $1.externalID
        }) else {
            return
        }

        let deletedID = latest.externalID
        modelContext.delete(latest)
        saveContext()

        notifications.cancelRestNotification()
        let remainingSets = session.loggedSets.filter { $0.externalID != deletedID }
        recomputeRestTimers(from: remainingSets)
        stateRevision += 1

        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func handleExitTapped() {
        if let session = activeSession, !session.loggedSets.isEmpty {
            showLeaveDialog = true
            return
        }
        notifications.cancelRestNotification()
        if let session = activeSession, session.loggedSets.isEmpty {
            modelContext.delete(session)
            saveContext()
            activeSession = nil
        }
        dismiss()
    }

    private func abandonSession() {
        notifications.cancelRestNotification()
        if let session = activeSession {
            modelContext.delete(session)
            saveContext()
            guard errorMessage == nil else { return }
            activeSession = nil
        }
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        dismiss()
    }

    private func handleFinishTapped() {
        guard activeSession != nil, !sessionLoggedSets.isEmpty else {
            showDiscardEmptyAlert = true
            return
        }

        let skipped = slots.compactMap { slot -> String? in
            let plannedIDs = Set(slot.plannedSets.map(\.externalID))
            let effective = effectiveExercise(for: slot)
            let hasPlanned = sessionLoggedSets.contains { ls in
                guard let psid = ls.programSetExternalID else { return false }
                return plannedIDs.contains(psid)
            }
            let hasAdHoc = sessionLoggedSets.contains { ls in
                ls.programSetExternalID == nil && ls.exercise?.externalID == effective.externalID
            }
            return (hasPlanned || hasAdHoc) ? nil : effective.name
        }

        if !skipped.isEmpty {
            skippedExerciseNames = skipped
            showSkippedAlert = true
        } else {
            finishSession()
        }
    }

    private func finishSession() {
        guard let session = activeSession else {
            notifications.cancelRestNotification()
            dismiss()
            return
        }

        let ended = Date.now
        let elapsedSeconds = max(0, Int(ended.timeIntervalSince(session.startedAt)))
        let durationMins = max(1, elapsedSeconds / 60)

        session.endedAt = ended
        session.durationMins = durationMins
        saveContext()

        notifications.cancelRestNotification()
        UINotificationFeedbackGenerator().notificationOccurred(.success)

        let sets = session.loggedSets
        let totalVolume = sets.reduce(0.0) { $0 + ($1.weightLb * Double($1.reps)) }
        let prHighlights = sets
            .filter(\.isPR)
            .sorted { $0.loggedAt < $1.loggedAt }
            .map { (exerciseName: $0.exercise?.name ?? "Exercise", weightLb: $0.weightLb, reps: $0.reps) }

        let positiveRests = sets.compactMap(\.restSecs).filter { $0 > 0 }
        let avgRest = positiveRests.isEmpty ? nil : positiveRests.reduce(0, +) / positiveRests.count

        completedSummary = WorkoutSummaryData(
            programName: programDay.program?.name ?? "Program",
            dayLabel: programDay.label,
            durationSeconds: elapsedSeconds,
            totalSets: sets.count,
            totalVolumeLb: totalVolume,
            prHighlights: prHighlights,
            avgRestSeconds: avgRest,
            notes: session.notes
        )
    }

    private func saveContext() {
        do {
            try modelContext.save()
            errorMessage = nil
        } catch {
            errorMessage = "Save failed: \(error.localizedDescription)"
        }
    }

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil,
            from: nil,
            for: nil
        )
    }
}
