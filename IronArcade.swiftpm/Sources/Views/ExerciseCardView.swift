import SwiftUI

struct ExerciseSlot: Identifiable {
    let id: Int // originalExercise.externalID
    let originalExercise: Exercise
    let plannedSets: [ProgramSet] // sorted stably by (setType.sortPriority, setNum, externalID)
    let setLabels: [String] // generated via WorkoutLogic.labelSets
}

struct ExerciseCardView: View {
    @Environment(\.appTheme) private var theme

    let slot: ExerciseSlot
    let effectiveExercise: Exercise
    let isSwapped: Bool
    let loggedPlannedByPSID: [Int: LoggedSet]
    let adHocLoggedSets: [LoggedSet]
    let historicalBest: SetPerformanceSnapshot?
    let isExpanded: Bool
    let canSwap: Bool
    let onToggleExpand: () -> Void
    let onSwapTapped: () -> Void
    let onUndoLastSet: () -> Void
    let onLogPlannedSet: (ProgramSet, Double, Int, Int?) -> Void
    let onLogAdHocSet: (SetType, Double, Int, Int?) -> Void

    @State private var showingAdHocForm: Bool = false

    private var loggedPlannedCount: Int {
        slot.plannedSets.reduce(0) { count, ps in
            count + (loggedPlannedByPSID[ps.externalID] != nil ? 1 : 0)
        }
    }

    private var totalLoggedCount: Int {
        loggedPlannedCount + adHocLoggedSets.count
    }

    private var progressFraction: Double {
        guard !slot.plannedSets.isEmpty else { return 0 }
        return min(1.0, Double(loggedPlannedCount) / Double(slot.plannedSets.count))
    }

    private var isComplete: Bool {
        !slot.plannedSets.isEmpty && loggedPlannedCount == slot.plannedSets.count
    }

    private var suggestedWeightPlaceholder: String {
        if let best = historicalBest {
            if best.weightLb.truncatingRemainder(dividingBy: 1) == 0 {
                return "\(Int(best.weightLb)) lb"
            }
            return String(format: "%.1f lb", best.weightLb)
        }
        return "lb"
    }

