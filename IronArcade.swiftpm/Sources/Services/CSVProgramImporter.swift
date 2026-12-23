import Foundation
import SwiftData

enum CSVImportError: LocalizedError, Equatable {
    case emptyProgramName
    case duplicateProgramName(String)
    case invalidEncoding
    case emptyFile
    case malformedCSV(String)
    case duplicateHeaders([String])
    case missingColumns([String])
    case noDataRows
    case rowParseError(row: Int, message: String)
    case unmatchedExercises([String])

    var title: String {
        switch self {
        case .emptyProgramName:
            return "Program Name Required"
        case .duplicateProgramName:
            return "Duplicate Program Name"
        case .invalidEncoding:
            return "Invalid File Encoding"
        case .emptyFile:
            return "Empty CSV File"
        case .malformedCSV:
            return "Malformed CSV"
        case .duplicateHeaders:
            return "Duplicate Columns"
        case .missingColumns:
            return "Missing Required Columns"
        case .noDataRows:
            return "No Program Rows"
        case .rowParseError:
            return "Row Validation Error"
        case .unmatchedExercises:
            return "Unmatched Exercise Names"
        }
    }

    var errorDescription: String? {
        switch self {
        case .emptyProgramName:
            return "Enter a program name before importing."
        case .duplicateProgramName(let name):
            return "A program named \"\(name)\" already exists. Choose a different name."
        case .invalidEncoding:
            return "Unable to decode the file as UTF-8 text."
        case .emptyFile:
            return "The selected CSV file is empty."
        case .malformedCSV(let detail):
            return detail
        case .duplicateHeaders(let headers):
            return "Duplicate column headers found: \(headers.joined(separator: ", "))."
        case .missingColumns(let columns):
            return "Missing required columns:\n" + columns.map { "• \($0)" }.joined(separator: "\n")
        case .noDataRows:
            return "The CSV contains headers but no workout rows."
        case .rowParseError(let row, let message):
            return "Row \(row): \(message)"
        case .unmatchedExercises(let names):
            return "Found \(names.count) unmatched exercise name\(names.count == 1 ? "" : "s"). Add them to Exercises or Aliases before importing:\n"
                + names.map { "• \($0)" }.joined(separator: "\n")
        }
    }

    var detailItems: [String] {
        switch self {
        case .missingColumns(let cols):
            return cols
        case .duplicateHeaders(let cols):
            return cols
        case .unmatchedExercises(let names):
            return names
        default:
            return []
        }
    }
}

struct CSVImportResult: Equatable {
    let programName: String
    let source: String?
    let weekCount: Int
    let dayCount: Int
    let setCount: Int
    let uniqueExerciseCount: Int
}

struct ValidatedCSVProgram {
    fileprivate struct DayKey: Hashable {
        let week: Int
        let dayNum: Int
        let label: String
    }

    fileprivate struct ParsedRow {
        let dayKey: DayKey
        let exercise: Exercise
        let setNum: Int
        let setType: SetType
        let targetReps: Int?
        let targetRir: Int?
        let targetPct1rm: Double?
        let notes: String?
    }

    let programName: String
    let source: String?
    fileprivate let orderedDays: [DayKey]
    fileprivate let rows: [ParsedRow]
    let weekCount: Int
    let dayCount: Int
    let setCount: Int
    let uniqueExerciseCount: Int
}

enum CSVProgramImporter {
    static let requiredColumns: [String] = [
        "week",
        "day_num",
        "day_label",
        "exercise_name",
        "set_num",
        "target_reps",
        "target_rir",
        "target_pct_1rm",
        "notes",
    ]

