import Foundation

// MARK: - Pure Value Types (zero SwiftData dependency for standalone testing)

struct AdHocExerciseCandidate: Identifiable, Equatable, Hashable {
    let id: Int
    let name: String
    let primaryMuscle: String
    let equipment: String
    let movementPattern: String
    let historyCount: Int
}

struct MuscleGroupPlan: Identifiable, Equatable {
    var id: String { muscle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
    var muscle: String
    var exerciseCount: Int
    var setsPerExercise: Int
    var targetReps: Int
}

struct AdHocPlannedItem: Identifiable, Equatable {
    var id: Int { candidate.id }
    let candidate: AdHocExerciseCandidate
    var sets: Int
    var targetReps: Int
}

// MARK: - Deterministic Ad-Hoc Workout Generator

enum AdHocWorkoutGenerator {
    /// Reserved high namespace disjoint from both Neon (1–1,007) and Boostcamp (100,000–900,099,999),
    /// while remaining well inside 32-bit signed Int (< 2,147,483,647).
    static let reservedProgramID: Int = 1_500_000_000
    static let reservedIDFloor: Int = 1_500_000_001

    static let availableEquipmentStorageKey = "availableEquipmentJSON"
    static let excludedExerciseIDsStorageKey = "excludedExerciseIDsJSON"

    static let preferredMuscleOrder: [String] = [
        "chest", "back", "shoulders", "biceps", "triceps",
        "quads", "hamstrings", "glutes", "calves", "core"
    ]

    static let compoundPatternOrder: [String] = [
        "squat", "hinge", "push_horizontal", "push_vertical",
        "pull_horizontal", "pull_vertical"
    ]

    static func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    // MARK: - AppStorage JSON Helpers

    /// Returns `nil` when empty/blank/invalid JSON (meaning ALL equipment enabled).
    static func decodeAvailableEquipment(from json: String) -> Set<String>? {
        let trimmed = json.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else {
            return nil
        }
        guard let list = try? JSONDecoder().decode([String].self, from: data) else {
            return nil
        }
        let normalizedSet = Set(list.map(normalized).filter { !$0.isEmpty })
        return normalizedSet.isEmpty ? nil : normalizedSet
    }

    static func decodeExcludedExerciseIDs(from json: String) -> Set<Int> {
        let trimmed = json.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else {
            return []
        }
        guard let list = try? JSONDecoder().decode([Int].self, from: data) else {
            return []
        }
        return Set(list)
    }

    // MARK: - Ordering & Ranking

    static func orderedMuscles(from candidates: [AdHocExerciseCandidate]) -> [String] {
        let present = Set(candidates.map { normalized($0.primaryMuscle) }.filter { !$0.isEmpty })
        var result: [String] = []
        for muscle in preferredMuscleOrder where present.contains(muscle) {
            result.append(muscle)
        }
        let extras = present.subtracting(preferredMuscleOrder).sorted()
        result.append(contentsOf: extras)
        return result
    }

    static func orderedEquipment(from candidates: [AdHocExerciseCandidate]) -> [String] {
        Array(Set(candidates.map { normalized($0.equipment) }.filter { !$0.isEmpty })).sorted()
    }

    static func patternRank(_ pattern: String) -> Int {
        let key = normalized(pattern)
        if let idx = compoundPatternOrder.firstIndex(of: key) {
            return idx
        }
        if key == "isolation" {
            return compoundPatternOrder.count
        }
        return compoundPatternOrder.count + 1
    }

    /// Deterministic ranking: historyCount > 0 first, higher historyCount, alphabetical name, then id.
    static func rankCandidates(_ lhs: AdHocExerciseCandidate, _ rhs: AdHocExerciseCandidate) -> Bool {
        let lhsHasHistory = lhs.historyCount > 0
        let rhsHasHistory = rhs.historyCount > 0
        if lhsHasHistory != rhsHasHistory {
            return lhsHasHistory
        }
        if lhs.historyCount != rhs.historyCount {
            return lhs.historyCount > rhs.historyCount
        }
        let nameCompare = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
        if nameCompare != .orderedSame {
            return nameCompare == .orderedAscending
        }
        return lhs.id < rhs.id
    }

    // MARK: - Generation & Swapping

