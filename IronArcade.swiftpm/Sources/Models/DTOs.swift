import Foundation

/// Versioned JSON bundle shared between `scripts/export_neon.py`, first-run seeding, and encrypted backup/restore.
struct ExportBundle: Codable {
    var schemaVersion: Int
    var exportedAt: String
    var source: String
    var exercises: [ExerciseDTO]
    var exerciseAliases: [ExerciseAliasDTO]
    var programs: [ProgramDTO]
    var programDays: [ProgramDayDTO]
    var programSets: [ProgramSetDTO]
    var sessions: [SessionDTO]
    var loggedSets: [LoggedSetDTO]

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case exportedAt = "exported_at"
        case source
        case exercises
        case exerciseAliases = "exercise_aliases"
        case programs
        case programDays = "program_days"
        case programSets = "program_sets"
        case sessions
        case loggedSets = "logged_sets"
    }
}

struct ExerciseDTO: Codable, Identifiable {
    var id: Int
    var name: String
    var primaryMuscle: String
    var equipment: String
    var movementPattern: String
    var notes: String?

    enum CodingKeys: String, CodingKey {
        case id, name, equipment, notes
        case primaryMuscle = "primary_muscle"
        case movementPattern = "movement_pattern"
    }
}

struct ExerciseAliasDTO: Codable, Identifiable {
    var id: Int
    var exerciseID: Int
    var alias: String

    enum CodingKeys: String, CodingKey {
        case id, alias
        case exerciseID = "exercise_id"
    }
}

struct ProgramDTO: Codable, Identifiable {
    var id: Int
    var name: String
    var source: String?
    var createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id, name, source
        case createdAt = "created_at"
    }
}

struct ProgramDayDTO: Codable, Identifiable {
    var id: Int
    var programID: Int
    var weekNum: Int
    var dayNum: Int
    var label: String

    enum CodingKeys: String, CodingKey {
        case id, label
        case programID = "program_id"
        case weekNum = "week_num"
        case dayNum = "day_num"
    }
}

struct ProgramSetDTO: Codable, Identifiable {
    var id: Int
    var dayID: Int
    var exerciseID: Int
    var setNum: Int
    var setType: String
    var targetReps: Int?
    var targetRir: Int?
    var targetPct1rm: Double?
    var notes: String?

    enum CodingKeys: String, CodingKey {
        case id, notes
        case dayID = "day_id"
        case exerciseID = "exercise_id"
        case setNum = "set_num"
        case setType = "set_type"
        case targetReps = "target_reps"
        case targetRir = "target_rir"
        case targetPct1rm = "target_pct_1rm"
    }
}

struct SessionDTO: Codable, Identifiable {
    var id: Int
    var programDayID: Int
    var startedAt: String
    var durationMins: Int?
    var notes: String?
    var swaps: [String: Int]?

    enum CodingKeys: String, CodingKey {
        case id, notes, swaps
        case programDayID = "program_day_id"
        case startedAt = "started_at"
        case durationMins = "duration_mins"
    }
}

struct LoggedSetDTO: Codable, Identifiable {
    var id: Int
    var sessionID: Int
    var exerciseID: Int
    var programSetID: Int?
    var setNum: Int
    var weightLb: Double
    var reps: Int
    var rir: Int?
    var restSecs: Int?
    var isPR: Bool
    var setType: String
    var loggedAt: String

    enum CodingKeys: String, CodingKey {
        case id, reps, rir
        case sessionID = "session_id"
        case exerciseID = "exercise_id"
        case programSetID = "program_set_id"
        case setNum = "set_num"
        case weightLb = "weight_lb"
        case restSecs = "rest_secs"
        case isPR = "is_pr"
        case setType = "set_type"
        case loggedAt = "logged_at"
    }
}

enum ISO8601DateHelper {
    static func parse(_ string: String?) -> Date? {
        guard let string else { return nil }
        let withFrac = ISO8601DateFormatter()
        withFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = withFrac.date(from: string) { return d }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: string)
    }

    static func format(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }
}