    /// Reads UTF-8 CSV data from a URL (handling security-scoped resource access safely).
    static func readCSVText(from url: URL) throws -> String {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }
        let data = try Data(contentsOf: url)
        return try decodeUTF8(data)
    }

    /// Decodes UTF-8 data (stripping an optional UTF-8 BOM).
    static func decodeUTF8(_ data: Data) throws -> String {
        guard var text = String(data: data, encoding: .utf8) else {
            throw CSVImportError.invalidEncoding
        }
        if text.hasPrefix("\u{FEFF}") {
            text.removeFirst()
        }
        return text
    }

    /// RFC-4180 compliant CSV parser handling quoted fields, embedded commas, escaped `""`,
    /// and embedded CR/LF/CRLF newlines.
    static func parseRFC4180(_ text: String) throws -> [[String]] {
        let scalars = Array(text.unicodeScalars)
        guard !scalars.isEmpty else { return [] }

        var rows: [[String]] = []
        var currentRow: [String] = []
        var currentField = ""
        var inQuotes = false
        var fieldStarted = false
        var i = 0

        // Strip UTF-8 BOM if called directly with raw text
        if scalars[0] == "\u{FEFF}" {
            i = 1
        }

        while i < scalars.count {
            let scalar = scalars[i]

            if inQuotes {
                if scalar == "\"" {
                    if i + 1 < scalars.count && scalars[i + 1] == "\"" {
                        currentField.unicodeScalars.append("\"")
                        i += 2
                        continue
                    } else {
                        inQuotes = false
                        i += 1
                        // After a closing quote, next scalar must be comma, newline, or EOF
                        if i < scalars.count {
                            let next = scalars[i]
                            if next != "," && next != "\n" && next != "\r" {
                                throw CSVImportError.malformedCSV(
                                    "Unexpected character '\(String(next))' after closing quote on line \(rows.count + 1)."
                                )
                            }
                        }
                        continue
                    }
                } else {
                    if scalar == "\r" && i + 1 < scalars.count && scalars[i + 1] == "\n" {
                        currentField.unicodeScalars.append("\n")
                        i += 2
                    } else if scalar == "\r" {
                        currentField.unicodeScalars.append("\n")
                        i += 1
                    } else {
                        currentField.unicodeScalars.append(scalar)
                        i += 1
                    }
                    continue
                }
            } else {
                if scalar == "\"" {
                    if !fieldStarted {
                        inQuotes = true
                        fieldStarted = true
                        i += 1
                        continue
                    } else {
                        throw CSVImportError.malformedCSV(
                            "Unexpected quote inside unquoted field on line \(rows.count + 1)."
                        )
                    }
                } else if scalar == "," {
                    currentRow.append(currentField)
                    currentField = ""
                    fieldStarted = false
                    i += 1
                    continue
                } else if scalar == "\r" || scalar == "\n" {
                    currentRow.append(currentField)
                    currentField = ""
                    fieldStarted = false
                    if !isCompletelyEmptyRow(currentRow) {
                        rows.append(currentRow)
                    }
                    currentRow = []
                    if scalar == "\r" && i + 1 < scalars.count && scalars[i + 1] == "\n" {
                        i += 2
                    } else {
                        i += 1
                    }
                    continue
                } else {
                    currentField.unicodeScalars.append(scalar)
                    fieldStarted = true
                    i += 1
                    continue
                }
            }
        }

        if inQuotes {
            throw CSVImportError.malformedCSV(
                "Unclosed quoted field starting near line \(rows.count + 1)."
            )
        }

        // Flush final row if there was content or pending comma
        if fieldStarted || !currentRow.isEmpty {
            currentRow.append(currentField)
            if !isCompletelyEmptyRow(currentRow) {
                rows.append(currentRow)
            }
        }

        return rows
    }

    private static func isCompletelyEmptyRow(_ row: [String]) -> Bool {
        row.allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// Validates CSV contents, program name uniqueness, required headers, numeric fields, and
    /// exercise/alias resolution entirely in memory before any SwiftData writes occur.
    @MainActor
    static func parseAndValidate(
        csvText: String,
        programName rawProgramName: String,
        source rawSource: String?,
        in context: ModelContext
    ) throws -> ValidatedCSVProgram {
        let programName = rawProgramName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !programName.isEmpty else {
            throw CSVImportError.emptyProgramName
        }

        let sourceTrimmed = rawSource?.trimmingCharacters(in: .whitespacesAndNewlines)
        let source = (sourceTrimmed?.isEmpty == false) ? sourceTrimmed : nil

        // Check duplicate program name (case-insensitive, trimmed)
        let existingPrograms = try context.fetch(FetchDescriptor<Program>())
        let lowerTarget = programName.lowercased()
        if existingPrograms.contains(where: { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == lowerTarget }) {
            throw CSVImportError.duplicateProgramName(programName)
        }

        // Parse RFC-4180 CSV
        let table = try parseRFC4180(csvText)
        guard let headerRow = table.first else {
            throw CSVImportError.emptyFile
        }

        // Normalize and validate headers
        var columnIndex: [String: Int] = [:]
        var duplicateHeaders: [String] = []
        for (idx, rawCol) in headerRow.enumerated() {
            let normalized = rawCol.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if normalized.isEmpty { continue }
            if columnIndex[normalized] != nil {
                if !duplicateHeaders.contains(normalized) {
                    duplicateHeaders.append(normalized)
                }
            } else {
                columnIndex[normalized] = idx
            }
        }
        if !duplicateHeaders.isEmpty {
            throw CSVImportError.duplicateHeaders(duplicateHeaders.sorted())
        }

        let requiredSet = Set(requiredColumns)
        let missing = requiredSet.subtracting(columnIndex.keys).sorted()
        if !missing.isEmpty {
            throw CSVImportError.missingColumns(missing)
        }

        let dataRows = Array(table.dropFirst())
        guard !dataRows.isEmpty else {
            throw CSVImportError.noDataRows
        }

        // Build exercise lookup: canonical lowercase name first, then lowercase alias
        let exercises = try context.fetch(FetchDescriptor<Exercise>())
        var canonicalLookup: [String: Exercise] = [:]
        for exercise in exercises {
            let key = exercise.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !key.isEmpty && canonicalLookup[key] == nil {
                canonicalLookup[key] = exercise
            }
        }

        let aliases = try context.fetch(FetchDescriptor<ExerciseAlias>())
        var aliasLookup: [String: Exercise] = [:]
        for alias in aliases {
            guard let exercise = alias.exercise else { continue }
            let key = alias.alias.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !key.isEmpty && aliasLookup[key] == nil {
                aliasLookup[key] = exercise
            }
        }

        func value(in row: [String], column: String) -> String {
            guard let idx = columnIndex[column], idx < row.count else { return "" }
            return row[idx].trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // First pass: check all exercise names so we fail atomically with the COMPLETE unmatched list
        var unmatchedSet = Set<String>()
        var parsedRows: [ValidatedCSVProgram.ParsedRow] = []
        var seenDayKeys = Set<ValidatedCSVProgram.DayKey>()
        var orderedDays: [ValidatedCSVProgram.DayKey] = []
        var uniqueExerciseIDs = Set<Int>()
        var uniqueWeeks = Set<Int>()

        for (offset, row) in dataRows.enumerated() {
            let csvRowNumber = offset + 2 // 1-indexed, header is row 1
            let rawExerciseName = value(in: row, column: "exercise_name")
            if rawExerciseName.isEmpty {
                throw CSVImportError.rowParseError(
                    row: csvRowNumber,
                    message: "Missing required value for 'exercise_name'."
                )
            }

            let lookupKey = rawExerciseName.lowercased()
            guard let resolvedExercise = canonicalLookup[lookupKey] ?? aliasLookup[lookupKey] else {
                unmatchedSet.insert(rawExerciseName)
                continue
            }

            let week = try parseRequiredInt(value(in: row, column: "week"), column: "week", row: csvRowNumber)
            let dayNum = try parseRequiredInt(value(in: row, column: "day_num"), column: "day_num", row: csvRowNumber)
            let setNum = try parseRequiredInt(value(in: row, column: "set_num"), column: "set_num", row: csvRowNumber)

            let rawLabel = value(in: row, column: "day_label")
            let dayLabel = rawLabel.isEmpty ? "Day \(dayNum)" : rawLabel

            let targetReps = try parseOptionalInt(value(in: row, column: "target_reps"), column: "target_reps", row: csvRowNumber)
            let targetRir = try parseOptionalInt(value(in: row, column: "target_rir"), column: "target_rir", row: csvRowNumber)
            let targetPct1rm = try parseOptionalDouble(value(in: row, column: "target_pct_1rm"), column: "target_pct_1rm", row: csvRowNumber)

            let rawNotes = value(in: row, column: "notes")
            let notes: String? = rawNotes.isEmpty ? nil : rawNotes
            let setType = SetType(normalized: notes)

            let dayKey = ValidatedCSVProgram.DayKey(week: week, dayNum: dayNum, label: dayLabel)
            if !seenDayKeys.contains(dayKey) {
                seenDayKeys.insert(dayKey)
                orderedDays.append(dayKey)
            }

            uniqueWeeks.insert(week)
            uniqueExerciseIDs.insert(resolvedExercise.externalID)

            parsedRows.append(
                ValidatedCSVProgram.ParsedRow(
                    dayKey: dayKey,
                    exercise: resolvedExercise,
                    setNum: setNum,
                    setType: setType,
                    targetReps: targetReps,
                    targetRir: targetRir,
                    targetPct1rm: targetPct1rm,
                    notes: notes
                )
            )
        }

        if !unmatchedSet.isEmpty {
            throw CSVImportError.unmatchedExercises(unmatchedSet.sorted())
        }

        return ValidatedCSVProgram(
            programName: programName,
            source: source,
            orderedDays: orderedDays,
            rows: parsedRows,
            weekCount: uniqueWeeks.count,
            dayCount: orderedDays.count,
            setCount: parsedRows.count,
            uniqueExerciseCount: uniqueExerciseIDs.count
        )
    }

    /// Commits a pre-validated CSV program atomically in a single `context.save()`.
    /// Assigns safe monotonically increasing `externalID`s (`max existing + 1`).
    @MainActor
    static func commit(
        _ validated: ValidatedCSVProgram,
        into context: ModelContext
    ) throws -> CSVImportResult {
        // Re-verify duplicate name right before write in case store changed while previewing
        let existingPrograms = try context.fetch(FetchDescriptor<Program>())
        let lowerTarget = validated.programName.lowercased()
        if existingPrograms.contains(where: { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == lowerTarget }) {
            throw CSVImportError.duplicateProgramName(validated.programName)
        }

        let existingDays = try context.fetch(FetchDescriptor<ProgramDay>())
        let existingSets = try context.fetch(FetchDescriptor<ProgramSet>())

        let nextProgramID = (existingPrograms.map(\.externalID).max() ?? 0) + 1
        var nextDayID = (existingDays.map(\.externalID).max() ?? 0) + 1
        var nextSetID = (existingSets.map(\.externalID).max() ?? 0) + 1

        let program = Program(
            externalID: nextProgramID,
            name: validated.programName,
            source: validated.source,
            createdAt: .now
        )
        context.insert(program)

        var dayMap: [ValidatedCSVProgram.DayKey: ProgramDay] = [:]
        dayMap.reserveCapacity(validated.orderedDays.count)
        for dayKey in validated.orderedDays {
            let day = ProgramDay(
                externalID: nextDayID,
                weekNum: dayKey.week,
                dayNum: dayKey.dayNum,
                label: dayKey.label,
                program: program
            )
            nextDayID += 1
            context.insert(day)
            dayMap[dayKey] = day
        }

        for row in validated.rows {
            guard let day = dayMap[row.dayKey] else { continue }
            let programSet = ProgramSet(
                externalID: nextSetID,
                setNum: row.setNum,
                setType: row.setType,
                targetReps: row.targetReps,
                targetRir: row.targetRir,
                targetPct1rm: row.targetPct1rm,
                notes: row.notes,
                day: day,
                exercise: row.exercise
            )
            nextSetID += 1
            context.insert(programSet)
        }

        try context.save()

        return CSVImportResult(
            programName: validated.programName,
            source: validated.source,
            weekCount: validated.weekCount,
            dayCount: validated.dayCount,
            setCount: validated.setCount,
            uniqueExerciseCount: validated.uniqueExerciseCount
        )
    }

    /// Convenience one-step import (validates everything before any DB write, saves once).
    @MainActor
    static func importProgram(
        from data: Data,
        programName: String,
        source: String?,
        into context: ModelContext
    ) throws -> CSVImportResult {
        let text = try decodeUTF8(data)
        let validated = try parseAndValidate(
            csvText: text,
            programName: programName,
            source: source,
            in: context
        )
        return try commit(validated, into: context)
    }

    // MARK: - Numeric Parsing Helpers

    private static func parseRequiredInt(_ raw: String, column: String, row: Int) throws -> Int {
        guard !raw.isEmpty else {
            throw CSVImportError.rowParseError(row: row, message: "Missing required value for '\(column)'.")
        }
        guard let value = parseWholeNumber(raw) else {
            throw CSVImportError.rowParseError(row: row, message: "Invalid integer '\(raw)' in '\(column)'.")
        }
        return value
    }

    private static func parseOptionalInt(_ raw: String, column: String, row: Int) throws -> Int? {
        guard !raw.isEmpty else { return nil }
        guard let value = parseWholeNumber(raw) else {
            throw CSVImportError.rowParseError(row: row, message: "Invalid integer '\(raw)' in '\(column)'.")
        }
        return value
    }

    private static func parseOptionalDouble(_ raw: String, column: String, row: Int) throws -> Double? {
        guard !raw.isEmpty else { return nil }
        guard let value = Double(raw), value.isFinite else {
            throw CSVImportError.rowParseError(row: row, message: "Invalid number '\(raw)' in '\(column)'.")
        }
        return value
    }

    private static func parseWholeNumber(_ raw: String) -> Int? {
        if let direct = Int(raw) {
            return direct
        }
        guard let doubleValue = Double(raw),
              doubleValue.isFinite,
              doubleValue.truncatingRemainder(dividingBy: 1) == 0,
              doubleValue >= Double(Int.min),
              doubleValue < Double(Int.max) else {
            return nil
        }
        return Int(doubleValue)
    }
}