    /// Deterministically selects exercises across distinct movement patterns (compounds first, round-robin).
    /// Zero randomness.
    static func generate(
        plans: [MuscleGroupPlan],
        candidates: [AdHocExerciseCandidate],
        availableEquipment: Set<String>?,
        excludedIDs: Set<Int>
    ) -> [AdHocPlannedItem] {
        let allowedEquipment: Set<String>? = {
            guard let eq = availableEquipment else { return nil }
            let cleaned = Set(eq.map(normalized).filter { !$0.isEmpty })
            return cleaned.isEmpty ? nil : cleaned
        }()

        var pickedIDs = Set<Int>()
        var result: [AdHocPlannedItem] = []

        for plan in plans {
            guard plan.exerciseCount > 0 else { continue }
            let targetMuscle = normalized(plan.muscle)

            let eligible = candidates.filter { cand in
                guard !excludedIDs.contains(cand.id) else { return false }
                guard !pickedIDs.contains(cand.id) else { return false }
                guard normalized(cand.primaryMuscle) == targetMuscle else { return false }
                if let allowedEquipment {
                    guard allowedEquipment.contains(normalized(cand.equipment)) else { return false }
                }
                return true
            }

            var buckets: [String: [AdHocExerciseCandidate]] = [:]
            for cand in eligible {
                buckets[normalized(cand.movementPattern), default: []].append(cand)
            }

            let orderedPatterns = buckets.keys.sorted { lhs, rhs in
                let lr = patternRank(lhs)
                let rr = patternRank(rhs)
                if lr != rr { return lr < rr }
                return lhs < rhs
            }

            for key in orderedPatterns {
                buckets[key]?.sort(by: rankCandidates)
            }

            let maxDepth = buckets.values.map(\.count).max() ?? 0
            var pickedForMuscle = 0

            outer: for depth in 0..<maxDepth {
                for pattern in orderedPatterns {
                    guard let list = buckets[pattern], depth < list.count else { continue }
                    let candidate = list[depth]
                    pickedIDs.insert(candidate.id)
                    result.append(
                        AdHocPlannedItem(
                            candidate: candidate,
                            sets: max(1, plan.setsPerExercise),
                            targetReps: max(1, plan.targetReps)
                        )
                    )
                    pickedForMuscle += 1
                    if pickedForMuscle >= plan.exerciseCount {
                        break outer
                    }
                }
            }
        }

        return result
    }

    /// Returns swap alternatives for an ad-hoc item: same muscle, available equipment, not excluded,
    /// not currently picked. Same movement pattern comes first, then other patterns ranked deterministically.
    static func alternatives(
        for item: AdHocExerciseCandidate,
        candidates: [AdHocExerciseCandidate],
        currentlyPickedIDs: Set<Int>,
        availableEquipment: Set<String>?,
        excludedIDs: Set<Int>
    ) -> [AdHocExerciseCandidate] {
        let allowedEquipment: Set<String>? = {
            guard let eq = availableEquipment else { return nil }
            let cleaned = Set(eq.map(normalized).filter { !$0.isEmpty })
            return cleaned.isEmpty ? nil : cleaned
        }()

        let targetMuscle = normalized(item.primaryMuscle)
        let targetPattern = normalized(item.movementPattern)

        return candidates
            .filter { cand in
                guard cand.id != item.id else { return false }
                guard !excludedIDs.contains(cand.id) else { return false }
                guard !currentlyPickedIDs.contains(cand.id) else { return false }
                guard normalized(cand.primaryMuscle) == targetMuscle else { return false }
                if let allowedEquipment {
                    guard allowedEquipment.contains(normalized(cand.equipment)) else { return false }
                }
                return true
            }
            .sorted { lhs, rhs in
                let lhsSame = normalized(lhs.movementPattern) == targetPattern
                let rhsSame = normalized(rhs.movementPattern) == targetPattern
                if lhsSame != rhsSame { return lhsSame }
                let lr = patternRank(lhs.movementPattern)
                let rr = patternRank(rhs.movementPattern)
                if lr != rr { return lr < rr }
                return rankCandidates(lhs, rhs)
            }
    }

    static func formatDayLabel(for muscles: [String]) -> String {
        var seen = Set<String>()
        let cleaned = muscles.compactMap { raw -> String? in
            let norm = normalized(raw)
            guard !norm.isEmpty, seen.insert(norm).inserted else { return nil }
            return norm.replacingOccurrences(of: "_", with: " ").capitalized
        }

        switch cleaned.count {
        case 0:
            return "Ad-Hoc Workout"
        case 1:
            return "\(cleaned[0]) (Ad-Hoc)"
        case 2:
            return "\(cleaned[0]) & \(cleaned[1]) (Ad-Hoc)"
        default:
            return "\(cleaned[0]), \(cleaned[1]) + \(cleaned.count - 2) (Ad-Hoc)"
        }
    }

    static func formatPatternLabel(_ pattern: String) -> String {
        normalized(pattern)
            .replacingOccurrences(of: "_", with: " ")
            .capitalized
    }
}