    private var adHocLabels: [String] {
        WorkoutLogic.labelSets(adHocLoggedSets.map(\.setType))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            cardHeader

            // Progress bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(theme.surfaceBorder.opacity(0.45))
                    Rectangle()
                        .fill(isComplete ? theme.success : theme.accent)
                        .frame(width: geo.size.width * progressFraction)
                        .animation(.easeInOut(duration: 0.25), value: progressFraction)
                }
            }
            .frame(height: 4)

            if isExpanded {
                VStack(alignment: .leading, spacing: 12) {
                    lastBestBanner

                    ForEach(Array(zip(slot.setLabels, slot.plannedSets)), id: \.1.externalID) { label, ps in
                        if let logged = loggedPlannedByPSID[ps.externalID] {
                            completedSetRow(label: label, logged: logged, isAdHoc: false)
                        } else {
                            PendingSetRowView(
                                label: label,
                                programSet: ps,
                                weightPlaceholder: suggestedWeightPlaceholder,
                                onLog: { weight, reps, rir in
                                    onLogPlannedSet(ps, weight, reps, rir)
                                }
                            )
                            .id(ps.externalID)
                        }
                    }

                    if !adHocLoggedSets.isEmpty {
                        Divider().overlay(theme.surfaceBorder)
                        Text(theme.usesUppercaseHeaders ? "AD-HOC SETS" : "Ad-Hoc Sets")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(theme.secondaryText)

                        ForEach(Array(zip(adHocLabels, adHocLoggedSets)), id: \.1.externalID) { label, logged in
                            completedSetRow(label: "+\(label)", logged: logged, isAdHoc: true)
                        }
                    }

                    Divider().overlay(theme.surfaceBorder)

                    if showingAdHocForm {
                        AddAdHocSetFormView(
                            weightPlaceholder: suggestedWeightPlaceholder,
                            onAdd: { setType, weight, reps, rir in
                                onLogAdHocSet(setType, weight, reps, rir)
                                showingAdHocForm = false
                            },
                            onCancel: {
                                showingAdHocForm = false
                            }
                        )
                    } else {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showingAdHocForm = true
                            }
                        } label: {
                            Label("Add Ad-Hoc Set", systemImage: "plus.circle")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(theme.accent)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(theme.accent.opacity(0.1))
                                .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 2)))
                        }
                    }
                }
                .padding()
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(theme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                .stroke(isComplete ? theme.success.opacity(0.55) : theme.surfaceBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
    }

    private var cardHeader: some View {
        HStack(spacing: 8) {
            Button(action: onToggleExpand) {
                HStack(spacing: 10) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(theme.accent)
                        .frame(width: 14)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(effectiveExercise.name)
                            .font(.system(.headline, design: theme.headerDesign))
                            .foregroundStyle(theme.primaryText)
                            .multilineTextAlignment(.leading)

                        HStack(spacing: 6) {
                            Text("\(loggedPlannedCount)/\(slot.plannedSets.count) sets")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(isComplete ? theme.success : theme.secondaryText)

                            if !adHocLoggedSets.isEmpty {
                                Text("+\(adHocLoggedSets.count) ad-hoc")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(theme.accent)
                            }

                            if isSwapped {
                                Text("• Swapped from \(slot.originalExercise.name)")
                                    .font(.caption2)
                                    .foregroundStyle(theme.warning)
                                    .lineLimit(1)
                            }
                        }
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if totalLoggedCount > 0 {
                Button(action: onUndoLastSet) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.warning)
                        .frame(width: 34, height: 34)
                        .background(theme.warning.opacity(0.12))
                        .clipShape(Circle())
                }
                .accessibilityLabel("Undo last set for \(effectiveExercise.name)")
            }

            Button(action: onSwapTapped) {
                Image(systemName: canSwap ? "arrow.triangle.2.circlepath" : "lock.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(canSwap ? theme.secondaryText : theme.secondaryText.opacity(0.45))
                    .frame(width: 34, height: 34)
                    .background(theme.surfaceBorder.opacity(canSwap ? 0.28 : 0.14))
                    .clipShape(Circle())
            }
            .disabled(!canSwap)
            .accessibilityLabel(canSwap ? "Swap \(effectiveExercise.name)" : "Swap locked after logging")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var lastBestBanner: some View {
        HStack(spacing: 6) {
            Image(systemName: "chart.line.uptrend.xyaxis")
                .font(.caption)
                .foregroundStyle(theme.secondaryText)
            if let best = historicalBest {
                Text("Last best: \(WorkoutLogic.formatWeight(best.weightLb)) × \(best.reps)")
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(theme.secondaryText)
            } else {
                Text("No prior working-set history (first set sets baseline)")
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(theme.background.opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 2)))
    }

    private func completedSetRow(label: String, logged: LoggedSet, isAdHoc: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .font(.subheadline)
                .foregroundStyle(theme.success)

            Text(label)
                .font(.caption.weight(.bold).monospaced())
                .foregroundStyle(theme.primaryText)
                .frame(minWidth: 28, alignment: .leading)

            Text("\(WorkoutLogic.formatWeight(logged.weightLb)) × \(logged.reps)")
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(theme.primaryText)

            if let rir = logged.rir {
                Text("RIR \(rir)")
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)
            }

            if let rest = logged.restSecs, rest > 0 {
                Text("• \(WorkoutLogic.formatDuration(seconds: rest))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(theme.secondaryText)
            }

            Spacer()

            if logged.isPR {
                HStack(spacing: 3) {
                    Image(systemName: "trophy.fill")
                    Text("PR")
                }
                .font(.caption2.weight(.heavy))
                .foregroundStyle(theme.background)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(theme.success)
                .clipShape(Capsule())
            } else if isAdHoc {
                Text(logged.setType.rawValue.uppercased())
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(theme.accent.opacity(0.14))
                    .clipShape(Capsule())
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(theme.success.opacity(0.08))
        .overlay(
            RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 2))
                .stroke(logged.isPR ? theme.success.opacity(0.55) : theme.success.opacity(0.2), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 2)))
    }
}

