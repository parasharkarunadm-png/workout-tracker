import Foundation
import SwiftData

enum DataServiceError: LocalizedError {
    case unsupportedSchemaVersion(Int)
    case missingRelationship(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedSchemaVersion(let v):
            return "Unsupported backup schema version: \(v)."
        case .missingRelationship(let msg):
            return "Backup integrity error: \(msg)"
        }
    }
}

struct ImportSummary {
    var exercises: Int = 0
    var aliases: Int = 0
    var programs: Int = 0
    var programDays: Int = 0
    var programSets: Int = 0
    var sessions: Int = 0
    var loggedSets: Int = 0

    var updatedExercises: Int = 0
    var updatedAliases: Int = 0
    var updatedPrograms: Int = 0
    var updatedProgramDays: Int = 0
    var updatedProgramSets: Int = 0
    var updatedSessions: Int = 0
    var updatedLoggedSets: Int = 0

    var totalInserted: Int {
        exercises + aliases + programs + programDays + programSets + sessions + loggedSets
    }

    var totalUpdated: Int {
        updatedExercises + updatedAliases + updatedPrograms + updatedProgramDays + updatedProgramSets + updatedSessions + updatedLoggedSets
    }
}

@MainActor
enum DataService {
    /// Idempotently imports an `ExportBundle` (from Neon export or backup) into SwiftData.
    static func importBundle(_ bundle: ExportBundle, into context: ModelContext) throws -> ImportSummary {
        guard bundle.schemaVersion == 1 else {
            throw DataServiceError.unsupportedSchemaVersion(bundle.schemaVersion)
        }

        var summary = ImportSummary()

        var exerciseMap: [Int: Exercise] = Dictionary(
            uniqueKeysWithValues: try context.fetch(FetchDescriptor<Exercise>()).map { ($0.externalID, $0) }
        )
        for dto in bundle.exercises {
            if let existing = exerciseMap[dto.id] {
                existing.name = dto.name
                existing.primaryMuscle = dto.primaryMuscle
                existing.equipment = dto.equipment
                existing.movementPattern = dto.movementPattern
                existing.notes = dto.notes
                summary.updatedExercises += 1
            } else {
                let model = Exercise(
                    externalID: dto.id,
                    name: dto.name,
                    primaryMuscle: dto.primaryMuscle,
                    equipment: dto.equipment,
                    movementPattern: dto.movementPattern,
                    notes: dto.notes
                )
                context.insert(model)
                exerciseMap[dto.id] = model
                summary.exercises += 1
            }
        }

        var aliasMap: [Int: ExerciseAlias] = Dictionary(
            uniqueKeysWithValues: try context.fetch(FetchDescriptor<ExerciseAlias>()).map { ($0.externalID, $0) }
        )
        for dto in bundle.exerciseAliases {
            let ex = exerciseMap[dto.exerciseID]
            if let existing = aliasMap[dto.id] {
                existing.alias = dto.alias.lowercased()
                existing.exercise = ex
                summary.updatedAliases += 1
            } else {
                let model = ExerciseAlias(externalID: dto.id, alias: dto.alias, exercise: ex)
                context.insert(model)
                aliasMap[dto.id] = model
                summary.aliases += 1
            }
        }

        var programMap: [Int: Program] = Dictionary(
            uniqueKeysWithValues: try context.fetch(FetchDescriptor<Program>()).map { ($0.externalID, $0) }
        )
        for dto in bundle.programs {
            if let existing = programMap[dto.id] {
                existing.name = dto.name
                existing.source = dto.source
                summary.updatedPrograms += 1
            } else {
                let model = Program(
                    externalID: dto.id,
                    name: dto.name,
                    source: dto.source,
                    createdAt: ISO8601DateHelper.parse(dto.createdAt) ?? .now
                )
                context.insert(model)
                programMap[dto.id] = model
                summary.programs += 1
            }
        }

        var dayMap: [Int: ProgramDay] = Dictionary(
            uniqueKeysWithValues: try context.fetch(FetchDescriptor<ProgramDay>()).map { ($0.externalID, $0) }
        )
        for dto in bundle.programDays {
            guard let program = programMap[dto.programID] else {
                throw DataServiceError.missingRelationship("Program \(dto.programID) missing for day \(dto.id)")
            }
            if let existing = dayMap[dto.id] {
                existing.weekNum = dto.weekNum
                existing.dayNum = dto.dayNum
                existing.label = dto.label
                existing.program = program
                summary.updatedProgramDays += 1
            } else {
                let model = ProgramDay(
                    externalID: dto.id,
                    weekNum: dto.weekNum,
                    dayNum: dto.dayNum,
                    label: dto.label,
                    program: program
                )
                context.insert(model)
                dayMap[dto.id] = model
                summary.programDays += 1
            }
        }

        var setMap: [Int: ProgramSet] = Dictionary(
            uniqueKeysWithValues: try context.fetch(FetchDescriptor<ProgramSet>()).map { ($0.externalID, $0) }
        )
        for dto in bundle.programSets {
            guard let day = dayMap[dto.dayID], let ex = exerciseMap[dto.exerciseID] else {
                throw DataServiceError.missingRelationship("Day \(dto.dayID) or exercise \(dto.exerciseID) missing for program set \(dto.id)")
            }
            if let existing = setMap[dto.id] {
                existing.setNum = dto.setNum
                existing.setType = SetType(normalized: dto.setType)
                existing.targetReps = dto.targetReps
                existing.targetRir = dto.targetRir
                existing.targetPct1rm = dto.targetPct1rm
                existing.notes = dto.notes
                existing.day = day
                existing.exercise = ex
                summary.updatedProgramSets += 1
            } else {
                let model = ProgramSet(
                    externalID: dto.id,
                    setNum: dto.setNum,
                    setType: SetType(normalized: dto.setType),
                    targetReps: dto.targetReps,
                    targetRir: dto.targetRir,
                    targetPct1rm: dto.targetPct1rm,
                    notes: dto.notes,
                    day: day,
                    exercise: ex
                )
                context.insert(model)
                setMap[dto.id] = model
                summary.programSets += 1
            }
        }

        var sessionMap: [Int: WorkoutSession] = Dictionary(
            uniqueKeysWithValues: try context.fetch(FetchDescriptor<WorkoutSession>()).map { ($0.externalID, $0) }
        )
        for dto in bundle.sessions {
            let day = dayMap[dto.programDayID]
            let decodedSwaps: [Int: Int] = (dto.swaps ?? [:]).reduce(into: [:]) { acc, pair in
                if let key = Int(pair.key) { acc[key] = pair.value }
            }
            if let existing = sessionMap[dto.id] {
                existing.startedAt = ISO8601DateHelper.parse(dto.startedAt) ?? existing.startedAt
                existing.durationMins = dto.durationMins
                existing.endedAt = dto.durationMins.map { existing.startedAt.addingTimeInterval(Double($0 * 60)) }
                existing.notes = dto.notes
                existing.swaps = decodedSwaps
                existing.programDay = day
                summary.updatedSessions += 1
            } else {
                let started = ISO8601DateHelper.parse(dto.startedAt) ?? .now
                let ended = dto.durationMins.map { started.addingTimeInterval(Double($0 * 60)) }
                let model = WorkoutSession(
                    externalID: dto.id,
                    startedAt: started,
                    endedAt: ended,
                    durationMins: dto.durationMins,
                    notes: dto.notes,
                    swaps: decodedSwaps,
                    programDay: day
                )
                context.insert(model)
                sessionMap[dto.id] = model
                summary.sessions += 1
            }
        }

        var loggedMap: [Int: LoggedSet] = Dictionary(
            uniqueKeysWithValues: try context.fetch(FetchDescriptor<LoggedSet>()).map { ($0.externalID, $0) }
        )
        for dto in bundle.loggedSets {
            guard let session = sessionMap[dto.sessionID], let ex = exerciseMap[dto.exerciseID] else {
                continue // skip sets belonging to dropped empty/unknown sessions
            }
            if let existing = loggedMap[dto.id] {
                existing.weightLb = dto.weightLb
                existing.reps = dto.reps
                existing.rir = dto.rir
                existing.restSecs = dto.restSecs
                existing.isPR = dto.isPR
                existing.setType = SetType(normalized: dto.setType)
                existing.loggedAt = ISO8601DateHelper.parse(dto.loggedAt) ?? existing.loggedAt
                existing.programSetExternalID = dto.programSetID
                existing.session = session
                existing.exercise = ex
                summary.updatedLoggedSets += 1
            } else {
                let model = LoggedSet(
                    externalID: dto.id,
                    programSetExternalID: dto.programSetID,
                    setNum: dto.setNum,
                    weightLb: dto.weightLb,
                    reps: dto.reps,
                    rir: dto.rir,
                    restSecs: dto.restSecs,
                    isPR: dto.isPR,
                    setType: SetType(normalized: dto.setType),
                    loggedAt: ISO8601DateHelper.parse(dto.loggedAt) ?? .now,
                    session: session,
                    exercise: ex
                )
                context.insert(model)
                loggedMap[dto.id] = model
                summary.loggedSets += 1
            }
        }

        try context.save()
        return summary
    }

