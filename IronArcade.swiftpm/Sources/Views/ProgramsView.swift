import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct ProgramsView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Program.name) private var programs: [Program]

    @State private var showingImporter = false
    @State private var programPendingDelete: Program?
    @State private var deleteError: String?

    var body: some View {
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()

                if programs.isEmpty {
                    ContentUnavailableView {
                        Label("No Programs", systemImage: "list.clipboard")
                    } description: {
                        Text("Tap + to import a program from CSV, or restore a JSON backup in Settings.")
                    } actions: {
                        Button {
                            showingImporter = true
                        } label: {
                            Label("Import CSV Program", systemImage: "plus")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(theme.accent)
                    }
                    .foregroundStyle(theme.primaryText, theme.secondaryText)
                } else {
                    List {
                        ForEach(programs) { program in
                            NavigationLink {
                                ProgramDetailView(program: program)
                            } label: {
                                programRow(program)
                            }
                            .listRowBackground(theme.surface)
                            .listRowSeparatorTint(theme.surfaceBorder)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    programPendingDelete = program
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationTitle("Programs")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingImporter = true
                    } label: {
                        Image(systemName: "plus")
                            .fontWeight(.semibold)
                    }
                    .accessibilityLabel("Import CSV Program")
                }
            }
            .sheet(isPresented: $showingImporter) {
                CSVProgramImportSheet()
                    .environment(\.appTheme, theme)
                    .preferredColorScheme(theme.colorScheme)
                    .tint(theme.accent)
            }
            .confirmationDialog(
                deleteDialogTitle,
                isPresented: Binding(
                    get: { programPendingDelete != nil },
                    set: { if !$0 { programPendingDelete = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Delete Program & All Data", role: .destructive) {
                    confirmDelete()
                }
                Button("Cancel", role: .cancel) {
                    programPendingDelete = nil
                }
            } message: {
                if let program = programPendingDelete {
                    let stats = programStats(program)
                    Text(
                        "This permanently deletes \"\(program.name)\", along with \(stats.days) day\(stats.days == 1 ? "" : "s"), \(stats.sets) planned set\(stats.sets == 1 ? "" : "s"), and \(stats.sessions) logged session\(stats.sessions == 1 ? "" : "s")."
                    )
                }
            }
            .alert("Unable to Delete", isPresented: Binding(
                get: { deleteError != nil },
                set: { if !$0 { deleteError = nil } }
            )) {
                Button("OK", role: .cancel) { deleteError = nil }
            } message: {
                Text(deleteError ?? "")
            }
        }
    }

    private var deleteDialogTitle: String {
        guard let program = programPendingDelete else { return "Delete Program?" }
        return "Delete \"\(program.name)\"?"
    }

    private func programStats(_ program: Program) -> (weeks: Int, days: Int, sets: Int, sessions: Int) {
        let weekCount = Set(program.days.map(\.weekNum)).count
        let dayCount = program.days.count
        let setCount = program.days.reduce(0) { $0 + $1.sets.count }
        let sessionCount = program.days.reduce(0) { $0 + $1.sessions.count }
        return (weekCount, dayCount, setCount, sessionCount)
    }

    private func programRow(_ program: Program) -> some View {
        let stats = programStats(program)
        return VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(theme.usesUppercaseHeaders ? program.name.uppercased() : program.name)
                    .font(.system(.headline, design: theme.headerDesign))
                    .foregroundStyle(theme.primaryText)

                if let source = program.source, !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(source)
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                }
            }

            HStack(spacing: 8) {
                statChip(value: stats.weeks, label: stats.weeks == 1 ? "wk" : "wks")
                statChip(value: stats.days, label: stats.days == 1 ? "day" : "days")
                statChip(value: stats.sets, label: stats.sets == 1 ? "set" : "sets")
                statChip(value: stats.sessions, label: stats.sessions == 1 ? "session" : "sessions", accented: stats.sessions > 0)
            }
        }
        .padding(.vertical, 4)
    }

    private func statChip(value: Int, label: String, accented: Bool = false) -> some View {
        HStack(spacing: 3) {
            Text("\(value)")
                .fontWeight(.semibold)
                .foregroundStyle(accented ? theme.accent : theme.primaryText)
            Text(label)
                .foregroundStyle(theme.secondaryText)
        }
        .font(.caption2.monospacedDigit())
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(theme.background)
        .clipShape(RoundedRectangle(cornerRadius: max(3, theme.cardCornerRadius / 2)))
        .overlay(
            RoundedRectangle(cornerRadius: max(3, theme.cardCornerRadius / 2))
                .stroke(theme.surfaceBorder, lineWidth: 1)
        )
    }

    private func confirmDelete() {
        guard let program = programPendingDelete else { return }
        programPendingDelete = nil
        modelContext.delete(program)
        do {
            try modelContext.save()
        } catch {
            deleteError = error.localizedDescription
        }
    }
}

