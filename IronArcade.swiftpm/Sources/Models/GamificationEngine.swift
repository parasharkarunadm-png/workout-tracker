import Foundation

// MARK: - Pure Value Inputs (zero SwiftData dependency for standalone testing)

struct LoggedSetSummaryInput: Equatable {
    let loggedAt: Date
    let exerciseExternalID: Int
    let exerciseName: String
    let weightLb: Double
    let reps: Int
    let isWarmup: Bool
    let countsTowardPR: Bool
    let isPR: Bool
}

struct SessionSummaryInput: Equatable {
    let startedAt: Date
    let endedAt: Date?
    let isCompleted: Bool
    let dayLabel: String
    let programName: String?
    let loggedSets: [LoggedSetSummaryInput]

    init(
        startedAt: Date,
        endedAt: Date?,
        isCompleted: Bool,
        dayLabel: String,
        programName: String? = nil,
        loggedSets: [LoggedSetSummaryInput]
    ) {
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.isCompleted = isCompleted
        self.dayLabel = dayLabel
        self.programName = programName
        self.loggedSets = loggedSets
    }
}

struct PlannedSetSummaryInput: Equatable {
    let exerciseExternalID: Int
    let exerciseName: String
    let primaryMuscle: String
    let movementPattern: String
    let equipment: String
    let isWarmup: Bool
}

// MARK: - Output Snapshots

struct ExercisePreviewItem: Identifiable, Equatable {
    let id: Int
    let orderIndex: Int
    let name: String
    let setCount: Int
    let workingSetCount: Int
    let iconSystemName: String
}

struct WeeklySnapshot: Equatable {
    let completedWorkouts: Int
    let nonWarmupSets: Int
    let totalVolumeLb: Double
    let lastCompletedProgramName: String?
    let lastCompletedDayLabel: String?
    let lastCompletedRelativeLabel: String

    init(
        completedWorkouts: Int,
        nonWarmupSets: Int,
        totalVolumeLb: Double,
        lastCompletedProgramName: String? = nil,
        lastCompletedDayLabel: String?,
        lastCompletedRelativeLabel: String
    ) {
        self.completedWorkouts = completedWorkouts
        self.nonWarmupSets = nonWarmupSets
        self.totalVolumeLb = totalVolumeLb
        self.lastCompletedProgramName = lastCompletedProgramName
        self.lastCompletedDayLabel = lastCompletedDayLabel
        self.lastCompletedRelativeLabel = lastCompletedRelativeLabel
    }
}

struct DailyChallenge: Equatable {
    let title: String
    let bonusXP: Int?
}

struct GamificationSnapshot: Equatable {
    let totalXP: Int
    let level: Int
    let xpIntoLevel: Int
    let xpPerLevel: Int
    let progressFraction: Double
    let estimatedSessionXP: Int
    let difficultyLabel: String
    let weekly: WeeklySnapshot
    let challenge: DailyChallenge
}

// MARK: - Gamification Engine

enum GamificationEngine {
    static let xpPerCompletedSession = 50
    static let xpPerNonWarmupSet = 10
    static let xpPerPR = 75
    static let completionBonusXP = 100
    /// Linear, transparent curve: every 500 XP advances 1 level (Level 1 = 0–499, Level 2 = 500–999, ...).
    static let xpPerLevel = 500

    private static let compoundPatterns: Set<String> = [
        "push_horizontal", "push_vertical", "pull_horizontal", "pull_vertical",
        "hinge", "squat", "push", "pull", "compound", "olympic", "carry"
    ]