private struct PendingSetRowView: View {
    @Environment(\.appTheme) private var theme

    let label: String
    let programSet: ProgramSet
    let weightPlaceholder: String
    let onLog: (Double, Int, Int?) -> Void

    @State private var weightText: String = ""
    @State private var repsText: String
    @State private var rirText: String
    @State private var validationError: String?

    init(
        label: String,
        programSet: ProgramSet,
        weightPlaceholder: String,
        onLog: @escaping (Double, Int, Int?) -> Void
    ) {
        self.label = label
        self.programSet = programSet
        self.weightPlaceholder = weightPlaceholder
        self.onLog = onLog
        _repsText = State(initialValue: programSet.targetReps.map(String.init) ?? "")
        _rirText = State(initialValue: programSet.targetRir.map(String.init) ?? "")
    }

    private var targetText: String {
        let repPart: String
        if programSet.setType == .amrap {
            if let reps = programSet.targetReps {
                repPart = "\(reps)+ AMRAP"
            } else {
                repPart = "AMRAP"
            }
        } else if let reps = programSet.targetReps {
            repPart = "\(reps) reps"
        } else {
            let notesLower = (programSet.notes ?? "").lowercased()
            if notesLower.contains("sec") || notesLower.contains("min") || notesLower.contains("hold") {
                repPart = "Timed"
            } else {
                repPart = "—"
            }
        }
        var parts = [repPart]
        if let pct = programSet.targetPct1rm, pct > 0 {
            parts.append("@ \(WorkoutLogic.formatPct1RM(pct)) 1RM")
        }
        if let rir = programSet.targetRir {
            parts.append("• RIR \(rir)")
        }
        return parts.joined(separator: " ")
    }

    private var labelColor: Color {
        switch programSet.setType {
        case .warmup: return theme.secondaryText
        case .working: return theme.primaryText
        case .amrap: return theme.warning
        case .dropset: return theme.accent
        case .failure: return theme.success
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(label)
                    .font(.caption.weight(.bold).monospaced())
                    .foregroundStyle(labelColor)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(labelColor.opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 4))

                Text("Target: \(targetText)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(theme.secondaryText)

                Spacer()
            }

            if let notes = programSet.notes, !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(notes)
                    .font(.caption2)
                    .foregroundStyle(theme.secondaryText.opacity(0.85))
            }

            HStack(spacing: 8) {
                numericField(title: "Weight", placeholder: weightPlaceholder, text: $weightText, keyboard: .decimalPad)
                numericField(title: "Reps", placeholder: "reps", text: $repsText, keyboard: .numberPad)
                numericField(title: "RIR", placeholder: "opt", text: $rirText, keyboard: .numberPad)

                Button {
                    submit()
                } label: {
                    Text(theme.usesUppercaseHeaders ? "LOG" : "Log")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(theme.accentText)
                        .frame(minWidth: 56, minHeight: 38)
                        .background(theme.accent)
                        .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 2)))
                }
                .padding(.top, 14)
            }

            if let validationError {
                Text(validationError)
                    .font(.caption2)
                    .foregroundStyle(theme.warning)
            }
        }
        .padding(10)
        .background(theme.background.opacity(0.45))
        .overlay(
            RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 2))
                .stroke(theme.surfaceBorder.opacity(0.65), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 2)))
    }

    private func numericField(
        title: String,
        placeholder: String,
        text: Binding<String>,
        keyboard: UIKeyboardType
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(theme.secondaryText)
            TextField(placeholder, text: text)
                .keyboardType(keyboard)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(theme.primaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 6)
                .frame(height: 38)
                .background(theme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 2))
                        .stroke(theme.surfaceBorder, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 2)))
        }
        .frame(maxWidth: .infinity)
    }

    private func submit() {
        let cleanedWeight = weightText.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard let weight = Double(cleanedWeight), weight > 0 else {
            validationError = "Enter a valid weight (lb)."
            return
        }
        let cleanedReps = repsText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let reps = Int(cleanedReps), reps > 0 else {
            validationError = "Enter reps (1 or more)."
            return
        }
        let cleanedRir = rirText.trimmingCharacters(in: .whitespacesAndNewlines)
        let rir: Int?
        if cleanedRir.isEmpty {
            rir = nil
        } else if let parsed = Int(cleanedRir), parsed >= 0 {
            rir = parsed
        } else {
            validationError = "RIR must be 0 or greater."
            return
        }

        validationError = nil
        onLog(weight, reps, rir)
    }
}