// MARK: - Program Detail View (Weeks -> Days -> Exercises -> Planned Sets)

struct ProgramDetailView: View {
    @Environment(\.appTheme) private var theme
    let program: Program

    @State private var selectedWeek: Int?
    @State private var expandedNoteSetIDs: Set<Int> = []

    private var weekNumbers: [Int] {
        Set(program.days.map(\.weekNum)).sorted()
    }

    private var activeWeek: Int? {
        if let selectedWeek, weekNumbers.contains(selectedWeek) {
            return selectedWeek
        }
        return weekNumbers.first
    }

    private var daysInActiveWeek: [ProgramDay] {
        guard let week = activeWeek else { return [] }
        return program.days
            .filter { $0.weekNum == week }
            .sorted { $0.dayNum < $1.dayNum }
    }

    var body: some View {
        ZStack {
            theme.background.ignoresSafeArea()

            if weekNumbers.isEmpty {
                ContentUnavailableView(
                    "Empty Program",
                    systemImage: "calendar.badge.exclamationmark",
                    description: Text("This program does not have any scheduled days yet.")
                )
                .foregroundStyle(theme.primaryText, theme.secondaryText)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if let source = program.source, !source.isEmpty {
                            Text(source)
                                .font(.subheadline)
                                .foregroundStyle(theme.secondaryText)
                                .padding(.horizontal, 16)
                        }

                        if weekNumbers.count > 1 {
                            weekSelectorStrip
                        } else if let week = activeWeek {
                            Text(theme.usesUppercaseHeaders ? "WEEK \(week)" : "Week \(week)")
                                .font(.system(.subheadline, design: theme.headerDesign).bold())
                                .foregroundStyle(theme.secondaryText)
                                .padding(.horizontal, 16)
                        }

                        VStack(spacing: 14) {
                            ForEach(daysInActiveWeek) { day in
                                dayCard(day)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    .padding(.vertical, 12)
                }
            }
        }
        .navigationTitle(program.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if selectedWeek == nil {
                selectedWeek = weekNumbers.first
            }
        }
    }

    private var weekSelectorStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(weekNumbers, id: \.self) { week in
                    let isSelected = week == activeWeek
                    Button {
                        selectedWeek = week
                    } label: {
                        Text(theme.usesUppercaseHeaders ? "WK \(week)" : "Week \(week)")
                            .font(.system(.subheadline, design: theme.headerDesign).bold().monospacedDigit())
                            .foregroundStyle(isSelected ? theme.accentText : theme.primaryText)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(isSelected ? theme.accent : theme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius)))
                            .overlay(
                                RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius))
                                    .stroke(isSelected ? theme.accent : theme.surfaceBorder, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private struct ExerciseGroup: Identifiable {
        let id: Int
        let name: String
        let muscle: String
        let sets: [ProgramSet]
        let labels: [String]
    }

    private func groupedExercises(for day: ProgramDay) -> [ExerciseGroup] {
        var bucket: [Int: (name: String, muscle: String, minExternalID: Int, sets: [ProgramSet])] = [:]

        for ps in day.sets {
            let exID = ps.exercise?.externalID ?? -ps.externalID
            let name = ps.exercise?.name ?? "Unknown Exercise"
            let muscle = ps.exercise?.primaryMuscle ?? ""
            if var entry = bucket[exID] {
                entry.minExternalID = min(entry.minExternalID, ps.externalID)
                entry.sets.append(ps)
                bucket[exID] = entry
            } else {
                bucket[exID] = (name, muscle, ps.externalID, [ps])
            }
        }

        return bucket
            .sorted { lhs, rhs in
                if lhs.value.minExternalID != rhs.value.minExternalID {
                    return lhs.value.minExternalID < rhs.value.minExternalID
                }
                return lhs.key < rhs.key
            }
            .map { exID, entry in
                let sortedSets = entry.sets.sorted { lhs, rhs in
                    if lhs.setType.sortPriority != rhs.setType.sortPriority {
                        return lhs.setType.sortPriority < rhs.setType.sortPriority
                    }
                    if lhs.setNum != rhs.setNum {
                        return lhs.setNum < rhs.setNum
                    }
                    return lhs.externalID < rhs.externalID
                }
                let labels = WorkoutLogic.labelSets(sortedSets.map(\.setType))
                return ExerciseGroup(
                    id: exID,
                    name: entry.name,
                    muscle: entry.muscle,
                    sets: sortedSets,
                    labels: labels
                )
            }
    }

    private func dayCard(_ day: ProgramDay) -> some View {
        let groups = groupedExercises(for: day)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(theme.usesUppercaseHeaders ? "DAY \(day.dayNum)" : "Day \(day.dayNum)")
                        .font(.system(.caption2, design: theme.headerDesign).bold().monospacedDigit())
                        .foregroundStyle(theme.accent)
                    Text(day.label)
                        .font(.system(.headline, design: theme.headerDesign))
                        .foregroundStyle(theme.primaryText)
                }
                Spacer()
                Text("\(day.sets.count) sets")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(theme.secondaryText)
            }

