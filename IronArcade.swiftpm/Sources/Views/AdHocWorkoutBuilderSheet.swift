import SwiftUI
import SwiftData

struct AdHocWorkoutBuilderSheet: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @AppStorage(AdHocWorkoutGenerator.availableEquipmentStorageKey) private var availableEquipmentJSON: String = ""
    @AppStorage(AdHocWorkoutGenerator.excludedExerciseIDsStorageKey) private var excludedExerciseIDsJSON: String = ""

    @Query(sort: \Exercise.name) private var allExercises: [Exercise]

    let onStartWorkout: (ProgramDay) -> Void

    @State private var selectedMuscles: [String] = []
    @State private var plansByMuscle: [String: MuscleGroupPlan] = [:]
    @State private var suggestedItems: [AdHocPlannedItem] = []
    @State private var sessionEquipmentFilter: Set<String>? = nil
    @State private var showEquipmentToday: Bool = false
    @State private var didInitialize: Bool = false
    @State private var saveError: String?

    private var candidates: [AdHocExerciseCandidate] {
        allExercises.map { ex in
            AdHocExerciseCandidate(
                id: ex.externalID,
                name: ex.name,
                primaryMuscle: ex.primaryMuscle,
                equipment: ex.equipment,
                movementPattern: ex.movementPattern,
                historyCount: ex.loggedSets.count
            )
        }
    }

    private var availableMuscles: [String] {
        AdHocWorkoutGenerator.orderedMuscles(from: candidates)
    }

    private var allEquipmentTypes: [String] {
        AdHocWorkoutGenerator.orderedEquipment(from: candidates)
    }

    private var excludedIDs: Set<Int> {
        AdHocWorkoutGenerator.decodeExcludedExerciseIDs(from: excludedExerciseIDsJSON)
    }

    private var totalSets: Int {
        suggestedItems.reduce(0) { $0 + $1.sets }
    }

    private var ctaShape: AnyShape {
        if theme.ctaIsCapsule {
            return AnyShape(Capsule())
        }
        return AnyShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
    }

    var body: some View {
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()

                VStack(spacing: 0) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            step1BodyParts

                            if !selectedMuscles.isEmpty {
                                step2MusclePlans
                            }

                            equipmentTodayCard

                            step3SuggestedExercises

                            if let saveError {
                                Text(saveError)
                                    .font(.caption)
                                    .foregroundStyle(theme.warning)
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(theme.warning.opacity(0.12))
                                    .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
                            }
                        }
                        .padding(16)
                    }

                    bottomStartBar
                }
            }
            .navigationTitle(theme.usesUppercaseHeaders ? "BUILD AD-HOC WORKOUT" : "Build Ad-Hoc Workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(theme.colorScheme, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(theme.secondaryText)
                }
            }
            .onAppear {
                guard !didInitialize else { return }
                didInitialize = true
                sessionEquipmentFilter = AdHocWorkoutGenerator.decodeAvailableEquipment(from: availableEquipmentJSON)
                regenerate()
            }
            .onChange(of: excludedExerciseIDsJSON) { _, _ in
                regenerate()
            }
        }
    }

    // MARK: - Step 1: Body Parts

    private var step1BodyParts: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader(number: "1", title: "Body Parts")

            if availableMuscles.isEmpty {
                Text("No exercises loaded yet. Import a JSON seed or backup in Settings first.")
                    .font(.subheadline)
                    .foregroundStyle(theme.secondaryText)
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
            } else {
                WrappingChipLayout(spacing: 8) {
                    ForEach(availableMuscles, id: \.self) { muscle in
                        let isSelected = selectedMuscles.contains(muscle)
                        Button {
                            toggleMuscle(muscle)
                        } label: {
                            Text(muscle.capitalized)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(isSelected ? theme.accentText : theme.primaryText)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(isSelected ? theme.accent : theme.surface)
                                .overlay(
                                    Capsule()
                                        .stroke(isSelected ? theme.accent : theme.surfaceBorder, lineWidth: 1)
                                )
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - Step 2: Volume & Targets per Muscle

    private var step2MusclePlans: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader(number: "2", title: "Exercises & Sets")

            VStack(spacing: 10) {
                ForEach(selectedMuscles, id: \.self) { muscle in
                    if let plan = plansByMuscle[muscle] {
                        musclePlanRow(plan)
                    }
                }
            }
        }
    }

    private func musclePlanRow(_ plan: MuscleGroupPlan) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(plan.muscle.capitalized)
                    .font(.subheadline.bold())
                    .foregroundStyle(theme.primaryText)
                Spacer()
                Button {
                    toggleMuscle(plan.muscle)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(theme.secondaryText.opacity(0.75))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(plan.muscle.capitalized)")
            }

            HStack(spacing: 8) {
                compactStepper(
                    title: "Exercises",
                    value: plan.exerciseCount,
                    range: 1...6
                ) { newVal in
                    plansByMuscle[plan.muscle]?.exerciseCount = newVal
                    regenerate()
                }

                compactStepper(
                    title: "Sets",
                    value: plan.setsPerExercise,
                    range: 1...8
                ) { newVal in
                    plansByMuscle[plan.muscle]?.setsPerExercise = newVal
                    regenerate()
                }

                compactStepper(
                    title: "Reps",
                    value: plan.targetReps,
                    range: 1...30
                ) { newVal in
                    plansByMuscle[plan.muscle]?.targetReps = newVal
                    regenerate()
                }
            }
        }
        .padding(12)
        .background(theme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                .stroke(theme.surfaceBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
    }

    private func compactStepper(
        title: String,
        value: Int,
        range: ClosedRange<Int>,
        onChange: @escaping (Int) -> Void
    ) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(theme.secondaryText)

            HStack(spacing: 0) {
                Button {
                    if value > range.lowerBound { onChange(value - 1) }
                } label: {
                    Image(systemName: "minus")
                        .font(.caption2.bold())
                        .foregroundStyle(value > range.lowerBound ? theme.primaryText : theme.secondaryText.opacity(0.35))
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .disabled(value <= range.lowerBound)

                Text("\(value)")
                    .font(.subheadline.bold().monospacedDigit())
                    .foregroundStyle(theme.primaryText)
                    .frame(minWidth: 24)

                Button {
                    if value < range.upperBound { onChange(value + 1) }
                } label: {
                    Image(systemName: "plus")
                        .font(.caption2.bold())
                        .foregroundStyle(value < range.upperBound ? theme.primaryText : theme.secondaryText.opacity(0.35))
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .disabled(value >= range.upperBound)
            }
            .background(theme.background.opacity(0.65))
            .overlay(
                RoundedRectangle(cornerRadius: max(6, theme.badgeCornerRadius - 2))
                    .stroke(theme.surfaceBorder, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: max(6, theme.badgeCornerRadius - 2)))
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Equipment Available Today

    private var equipmentTodayCard: some View {
        DisclosureGroup(isExpanded: $showEquipmentToday) {
            VStack(alignment: .leading, spacing: 10) {
                if !allEquipmentTypes.isEmpty {
                    WrappingChipLayout(spacing: 8) {
                        ForEach(allEquipmentTypes, id: \.self) { eq in
                            let isEnabled = isEquipmentEnabled(eq)
                            Button {
                                toggleEquipmentToday(eq)
                            } label: {
                                Text(eq.capitalized)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(isEnabled ? theme.accentText : theme.secondaryText)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(isEnabled ? theme.accent : theme.background.opacity(0.6))
                                    .overlay(
                                        Capsule()
                                            .stroke(isEnabled ? theme.accent : theme.surfaceBorder, lineWidth: 1)
                                    )
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if sessionEquipmentFilter != nil {
                        Button("Use All Equipment") {
                            sessionEquipmentFilter = nil
                            regenerate()
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.accent)
                    }
                }
                Text("Overrides apply to this workout only. Edit defaults in Settings → My Gym Equipment.")
                    .font(.caption2)
                    .foregroundStyle(theme.secondaryText)
            }
            .padding(.top, 10)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "dumbbell.fill")
                    .font(.caption)
                    .foregroundStyle(theme.accent)
                Text("Equipment Available Today")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.primaryText)
                Spacer()
                Text(equipmentSummaryLabel)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(theme.secondaryText)
            }
        }
        .tint(theme.accent)
        .padding(12)
        .background(theme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                .stroke(theme.surfaceBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
    }

    private var equipmentSummaryLabel: String {
        guard let filter = sessionEquipmentFilter else { return "All" }
        return "\(filter.count)/\(allEquipmentTypes.count)"
    }

    private func isEquipmentEnabled(_ eq: String) -> Bool {
        guard let filter = sessionEquipmentFilter else { return true }
        return filter.contains(eq)
    }

    private func toggleEquipmentToday(_ eq: String) {
        var current = sessionEquipmentFilter ?? Set(allEquipmentTypes)
        if current.contains(eq) {
            guard current.count > 1 else { return }
            current.remove(eq)
            sessionEquipmentFilter = current
        } else {
            current.insert(eq)
            sessionEquipmentFilter = (current.count >= allEquipmentTypes.count) ? nil : current
        }
        regenerate()
    }

    // MARK: - Step 3: Suggested Exercises

    private var step3SuggestedExercises: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                sectionHeader(number: "3", title: "Suggested Exercises")
                Spacer()
                if !suggestedItems.isEmpty {
                    Text("\(suggestedItems.count) • \(totalSets) sets")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(theme.secondaryText)
                }
            }

            if selectedMuscles.isEmpty {
                emptyBox(
                    icon: "figure.strengthtraining.traditional",
                    title: "Select one or more body parts above",
                    subtitle: "We'll pick balanced exercises using your gym's equipment and lift history."
                )
            } else if suggestedItems.isEmpty {
                emptyBox(
                    icon: "exclamationmark.triangle",
                    title: "No matching exercises found",
                    subtitle: "Try enabling more equipment above or removing exclusions in Settings → My Gym Equipment."
                )
            } else {
                VStack(spacing: 10) {
                    ForEach(Array(suggestedItems.enumerated()), id: \.element.id) { idx, item in
                        suggestedItemRow(index: idx + 1, item: item)
                    }
                }
            }
        }
    }

    private func suggestedItemRow(index: Int, item: AdHocPlannedItem) -> some View {
        let currentPickedIDs = Set(suggestedItems.map(\.id))
        let alts = AdHocWorkoutGenerator.alternatives(
            for: item.candidate,
            candidates: candidates,
            currentlyPickedIDs: currentPickedIDs,
            availableEquipment: sessionEquipmentFilter,
            excludedIDs: excludedIDs
        )

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Text("\(index)")
                    .font(.caption.bold().monospacedDigit())
                    .foregroundStyle(theme.accentText)
                    .frame(width: 24, height: 24)
                    .background(theme.accent)
                    .clipShape(Circle())

                VStack(alignment: .leading, spacing: 4) {
                    Text(item.candidate.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.primaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    WrappingChipLayout(spacing: 5) {
                        metaChip(item.candidate.primaryMuscle.capitalized)
                        metaChip(item.candidate.equipment.capitalized)
                        metaChip(AdHocWorkoutGenerator.formatPatternLabel(item.candidate.movementPattern))
                    }
                }

                Spacer(minLength: 4)

                Text("\(item.sets) × \(item.targetReps)")
                    .font(.caption.bold().monospacedDigit())
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(theme.accent.opacity(0.12))
                    .clipShape(Capsule())
                    .fixedSize(horizontal: true, vertical: false)
            }

            HStack(spacing: 10) {
                Menu {
                    if alts.isEmpty {
                        Text("No other alternatives match your filter")
                    } else {
                        ForEach(alts) { alt in
                            Button {
                                swapItem(at: index - 1, with: alt)
                            } label: {
                                Text("\(alt.name) (\(alt.equipment.capitalized))")
                            }
                        }
                    }
                } label: {
                    Label("Swap", systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(alts.isEmpty ? theme.secondaryText.opacity(0.45) : theme.primaryText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(theme.background.opacity(0.65))
                        .overlay(
                            Capsule()
                                .stroke(theme.surfaceBorder, lineWidth: 1)
                        )
                        .clipShape(Capsule())
                }
                .disabled(alts.isEmpty)

                if item.candidate.historyCount > 0 {
                    Text("\(item.candidate.historyCount) prior sets")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(theme.secondaryText)
                }

                Spacer()

                Button {
                    removeItem(id: item.id)
                } label: {
                    Label("Remove", systemImage: "minus.circle")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.red)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .background(theme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                .stroke(theme.surfaceBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
    }

    private func metaChip(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(theme.secondaryText)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(theme.background.opacity(0.7))
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private func emptyBox(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(theme.secondaryText.opacity(0.65))
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.primaryText)
                .multilineTextAlignment(.center)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(theme.secondaryText)
                .multilineTextAlignment(.center)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(theme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                .stroke(theme.surfaceBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
    }

    private var bottomStartBar: some View {
        VStack(spacing: 0) {
            Divider().overlay(theme.surfaceBorder)
            Button(action: startWorkout) {
                HStack(spacing: 8) {
                    Text(theme.startCTALabel)
                    Image(systemName: "arrow.right")
                        .font(.subheadline.weight(.bold))
                }
                .font(.system(.headline, design: theme.headerDesign).bold())
                .tracking(theme.usesUppercaseHeaders ? 1.0 : 0)
                .foregroundStyle(theme.accentText)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(suggestedItems.isEmpty ? theme.secondaryText.opacity(0.35) : theme.accent)
                .clipShape(ctaShape)
            }
            .disabled(suggestedItems.isEmpty)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(theme.surface)
        }
    }

    private func sectionHeader(number: String, title: String) -> some View {
        HStack(spacing: 7) {
            Text(number)
                .font(.caption2.bold().monospacedDigit())
                .foregroundStyle(theme.accent)
                .frame(width: 20, height: 20)
                .background(theme.accent.opacity(0.14))
                .clipShape(Circle())
            Text(theme.usesUppercaseHeaders ? title.uppercased() : title)
                .font(.caption.weight(.bold))
                .tracking(theme.usesUppercaseHeaders ? 0.9 : 0)
                .foregroundStyle(theme.secondaryText)
        }
    }

    // MARK: - Actions

    private func toggleMuscle(_ muscle: String) {
        if let idx = selectedMuscles.firstIndex(of: muscle) {
            selectedMuscles.remove(at: idx)
            plansByMuscle.removeValue(forKey: muscle)
        } else {
            selectedMuscles.append(muscle)
            plansByMuscle[muscle] = MuscleGroupPlan(
                muscle: muscle,
                exerciseCount: 2,
                setsPerExercise: 3,
                targetReps: 10
            )
        }
        regenerate()
    }

    private func regenerate() {
        let plans = selectedMuscles.compactMap { plansByMuscle[$0] }
        suggestedItems = AdHocWorkoutGenerator.generate(
            plans: plans,
            candidates: candidates,
            availableEquipment: sessionEquipmentFilter,
            excludedIDs: excludedIDs
        )
    }

    private func swapItem(at index: Int, with replacement: AdHocExerciseCandidate) {
        guard index >= 0, index < suggestedItems.count else { return }
        let existing = suggestedItems[index]
        suggestedItems[index] = AdHocPlannedItem(
            candidate: replacement,
            sets: existing.sets,
            targetReps: existing.targetReps
        )
    }

    private func removeItem(id: Int) {
        suggestedItems.removeAll { $0.id == id }
    }

    private func startWorkout() {
        guard !suggestedItems.isEmpty else { return }

        do {
            // 1. Lazily find or create the dedicated Ad-Hoc Workouts program.
            let targetProgramID = AdHocWorkoutGenerator.reservedProgramID
            let programDescriptor = FetchDescriptor<Program>(
                predicate: #Predicate { $0.externalID == targetProgramID }
            )
            let program: Program
            if let existing = try modelContext.fetch(programDescriptor).first {
                program = existing
            } else {
                let created = Program(
                    externalID: AdHocWorkoutGenerator.reservedProgramID,
                    name: "Ad-Hoc Workouts",
                    source: "iron-arcade-local"
                )
                modelContext.insert(created)
                program = created
            }

            // 2. Compute safe non-colliding IDs in the reserved 1.5B+ namespace.
            var maxDayDescriptor = FetchDescriptor<ProgramDay>(
                sortBy: [SortDescriptor(\.externalID, order: .reverse)]
            )
            maxDayDescriptor.fetchLimit = 1
            let maxDayID = try modelContext.fetch(maxDayDescriptor).first?.externalID ?? 0
            let nextDayExternalID = max(AdHocWorkoutGenerator.reservedIDFloor, maxDayID + 1)

            let nextDayNum = (program.days.filter { $0.weekNum == 1 }.map(\.dayNum).max() ?? 0) + 1
            let activeMuscles = suggestedItems.map(\.candidate.primaryMuscle)
            let dayLabel = AdHocWorkoutGenerator.formatDayLabel(for: activeMuscles)

            let newDay = ProgramDay(
                externalID: nextDayExternalID,
                weekNum: 1,
                dayNum: nextDayNum,
                label: dayLabel,
                program: program
            )
            modelContext.insert(newDay)

            var maxSetDescriptor = FetchDescriptor<ProgramSet>(
                sortBy: [SortDescriptor(\.externalID, order: .reverse)]
            )
            maxSetDescriptor.fetchLimit = 1
            let maxSetID = try modelContext.fetch(maxSetDescriptor).first?.externalID ?? 0
            var nextSetID = max(AdHocWorkoutGenerator.reservedIDFloor, maxSetID + 1)

            let exerciseMap = Dictionary(uniqueKeysWithValues: allExercises.map { ($0.externalID, $0) })

            for item in suggestedItems {
                guard let exercise = exerciseMap[item.candidate.id] else { continue }
                for setNum in 1...item.sets {
                    let ps = ProgramSet(
                        externalID: nextSetID,
                        setNum: setNum,
                        setType: .working,
                        targetReps: item.targetReps,
                        day: newDay,
                        exercise: exercise
                    )
                    modelContext.insert(ps)
                    nextSetID += 1
                }
            }

            try modelContext.save()
            saveError = nil
            onStartWorkout(newDay)
            dismiss()
        } catch {
            saveError = "Could not create ad-hoc workout: \(error.localizedDescription)"
        }
    }
}

// MARK: - Wrapping Chip Layout (iOS 16+)

private struct WrappingChipLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX + size.width > maxWidth, currentX > 0 {
                currentX = 0
                currentY += rowHeight + spacing
                rowHeight = 0
            }
            totalWidth = max(totalWidth, currentX + size.width)
            rowHeight = max(rowHeight, size.height)
            currentX += size.width + spacing
        }

        return CGSize(width: totalWidth, height: currentY + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var currentX = bounds.minX
        var currentY = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX + size.width > bounds.maxX, currentX > bounds.minX {
                currentX = bounds.minX
                currentY += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(
                at: CGPoint(x: currentX, y: currentY),
                proposal: ProposedViewSize(size)
            )
            rowHeight = max(rowHeight, size.height)
            currentX += size.width + spacing
        }
    }
}
