import Foundation

enum SetType: String, CaseIterable, Codable, Identifiable {
    case warmup
    case working
    case amrap
    case dropset
    case failure

    var id: String { rawValue }

    init(normalized raw: String?) {
        guard let raw else { self = .working; return }
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "")
        switch key {
        case "warmup", "warm-up": self = .warmup
        case "amrap": self = .amrap
        case "dropset", "drop", "ds", "tripleds": self = .dropset
        case "failure": self = .failure
        default: self = .working
        }
    }

    var sortPriority: Int {
        switch self {
        case .warmup: return 0
        case .working: return 1
        case .amrap: return 2
        case .failure: return 3
        case .dropset: return 4
        }
    }

    var countsTowardPR: Bool {
        self == .working || self == .amrap || self == .failure
    }

    var displayPrefix: String {
        switch self {
        case .warmup: return "W"
        case .working: return ""
        case .amrap: return "A"
        case .dropset: return "D"
        case .failure: return "F"
        }
    }
}

struct SetPerformanceSnapshot: Equatable {
    var weightLb: Double
    var reps: Int
    var setType: SetType
}

enum WorkoutLogic {
    /// Generates type-aware labels like W1, W2, 1, 2, 3, A1, D1 across a sorted exercise set list.
    static func labelSets(_ types: [SetType]) -> [String] {
        var counts: [SetType: Int] = [:]
        return types.map { type in
            let next = (counts[type] ?? 0) + 1
            counts[type] = next
            return "\(type.displayPrefix)\(next)"
        }
    }

    /// Evaluates whether a new set is a PR relative to prior sets for the same exercise.
    /// First-ever working set establishes a baseline and is NOT flagged as a PR.
    static func isPR(
        weightLb: Double,
        reps: Int,
        setType: SetType,
        previousSets: [SetPerformanceSnapshot]
    ) -> Bool {
        guard setType.countsTowardPR else { return false }
        let eligible = previousSets.filter { $0.setType.countsTowardPR }
        guard let maxWeight = eligible.map(\.weightLb).max() else {
            return false
        }
        if weightLb > maxWeight {
            return true
        }
        if abs(weightLb - maxWeight) < 0.0001 {
            let bestRepsAtTop = eligible
                .filter { abs($0.weightLb - maxWeight) < 0.0001 }
                .map(\.reps)
                .max() ?? 0
            return reps > bestRepsAtTop
        }
        return false
    }

    /// Returns the best set from a collection, breaking weight ties by higher reps.
    static func bestSet(from sets: [SetPerformanceSnapshot]) -> SetPerformanceSnapshot? {
        let eligible = sets.filter { $0.setType != .warmup }
        return eligible.max { lhs, rhs in
            if abs(lhs.weightLb - rhs.weightLb) > 0.0001 {
                return lhs.weightLb < rhs.weightLb
            }
            return lhs.reps < rhs.reps
        }
    }

    /// Checks whether an open session belongs to the user's current local calendar day (fixes UTC midnight bug).
    static func isSameLocalDay(_ date: Date, as reference: Date = .now, calendar: Calendar = .current) -> Bool {
        calendar.isDate(date, inSameDayAs: reference)
    }

    static func formatDuration(seconds: Int) -> String {
        let clamped = max(0, seconds)
        let h = clamped / 3600
        let m = (clamped % 3600) / 60
        let s = clamped % 60
        if h > 0 {
            return String(format: "%02d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    static func formatWeight(_ lb: Double) -> String {
        if lb.truncatingRemainder(dividingBy: 1) == 0 {
            return "\(Int(lb)) lb"
        }
        return String(format: "%.1f lb", lb)
    }

    static func formatPct1RM(_ value: Double) -> String {
        let percent = value <= 1.5 ? value * 100.0 : value
        let rounded = percent.rounded()
        if abs(percent - rounded) < 0.05 {
            return "\(Int(rounded))%"
        }
        return String(format: "%.1f%%", percent)
    }
}