    static func computeSnapshot(
        sessions: [SessionSummaryInput],
        plannedSetsForSelectedDay: [PlannedSetSummaryInput],
        selectedDayLabel: String,
        selectedProgramName: String? = nil,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> GamificationSnapshot {
        let allLoggedSets = sessions.flatMap(\.loggedSets)
        let completedSessions = sessions.filter(\.isCompleted)
        let nonWarmupSetsCount = allLoggedSets.reduce(0) { $0 + ($1.isWarmup ? 0 : 1) }
        let prCount = allLoggedSets.reduce(0) { $0 + ($1.isPR ? 1 : 0) }

        let totalXP =
            completedSessions.count * xpPerCompletedSession +
            nonWarmupSetsCount * xpPerNonWarmupSet +
            prCount * xpPerPR

        let level = 1 + (totalXP / xpPerLevel)
        let xpIntoLevel = totalXP % xpPerLevel
        let progressFraction = Double(xpIntoLevel) / Double(xpPerLevel)

        let workingPlannedCount = plannedSetsForSelectedDay.reduce(0) { $0 + ($1.isWarmup ? 0 : 1) }
        let estimatedSessionXP = plannedSetsForSelectedDay.isEmpty
            ? 0
            : (xpPerCompletedSession + workingPlannedCount * xpPerNonWarmupSet + completionBonusXP)

        let difficultyLabel = computeDifficulty(for: plannedSetsForSelectedDay)

        let weekly = computeWeeklySnapshot(
            sessions: sessions,
            referenceDate: referenceDate,
            calendar: calendar
        )

        let challenge = computeDailyChallenge(
            sessions: sessions,
            plannedSetsForSelectedDay: plannedSetsForSelectedDay,
            selectedDayLabel: selectedDayLabel,
            selectedProgramName: selectedProgramName,
            estimatedSessionXP: estimatedSessionXP,
            hasPriorActivity: !completedSessions.isEmpty || nonWarmupSetsCount > 0
        )

        return GamificationSnapshot(
            totalXP: totalXP,
            level: level,
            xpIntoLevel: xpIntoLevel,
            xpPerLevel: xpPerLevel,
            progressFraction: progressFraction,
            estimatedSessionXP: estimatedSessionXP,
            difficultyLabel: difficultyLabel,
            weekly: weekly,
            challenge: challenge
        )
    }

    static func computeDifficulty(for plannedSets: [PlannedSetSummaryInput]) -> String {
        guard !plannedSets.isEmpty else { return "Light" }
        let total = plannedSets.count
        let working = plannedSets.reduce(0) { $0 + ($1.isWarmup ? 0 : 1) }
        let compoundCount = plannedSets.reduce(0) { count, ps in
            let pattern = ps.movementPattern.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return count + (compoundPatterns.contains(pattern) ? 1 : 0)
        }
        let compoundRatio = Double(compoundCount) / Double(total)
        let score = Double(working) + compoundRatio * 6.0

        if total >= 22 || score >= 21.0 {
            return "Hard"
        }
        if total >= 13 || score >= 13.0 {
            return "Moderate"
        }
        return "Light"
    }

    static func computeWeeklySnapshot(
        sessions: [SessionSummaryInput],
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> WeeklySnapshot {
        let weekInterval = calendar.dateInterval(of: .weekOfYear, for: referenceDate)

        var completedThisWeek = 0
        var setsThisWeek = 0
        var volumeThisWeek = 0.0

        for session in sessions {
            if session.isCompleted, let interval = weekInterval {
                let timestamp = session.endedAt ?? session.startedAt
                if interval.contains(timestamp) {
                    completedThisWeek += 1
                }
            }
            for set in session.loggedSets where !set.isWarmup {
                if let interval = weekInterval, interval.contains(set.loggedAt) {
                    setsThisWeek += 1
                    volumeThisWeek += set.weightLb * Double(set.reps)
                }
            }
        }

        let lastCompleted = sessions
            .filter(\.isCompleted)
            .max { ($0.endedAt ?? $0.startedAt) < ($1.endedAt ?? $1.startedAt) }

        let relativeLabel: String
        if let last = lastCompleted {
            let lastDate = last.endedAt ?? last.startedAt
            let startOfLast = calendar.startOfDay(for: lastDate)
            let startOfRef = calendar.startOfDay(for: referenceDate)
            let days = calendar.dateComponents([.day], from: startOfLast, to: startOfRef).day ?? 0
            if days <= 0 {
                relativeLabel = "Today"
            } else if days == 1 {
                relativeLabel = "Yesterday"
            } else {
                relativeLabel = "\(days)d ago"
            }
        } else {
            relativeLabel = "None yet"
        }

        return WeeklySnapshot(
            completedWorkouts: completedThisWeek,
            nonWarmupSets: setsThisWeek,
            totalVolumeLb: volumeThisWeek,
            lastCompletedProgramName: lastCompleted?.programName,
            lastCompletedDayLabel: lastCompleted?.dayLabel,
            lastCompletedRelativeLabel: relativeLabel
        )
    }

    static func computeDailyChallenge(
        sessions: [SessionSummaryInput],
        plannedSetsForSelectedDay: [PlannedSetSummaryInput],
        selectedDayLabel: String,
        selectedProgramName: String? = nil,
        estimatedSessionXP: Int,
        hasPriorActivity: Bool
    ) -> DailyChallenge {
        // Build ordered unique list of exercises scheduled today.
        var seen = Set<Int>()
        var orderedExercises: [(id: Int, name: String)] = []
        for ps in plannedSetsForSelectedDay {
            if seen.insert(ps.exerciseExternalID).inserted {
                orderedExercises.append((ps.exerciseExternalID, ps.exerciseName))
            }
        }

        // Gather eligible prior sets keyed by exercise ID alongside source program name.
        var priorByExercise: [Int: [(set: LoggedSetSummaryInput, programName: String?)]] = [:]
        for session in sessions {
            for set in session.loggedSets where set.countsTowardPR {
                priorByExercise[set.exerciseExternalID, default: []].append((set, session.programName))
            }
        }

        // Pick the first scheduled exercise that has recorded history.
        for ex in orderedExercises {
            guard let history = priorByExercise[ex.id], !history.isEmpty else { continue }
            guard let bestEntry = history.max(by: { lhs, rhs in
                if abs(lhs.set.weightLb - rhs.set.weightLb) > 0.0001 {
                    return lhs.set.weightLb < rhs.set.weightLb
                }
                return lhs.set.reps < rhs.set.reps
            }) else { continue }

            let formattedWeight = formatWeight(bestEntry.set.weightLb)
            let isFromSelectedProgram: Bool = {
                guard let selected = selectedProgramName,
                      let bestProgram = bestEntry.programName else { return false }
                return selected.caseInsensitiveCompare(bestProgram) == .orderedSame
            }()
            let scopeLabel = isFromSelectedProgram ? "last" : "all-time"
            return DailyChallenge(
                title: "Beat your \(scopeLabel) \(ex.name) best (\(formattedWeight) × \(bestEntry.set.reps))",
                bonusXP: xpPerPR
            )
        }

        if hasPriorActivity {
            let label = selectedDayLabel.trimmingCharacters(in: .whitespacesAndNewlines)
            let dayText = label.isEmpty ? "today's workout" : label
            return DailyChallenge(
                title: "Complete \(dayText) to earn +\(estimatedSessionXP) XP",
                bonusXP: nil
            )
        }

        return DailyChallenge(
            title: "Log your first session to unlock your baseline stats",
            bonusXP: nil
        )
    }

    static func buildPreviewItems(from plannedSets: [PlannedSetSummaryInput]) -> [ExercisePreviewItem] {
        var order: [Int] = []
        var grouped: [Int: (first: PlannedSetSummaryInput, total: Int, working: Int)] = [:]

        for ps in plannedSets {
            if var entry = grouped[ps.exerciseExternalID] {
                entry.total += 1
                if !ps.isWarmup { entry.working += 1 }
                grouped[ps.exerciseExternalID] = entry
            } else {
                order.append(ps.exerciseExternalID)
                grouped[ps.exerciseExternalID] = (ps, 1, ps.isWarmup ? 0 : 1)
            }
        }

        return order.enumerated().compactMap { idx, exID in
            guard let entry = grouped[exID] else { return nil }
            let icon = exercisePreviewIcon(
                muscle: entry.first.primaryMuscle,
                pattern: entry.first.movementPattern,
                equipment: entry.first.equipment
            )
            return ExercisePreviewItem(
                id: exID,
                orderIndex: idx + 1,
                name: entry.first.exerciseName,
                setCount: entry.total,
                workingSetCount: entry.working,
                iconSystemName: icon
            )
        }
    }

    /// Returns universally available iOS 17 SF Symbols tailored to muscle, pattern, and equipment.
    static func exercisePreviewIcon(muscle: String, pattern: String, equipment: String) -> String {
        let m = muscle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let p = pattern.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let e = equipment.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        if m.contains("core") || m.contains("ab") || m.contains("oblique") {
            return "figure.core.training"
        }
        if m.contains("calv") || m.contains("calf") {
            return "figure.walk"
        }
        if p.contains("hinge") || e.contains("kettlebell") {
            return "figure.strengthtraining.functional"
        }
        if p.contains("squat") || m.contains("quad") || m.contains("hamstring") || m.contains("glute") || m.contains("leg") {
            return "figure.strengthtraining.traditional"
        }
        if p.contains("pull") || m.contains("back") || m.contains("lat") {
            return "figure.rowing"
        }
        if e.contains("dumbbell") || m.contains("bicep") || m.contains("tricep") || m.contains("arm") || p.contains("isolation") {
            return "dumbbell.fill"
        }
        if e.contains("bodyweight") {
            return "figure.core.training"
        }
        if p.contains("push") || m.contains("chest") || m.contains("shoulder") {
            return "figure.strengthtraining.traditional"
        }
        return "dumbbell.fill"
    }

    static func formatCompactVolume(_ lb: Double) -> String {
        if lb >= 1000 {
            let thousands = lb / 1000.0
            if thousands >= 100 {
                return "\(Int(thousands.rounded()))k lb"
            }
            return String(format: "%.1fk lb", thousands)
        }
        return "\(Int(lb.rounded())) lb"
    }

    private static func formatWeight(_ lb: Double) -> String {
        if lb.truncatingRemainder(dividingBy: 1) == 0 {
            return "\(Int(lb)) lb"
        }
        return String(format: "%.1f lb", lb)
    }
}