            if groups.isEmpty {
                Text("No sets scheduled for this day.")
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)
            } else {
                VStack(spacing: 12) {
                    ForEach(Array(groups.enumerated()), id: \.element.id) { idx, group in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(group.name)
                                    .font(.subheadline.bold())
                                    .foregroundStyle(theme.primaryText)
                                Spacer()
                                if !group.muscle.isEmpty {
                                    Text(group.muscle)
                                        .font(.caption2)
                                        .foregroundStyle(theme.secondaryText)
                                }
                            }

                            VStack(spacing: 4) {
                                ForEach(Array(zip(group.sets, group.labels)), id: \.0.externalID) { ps, label in
                                    plannedSetRow(ps, label: label)
                                }
                            }
                        }

                        if idx < groups.count - 1 {
                            Divider().overlay(theme.surfaceBorder.opacity(0.6))
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                .stroke(theme.surfaceBorder, lineWidth: 1)
        )
    }

    private func plannedSetRow(_ ps: ProgramSet, label: String) -> some View {
        let trimmedNote = ps.notes?.trimmingCharacters(in: .whitespacesAndNewlines)
        let showNote = trimmedNote.flatMap { note in
            (!note.isEmpty && !isRedundantNote(note, setType: ps.setType)) ? note : nil
        }
        let isExpanded = expandedNoteSetIDs.contains(ps.externalID)

        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text(label)
                    .font(.caption.bold().monospacedDigit())
                    .foregroundStyle(badgeForeground(ps.setType))
                    .frame(minWidth: 28)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .background(badgeBackground(ps.setType))
                    .clipShape(RoundedRectangle(cornerRadius: 4))

                Text(repsText(for: ps))
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(theme.primaryText)

                if let rir = ps.targetRir {
                    Text("RIR \(rir)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(theme.secondaryText)
                }

                if let pct = ps.targetPct1rm {
                    Text("\(WorkoutLogic.formatPct1RM(pct)) 1RM")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(theme.accent)
                }

                Spacer(minLength: 4)
            }

            if let note = showNote {
                Text(note)
                    .font(.caption2)
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(isExpanded ? nil : 3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 44)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if isExpanded {
                            expandedNoteSetIDs.remove(ps.externalID)
                        } else {
                            expandedNoteSetIDs.insert(ps.externalID)
                        }
                    }
            }
        }
        .padding(.vertical, 2)
    }

    private func repsText(for ps: ProgramSet) -> String {
        if ps.setType == .amrap {
            if let reps = ps.targetReps {
                return "\(reps)+ AMRAP"
            }
            return "AMRAP"
        }
        if let reps = ps.targetReps {
            return "\(reps) reps"
        }
        return "—"
    }

    private func isRedundantNote(_ note: String, setType: SetType) -> Bool {
        let normalized = note.lowercased().replacingOccurrences(of: " ", with: "")
        return normalized == setType.rawValue && setType != .working
    }

    private func badgeForeground(_ type: SetType) -> Color {
        switch type {
        case .warmup: return theme.secondaryText
        case .working: return theme.primaryText
        case .amrap, .failure: return theme.accent
        case .dropset: return theme.warning
        }
    }

    private func badgeBackground(_ type: SetType) -> Color {
        switch type {
        case .warmup: return theme.background
        case .working: return theme.surfaceBorder.opacity(0.45)
        case .amrap, .failure: return theme.accent.opacity(0.16)
        case .dropset: return theme.warning.opacity(0.16)
        }
    }
}