private struct AddAdHocSetFormView: View {
    @Environment(\.appTheme) private var theme

    let weightPlaceholder: String
    let onAdd: (SetType, Double, Int, Int?) -> Void
    let onCancel: () -> Void

    @State private var setType: SetType = .working
    @State private var weightText: String = ""
    @State private var repsText: String = ""
    @State private var rirText: String = ""
    @State private var validationError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(theme.usesUppercaseHeaders ? "NEW AD-HOC SET" : "New Ad-Hoc Set")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(theme.accent)
                Spacer()
                Button("Cancel", action: onCancel)
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)
            }

            Picker("Set Type", selection: $setType) {
                ForEach(SetType.allCases) { type in
                    Text(type.rawValue.capitalized).tag(type)
                }
            }
            .pickerStyle(.segmented)

            HStack(spacing: 8) {
                field("Weight", placeholder: weightPlaceholder, text: $weightText, keyboard: .decimalPad)
                field("Reps", placeholder: "reps", text: $repsText, keyboard: .numberPad)
                field("RIR", placeholder: "opt", text: $rirText, keyboard: .numberPad)

                Button(action: submit) {
                    Text(theme.usesUppercaseHeaders ? "ADD" : "Add")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(theme.accentText)
                        .frame(minWidth: 54, minHeight: 38)
                        .background(theme.accent)
                        .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 2)))
                }
                .padding(.top, 14)
            }

            if let validationError {
                Text(validationError)
                    .font(.caption2)
                    .foregroundStyle(theme.warning)
            }
        }
        .padding(10)
        .background(theme.background.opacity(0.5))
        .overlay(
            RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 2))
                .stroke(theme.accent.opacity(0.45), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 2)))
    }

    private func field(_ title: String, placeholder: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(theme.secondaryText)
            TextField(placeholder, text: text)
                .keyboardType(keyboard)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(theme.primaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 6)
                .frame(height: 38)
                .background(theme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 2))
                        .stroke(theme.surfaceBorder, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 2)))
        }
        .frame(maxWidth: .infinity)
    }

    private func submit() {
        let cleanedWeight = weightText.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard let weight = Double(cleanedWeight), weight > 0 else {
            validationError = "Enter a valid weight (lb)."
            return
        }
        let cleanedReps = repsText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let reps = Int(cleanedReps), reps > 0 else {
            validationError = "Enter reps (1 or more)."
            return
        }
        let cleanedRir = rirText.trimmingCharacters(in: .whitespacesAndNewlines)
        let rir: Int?
        if cleanedRir.isEmpty {
            rir = nil
        } else if let parsed = Int(cleanedRir), parsed >= 0 {
            rir = parsed
        } else {
            validationError = "RIR must be 0 or greater."
            return
        }

        validationError = nil
        onAdd(setType, weight, reps, rir)
    }
}