    /// Exports the full local SwiftData store into a versioned `ExportBundle`.
    static func exportBundle(from context: ModelContext) throws -> ExportBundle {
        let exercises = try context.fetch(FetchDescriptor<Exercise>(sortBy: [SortDescriptor(\.externalID)]))
        let aliases = try context.fetch(FetchDescriptor<ExerciseAlias>(sortBy: [SortDescriptor(\.externalID)]))
        let programs = try context.fetch(FetchDescriptor<Program>(sortBy: [SortDescriptor(\.externalID)]))
        let days = try context.fetch(FetchDescriptor<ProgramDay>(sortBy: [SortDescriptor(\.externalID)]))
        let programSets = try context.fetch(FetchDescriptor<ProgramSet>(sortBy: [SortDescriptor(\.externalID)]))
        let sessions = try context.fetch(FetchDescriptor<WorkoutSession>(sortBy: [SortDescriptor(\.externalID)]))
        let loggedSets = try context.fetch(FetchDescriptor<LoggedSet>(sortBy: [SortDescriptor(\.externalID)]))

        return ExportBundle(
            schemaVersion: 1,
            exportedAt: ISO8601DateHelper.format(.now),
            source: "iron-arcade-ios",
            exercises: exercises.map {
                ExerciseDTO(
                    id: $0.externalID,
                    name: $0.name,
                    primaryMuscle: $0.primaryMuscle,
                    equipment: $0.equipment,
                    movementPattern: $0.movementPattern,
                    notes: $0.notes
                )
            },
            exerciseAliases: aliases.compactMap { alias in
                guard let exID = alias.exercise?.externalID else { return nil }
                return ExerciseAliasDTO(id: alias.externalID, exerciseID: exID, alias: alias.alias)
            },
            programs: programs.map {
                ProgramDTO(id: $0.externalID, name: $0.name, source: $0.source, createdAt: ISO8601DateHelper.format($0.createdAt))
            },
            programDays: days.compactMap { day in
                guard let pid = day.program?.externalID else { return nil }
                return ProgramDayDTO(id: day.externalID, programID: pid, weekNum: day.weekNum, dayNum: day.dayNum, label: day.label)
            },
            programSets: programSets.compactMap { ps in
                guard let dayID = ps.day?.externalID, let exID = ps.exercise?.externalID else { return nil }
                return ProgramSetDTO(
                    id: ps.externalID,
                    dayID: dayID,
                    exerciseID: exID,
                    setNum: ps.setNum,
                    setType: ps.setTypeRaw,
                    targetReps: ps.targetReps,
                    targetRir: ps.targetRir,
                    targetPct1rm: ps.targetPct1rm,
                    notes: ps.notes
                )
            },
            sessions: sessions.compactMap { session in
                guard let dayID = session.programDay?.externalID else { return nil }
                let swaps = Dictionary(uniqueKeysWithValues: session.swaps.map { (String($0.key), $0.value) })
                return SessionDTO(
                    id: session.externalID,
                    programDayID: dayID,
                    startedAt: ISO8601DateHelper.format(session.startedAt),
                    durationMins: session.durationMins,
                    notes: session.notes,
                    swaps: swaps
                )
            },
            loggedSets: loggedSets.compactMap { ls in
                guard let sid = ls.session?.externalID, let exID = ls.exercise?.externalID else { return nil }
                return LoggedSetDTO(
                    id: ls.externalID,
                    sessionID: sid,
                    exerciseID: exID,
                    programSetID: ls.programSetExternalID,
                    setNum: ls.setNum,
                    weightLb: ls.weightLb,
                    reps: ls.reps,
                    rir: ls.rir,
                    restSecs: ls.restSecs,
                    isPR: ls.isPR,
                    setType: ls.setTypeRaw,
                    loggedAt: ISO8601DateHelper.format(ls.loggedAt)
                )
            }
        )
    }
}
