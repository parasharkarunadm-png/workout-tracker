import SwiftUI
import SwiftData

struct SwapExerciseSheet: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Exercise.name) private var allExercises: [Exercise]

    let originalExercise: Exercise
    let currentExercise: Exercise
    let programDay: ProgramDay
    let currentSwaps: [Int: Int]
    let loggedExerciseIDs: Set<Int>
    let onSelect: (Exercise) -> Void

    @State private var searchText: String = ""
    @State private var selectedExercise: Exercise?

    private func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var candidates: [Exercise] {
        let targetMuscle = normalized(currentExercise.primaryMuscle)
        let targetPattern = normalized(currentExercise.movementPattern)

        // Exclude exercises scheduled on this day, but allow swapped-out originals back in.
        var excludedIDs = Set(programDay.sets.compactMap { $0.exercise?.externalID })
        let swappedOutIDs = Set(currentSwaps.keys)
        excludedIDs.subtract(swappedOutIDs)

        // Exclude exercises already logged in this session.
        excludedIDs.formUnion(loggedExerciseIDs)

        // Exclude exercises already swapped into another slot.
        excludedIDs.formUnion(currentSwaps.values)

        // Always exclude the currently displayed exercise for this slot.
        excludedIDs.insert(currentExercise.externalID)

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        return allExercises.filter { ex in
            guard !excludedIDs.contains(ex.externalID) else { return false }
            guard normalized(ex.primaryMuscle) == targetMuscle else { return false }
            guard normalized(ex.movementPattern) == targetPattern else { return false }
            if !query.isEmpty {
                let matchesName = ex.name.lowercased().contains(query)
                let matchesEquip = ex.equipment.lowercased().contains(query)
                return matchesName || matchesEquip
            }
            return true
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()

                VStack(spacing: 12) {
                    currentBanner

                    if candidates.isEmpty {
                        emptyState
                    } else {
                        List {
                            ForEach(candidates, id: \.externalID) { candidate in
                                candidateRow(candidate)
                                    .listRowBackground(theme.surface)
                                    .listRowSeparatorTint(theme.surfaceBorder)
                            }
                        }
                        .listStyle(.insetGrouped)
                        .scrollContentBackground(.hidden)
                    }

                    confirmBar
                }
            }
            .navigationTitle(theme.usesUppercaseHeaders ? "SWAP EXERCISE" : "Swap Exercise")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "Filter by name or equipment")
            .toolbarColorScheme(theme.colorScheme, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(theme.secondaryText)
                }
            }
        }
    }

    private var currentBanner: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Replacing")
                .font(.caption)
                .foregroundStyle(theme.secondaryText)
            Text(currentExercise.name)
                .font(.system(.headline, design: theme.headerDesign))
                .foregroundStyle(theme.primaryText)
            Text("Matching \(currentExercise.primaryMuscle.capitalized) • \(currentExercise.movementPattern.capitalized)")
                .font(.caption2)
                .foregroundStyle(theme.accent)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                .stroke(theme.surfaceBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
        .padding(.horizontal)
        .padding(.top, 8)
    }

    private func candidateRow(_ candidate: Exercise) -> some View {
        let isSelected = selectedExercise?.externalID == candidate.externalID
        let isOriginal = candidate.externalID == originalExercise.externalID

        return Button {
            selectedExercise = candidate
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(candidate.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(theme.primaryText)
                        if isOriginal {
                            Text("ORIGINAL")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(theme.accentText)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(theme.accent)
                                .clipShape(Capsule())
                        }
                    }
                    Text(candidate.equipment.capitalized)
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                }

                Spacer()

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? theme.accent : theme.secondaryText.opacity(0.6))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.largeTitle)
                .foregroundStyle(theme.secondaryText.opacity(0.6))
            Text("No matching alternatives available.")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(theme.primaryText)
            Text("Only unscheduled, unlogged exercises with the same muscle group and movement pattern are shown.")
                .font(.caption)
                .foregroundStyle(theme.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var confirmBar: some View {
        Button {
            guard let selectedExercise else { return }
            onSelect(selectedExercise)
            dismiss()
        } label: {
            Text(theme.usesUppercaseHeaders ? "CONFIRM SWAP" : "Confirm Swap")
                .font(.system(.headline, design: theme.headerDesign).bold())
                .foregroundStyle(theme.accentText)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(selectedExercise == nil ? theme.secondaryText.opacity(0.35) : theme.accent)
                .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
        }
        .disabled(selectedExercise == nil)
        .padding(.horizontal)
        .padding(.bottom, 12)
    }
}
