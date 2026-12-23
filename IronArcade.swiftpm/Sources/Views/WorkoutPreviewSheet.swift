import SwiftUI

struct WorkoutPreviewSheet: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    let programName: String
    let programDay: ProgramDay

    private struct PreviewExerciseGroup: Identifiable {
        let id: Int
        let exercise: Exercise
        let sets: [ProgramSet]
        let labels: [String]
    }

    private var groups: [PreviewExerciseGroup] {
        let sortedAll = programDay.sets.sorted {
            if $0.setNum != $1.setNum { return $0.setNum < $1.setNum }
            return $0.externalID < $1.externalID
        }

        var order: [Int] = []
        var bucket: [Int: (Exercise, [ProgramSet])] = [:]

        for ps in sortedAll {
            guard let ex = ps.exercise else { continue }
            if bucket[ex.externalID] == nil {
                order.append(ex.externalID)
                bucket[ex.externalID] = (ex, [ps])
            } else {
                bucket[ex.externalID]?.1.append(ps)
            }
        }

        return order.compactMap { exID in
            guard let (ex, sets) = bucket[exID] else { return nil }
            let sortedSets = sets.sorted {
                if $0.setType.sortPriority != $1.setType.sortPriority {
                    return $0.setType.sortPriority < $1.setType.sortPriority
                }
                if $0.setNum != $1.setNum { return $0.setNum < $1.setNum }
                return $0.externalID < $1.externalID
            }
            let labels = WorkoutLogic.labelSets(sortedSets.map(\.setType))
            return PreviewExerciseGroup(id: exID, exercise: ex, sets: sortedSets, labels: labels)
        }
    }

    private var totalSets: Int {
        groups.reduce(0) { $0 + $1.sets.count }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        headerSummary

                        if groups.isEmpty {
                            Text("No exercises scheduled for this day.")
                                .font(.subheadline)
                                .foregroundStyle(theme.secondaryText)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 32)
                        } else {
                            ForEach(groups) { group in
                                exerciseCard(group)
                            }
                        }
                    }
                    .padding()
                }
            }
            .navigationTitle(theme.usesUppercaseHeaders ? "WORKOUT PREVIEW" : "Workout Preview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(theme.colorScheme, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Close") { dismiss() }
                        .foregroundStyle(theme.accent)
                }
            }
        }
    }

    private var headerSummary: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(programName)
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.accent)
                .textCase(theme.usesUppercaseHeaders ? .uppercase : nil)

            Text(programDay.label)
                .font(.system(.title3, design: theme.headerDesign).bold())
                .foregroundStyle(theme.primaryText)

            HStack(spacing: 14) {
                Label("Week \(programDay.weekNum) • Day \(programDay.dayNum)", systemImage: "calendar")
                Label("\(groups.count) exercises", systemImage: "dumbbell")
                Label("\(totalSets) sets", systemImage: "list.number")
            }
            .font(.caption)
            .foregroundStyle(theme.secondaryText)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                .stroke(theme.surfaceBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
    }

    private func exerciseCard(_ group: PreviewExerciseGroup) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(group.exercise.name)
                        .font(.system(.headline, design: theme.headerDesign))
                        .foregroundStyle(theme.primaryText)
                    Text("\(group.exercise.primaryMuscle.capitalized) • \(group.exercise.equipment.capitalized)")
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                }
                Spacer()
                Text("\(group.sets.count) sets")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(theme.accent.opacity(0.14))
                    .clipShape(Capsule())
            }

            Divider().overlay(theme.surfaceBorder)

            VStack(spacing: 6) {
                ForEach(Array(zip(group.labels, group.sets)), id: \.1.externalID) { label, ps in
                    HStack(spacing: 10) {
                        Text(label)
                            .font(.caption.weight(.bold).monospaced())
                            .foregroundStyle(badgeColor(for: ps.setType))
                            .frame(width: 30, alignment: .leading)

                        Text(targetDescription(for: ps))
                            .font(.subheadline)
                            .foregroundStyle(theme.primaryText)

                        Spacer()

                        if let rir = ps.targetRir {
                            Text("RIR \(rir)")
                                .font(.caption)
                                .foregroundStyle(theme.secondaryText)
                        }
                    }
                    if let notes = ps.notes, !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(notes)
                            .font(.caption2)
                            .foregroundStyle(theme.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.leading, 40)
                    }
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                .stroke(theme.surfaceBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
    }

    private func targetDescription(for ps: ProgramSet) -> String {
        let repPart: String
        if ps.setType == .amrap || ps.targetReps == nil {
            repPart = "AMRAP"
        } else if let reps = ps.targetReps {
            repPart = "\(reps) reps"
        } else {
            repPart = "Target reps"
        }

        var parts = [repPart]
        if let pct = ps.targetPct1rm, pct > 0 {
            let percent = pct <= 1.5 ? pct * 100.0 : pct
            let rounded = percent.rounded()
            let formatted = abs(percent - rounded) < 0.05
                ? "\(Int(rounded))%"
                : String(format: "%.1f%%", percent)
            parts.append("@ \(formatted) 1RM")
        }
        if ps.setType == .warmup {
            parts.append("(Warm-up)")
        } else if ps.setType == .dropset {
            parts.append("(Drop)")
        } else if ps.setType == .failure {
            parts.append("(Failure)")
        }
        return parts.joined(separator: " ")
    }

    private func badgeColor(for type: SetType) -> Color {
        switch type {
        case .warmup: return theme.secondaryText
        case .working: return theme.primaryText
        case .amrap: return theme.warning
        case .dropset: return theme.accent
        case .failure: return theme.success
        }
    }
}
