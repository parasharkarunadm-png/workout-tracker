import Foundation
import SwiftData

// MARK: - Layer 1: Reference Data

@Model
final class Exercise {
    @Attribute(.unique) var externalID: Int
    var name: String
    var primaryMuscle: String
    var equipment: String
    var movementPattern: String
    var notes: String?

    @Relationship(deleteRule: .cascade, inverse: \ExerciseAlias.exercise)
    var aliases: [ExerciseAlias] = []

    @Relationship(inverse: \ProgramSet.exercise)
    var programSets: [ProgramSet] = []

    @Relationship(inverse: \LoggedSet.exercise)
    var loggedSets: [LoggedSet] = []

    init(
        externalID: Int,
        name: String,
        primaryMuscle: String,
        equipment: String,
        movementPattern: String,
        notes: String? = nil
    ) {
        self.externalID = externalID
        self.name = name
        self.primaryMuscle = primaryMuscle
        self.equipment = equipment
        self.movementPattern = movementPattern
        self.notes = notes
    }
}

@Model
final class ExerciseAlias {
    @Attribute(.unique) var externalID: Int
    var alias: String
    var exercise: Exercise?

    init(externalID: Int, alias: String, exercise: Exercise? = nil) {
        self.externalID = externalID
        self.alias = alias.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.exercise = exercise
    }
}

// MARK: - Layer 2: Program Structure

@Model
final class Program {
    @Attribute(.unique) var externalID: Int
    var name: String
    var source: String?
    var createdAt: Date

    @Relationship(deleteRule: .cascade, inverse: \ProgramDay.program)
    var days: [ProgramDay] = []

    init(externalID: Int, name: String, source: String? = nil, createdAt: Date = .now) {
        self.externalID = externalID
        self.name = name
        self.source = source
        self.createdAt = createdAt
    }
}

@Model
final class ProgramDay {
    @Attribute(.unique) var externalID: Int
    var weekNum: Int
    var dayNum: Int
    var label: String
    var program: Program?

    @Relationship(deleteRule: .cascade, inverse: \ProgramSet.day)
    var sets: [ProgramSet] = []

    @Relationship(deleteRule: .cascade, inverse: \WorkoutSession.programDay)
    var sessions: [WorkoutSession] = []

    init(
        externalID: Int,
        weekNum: Int,
        dayNum: Int,
        label: String,
        program: Program? = nil
    ) {
        self.externalID = externalID
        self.weekNum = weekNum
        self.dayNum = dayNum
        self.label = label
        self.program = program
    }
}

@Model
final class ProgramSet {
    @Attribute(.unique) var externalID: Int
    var setNum: Int
    var setTypeRaw: String
    var targetReps: Int?
    var targetRir: Int?
    var targetPct1rm: Double?
    var notes: String?

    var day: ProgramDay?
    var exercise: Exercise?

    init(
        externalID: Int,
        setNum: Int,
        setType: SetType = .working,
        targetReps: Int? = nil,
        targetRir: Int? = nil,
        targetPct1rm: Double? = nil,
        notes: String? = nil,
        day: ProgramDay? = nil,
        exercise: Exercise? = nil
    ) {
        self.externalID = externalID
        self.setNum = setNum
        self.setTypeRaw = setType.rawValue
        self.targetReps = targetReps
        self.targetRir = targetRir
        self.targetPct1rm = targetPct1rm
        self.notes = notes
        self.day = day
        self.exercise = exercise
    }

    var setType: SetType {
        get { SetType(normalized: setTypeRaw) }
        set { setTypeRaw = newValue.rawValue }
    }
}

// MARK: - Layer 3: Actual Logging

@Model
final class WorkoutSession {
    @Attribute(.unique) var externalID: Int
    var startedAt: Date
    var endedAt: Date?
    var durationMins: Int?
    var notes: String?
    /// Persisted mapping of originalExerciseExternalID -> swappedExerciseExternalID (JSON-encoded Data for SwiftData safety)
    var swapsJSON: Data?

    var programDay: ProgramDay?

    @Relationship(deleteRule: .cascade, inverse: \LoggedSet.session)
    var loggedSets: [LoggedSet] = []

    init(
        externalID: Int,
        startedAt: Date = .now,
        endedAt: Date? = nil,
        durationMins: Int? = nil,
        notes: String? = nil,
        swaps: [Int: Int] = [:],
        programDay: ProgramDay? = nil
    ) {
        self.externalID = externalID
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.durationMins = durationMins
        self.notes = notes
        self.programDay = programDay
        self.swapsJSON = try? JSONEncoder().encode(swaps)
    }

    var swaps: [Int: Int] {
        get {
            guard let data = swapsJSON,
                  let decoded = try? JSONDecoder().decode([Int: Int].self, from: data) else {
                return [:]
            }
            return decoded
        }
        set {
            swapsJSON = try? JSONEncoder().encode(newValue)
        }
    }

    var isOpen: Bool {
        durationMins == nil && endedAt == nil
    }
}

@Model
final class LoggedSet {
    @Attribute(.unique) var externalID: Int
    /// Optional reference to ProgramSet.externalID (nil = ad-hoc set)
    var programSetExternalID: Int?
    var setNum: Int
    var weightLb: Double
    var reps: Int
    var rir: Int?
    var restSecs: Int?
    var isPR: Bool
    var setTypeRaw: String
    var loggedAt: Date

    var session: WorkoutSession?
    var exercise: Exercise?

    init(
        externalID: Int,
        programSetExternalID: Int? = nil,
        setNum: Int,
        weightLb: Double,
        reps: Int,
        rir: Int? = nil,
        restSecs: Int? = nil,
        isPR: Bool = false,
        setType: SetType = .working,
        loggedAt: Date = .now,
        session: WorkoutSession? = nil,
        exercise: Exercise? = nil
    ) {
        self.externalID = externalID
        self.programSetExternalID = programSetExternalID
        self.setNum = setNum
        self.weightLb = weightLb
        self.reps = reps
        self.rir = rir
        self.restSecs = restSecs
        self.isPR = isPR
        self.setTypeRaw = setType.rawValue
        self.loggedAt = loggedAt
        self.session = session
        self.exercise = exercise
    }

    var setType: SetType {
        get { SetType(normalized: setTypeRaw) }
        set { setTypeRaw = newValue.rawValue }
    }
}