// MARK: - CSV Program Import Sheet

private struct CSVProgramImportSheet: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var programName = ""
    @State private var source = ""
    @State private var selectedFileName: String?
    @State private var loadedCSVText: String?

    @State private var showingFileImporter = false
    @State private var validatedProgram: ValidatedCSVProgram?
    @State private var validationError: CSVImportError?
    @State private var generalError: String?

    var body: some View {
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        formSection
                        fileSection
                        statusSection

                        Button {
                            commitImport()
                        } label: {
                            Label(
                                theme.usesUppercaseHeaders ? "IMPORT PROGRAM" : "Import Program",
                                systemImage: "square.and.arrow.down"
                            )
                            .font(.system(.headline, design: theme.headerDesign))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(theme.accent)
                        .disabled(validatedProgram == nil)
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Import CSV Program")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .fileImporter(
                isPresented: $showingFileImporter,
                allowedContentTypes: [.commaSeparatedText, .plainText],
                allowsMultipleSelection: false
            ) { result in
                handleFileSelection(result)
            }
            .onChange(of: programName) { _, _ in
                if loadedCSVText != nil {
                    revalidate()
                }
            }
            .onChange(of: source) { _, _ in
                if loadedCSVText != nil {
                    revalidate()
                }
            }
        }
    }

    private var formSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                labelText("Program Name *")
                TextField("e.g. PHAT Block 2", text: $programName)
                    .textInputAutocapitalization(.words)
                    .padding(10)
                    .background(theme.background)
                    .foregroundStyle(theme.primaryText)
                    .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 2)))
                    .overlay(
                        RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 2))
                            .stroke(theme.surfaceBorder, lineWidth: 1)
                    )
            }

            VStack(alignment: .leading, spacing: 4) {
                labelText("Source (Optional)")
                TextField("e.g. Layne Norton / Coach PDF", text: $source)
                    .textInputAutocapitalization(.words)
                    .padding(10)
                    .background(theme.background)
                    .foregroundStyle(theme.primaryText)
                    .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 2)))
                    .overlay(
                        RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 2))
                            .stroke(theme.surfaceBorder, lineWidth: 1)
                    )
            }
        }
        .padding(14)
        .background(theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                .stroke(theme.surfaceBorder, lineWidth: 1)
        )
    }

    private var fileSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            labelText("CSV File")

            Button {
                showingFileImporter = true
            } label: {
                HStack {
                    Image(systemName: selectedFileName == nil ? "doc.badge.plus" : "doc.text.fill")
                        .foregroundStyle(theme.accent)
                    Text(selectedFileName ?? "Choose CSV File…")
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(1)
                    Spacer()
                    Text(selectedFileName == nil ? "Browse" : "Change")
                        .font(.caption.bold())
                        .foregroundStyle(theme.accent)
                }
                .padding(12)
                .background(theme.background)
                .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 2)))
                .overlay(
                    RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 2))
                        .stroke(theme.surfaceBorder, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)

            Text("Required columns: \(CSVProgramImporter.requiredColumns.joined(separator: ", "))")
                .font(.caption2.monospaced())
                .foregroundStyle(theme.secondaryText)
        }
        .padding(14)
        .background(theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                .stroke(theme.surfaceBorder, lineWidth: 1)
        )
    }

    @ViewBuilder
    private var statusSection: some View {
        if let error = validationError {
            VStack(alignment: .leading, spacing: 8) {
                Label(error.title, systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline.bold())
                    .foregroundStyle(theme.warning)

                if !error.detailItems.isEmpty {
                    Text(detailHeading(for: error))
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(error.detailItems, id: \.self) { item in
                            Text("• \(item)")
                                .font(.caption.monospaced())
                                .foregroundStyle(theme.primaryText)
                                .textSelection(.enabled)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.background)
                    .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 2)))
                } else if let desc = error.errorDescription {
                    Text(desc)
                        .font(.caption)
                        .foregroundStyle(theme.primaryText)
                }

                Text("No changes have been written to the database.")
                    .font(.caption2)
                    .foregroundStyle(theme.secondaryText)
            }
            .padding(14)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                    .stroke(theme.warning.opacity(0.6), lineWidth: 1)
            )
        } else if let generalError {
            VStack(alignment: .leading, spacing: 6) {
                Label("Import Failed", systemImage: "xmark.octagon.fill")
                    .font(.subheadline.bold())
                    .foregroundStyle(theme.warning)
                Text(generalError)
                    .font(.caption)
                    .foregroundStyle(theme.primaryText)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                    .stroke(theme.warning.opacity(0.6), lineWidth: 1)
            )
        } else if let preview = validatedProgram {
            VStack(alignment: .leading, spacing: 10) {
                Label("Ready to Import", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.bold())
                    .foregroundStyle(theme.success)

                Text("\"\(preview.programName)\" passed all checks. No writes occur until you tap Import.")
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)

                HStack(spacing: 10) {
                    previewStat("\(preview.weekCount)", label: "Weeks")
                    previewStat("\(preview.dayCount)", label: "Days")
                    previewStat("\(preview.setCount)", label: "Sets")
                    previewStat("\(preview.uniqueExerciseCount)", label: "Exercises")
                }
            }
            .padding(14)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                    .stroke(theme.success.opacity(0.55), lineWidth: 1)
            )
        }
    }

    private func detailHeading(for error: CSVImportError) -> String {
        switch error {
        case .missingColumns:
            return "Add these columns to your CSV header row:"
        case .duplicateHeaders:
            return "Remove duplicate header entries:"
        case .unmatchedExercises(let names):
            return "\(names.count) exercise name\(names.count == 1 ? "" : "s") did not match any exercise or alias:"
        default:
            return ""
        }
    }

    private func previewStat(_ value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.headline.bold().monospacedDigit())
                .foregroundStyle(theme.primaryText)
            Text(label)
                .font(.caption2)
                .foregroundStyle(theme.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(theme.background)
        .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 2)))
    }

    private func labelText(_ text: String) -> some View {
        Text(theme.usesUppercaseHeaders ? text.uppercased() : text)
            .font(.system(.caption2, design: theme.headerDesign).bold())
            .foregroundStyle(theme.secondaryText)
    }

    private func handleFileSelection(_ result: Result<[URL], Error>) {
        generalError = nil
        validationError = nil
        validatedProgram = nil

        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            selectedFileName = url.lastPathComponent
            if programName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                programName = url.deletingPathExtension().lastPathComponent
                    .replacingOccurrences(of: "_", with: " ")
                    .replacingOccurrences(of: "-", with: " ")
            }
            do {
                loadedCSVText = try CSVProgramImporter.readCSVText(from: url)
                revalidate()
            } catch let error as CSVImportError {
                loadedCSVText = nil
                validationError = error
            } catch {
                loadedCSVText = nil
                generalError = error.localizedDescription
            }
        case .failure(let error):
            generalError = error.localizedDescription
        }
    }

    private func revalidate() {
        generalError = nil
        validationError = nil
        validatedProgram = nil

        guard let text = loadedCSVText else { return }
        do {
            validatedProgram = try CSVProgramImporter.parseAndValidate(
                csvText: text,
                programName: programName,
                source: source,
                in: modelContext
            )
        } catch let error as CSVImportError {
            validationError = error
        } catch {
            generalError = error.localizedDescription
        }
    }

    private func commitImport() {
        guard let preview = validatedProgram else { return }
        generalError = nil
        do {
            _ = try CSVProgramImporter.commit(preview, into: modelContext)
            dismiss()
        } catch let error as CSVImportError {
            validatedProgram = nil
            validationError = error
        } catch {
            generalError = error.localizedDescription
        }
    }
}
