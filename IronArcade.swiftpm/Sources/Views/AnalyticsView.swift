import SwiftUI
import SwiftData
import Charts

private enum AnalyticsTrendMetric: String, CaseIterable, Identifiable {
    case load = "Load Trend"
    case volume = "Est. Volume"

    var id: String { rawValue }
}

private enum AnalyticsDataScope: String, CaseIterable, Identifiable {
    case thisProgram = "This Program"
    case allPrograms = "All Programs"

    var id: String { rawValue }
}

private struct LoadTrendPoint: Identifiable {
    let id: Int // session externalID
    let date: Date
    let weightLb: Double
    let reps: Int
    let setType: SetType
    let hadPR: Bool
}

private struct VolumeTrendPoint: Identifiable {
    let id: Int // session externalID
    let date: Date
    let volumeLb: Double
    let workingSetCount: Int
}

private struct RestIntervalPoint: Identifiable {
    let id: Int // session externalID
    let date: Date
    let axisLabel: String
    let avgRestSeconds: Double
    let sampleCount: Int

    var avgRestMinutes: Double {
        avgRestSeconds / 60.0
    }
}

private struct PRHistoryRow: Identifiable {
    let id: Int // loggedSet externalID
    let date: Date
    let weightLb: Double
    let reps: Int
    let setType: SetType
    let rir: Int?
}

struct AnalyticsView: View {
    @Environment(\.appTheme) private var theme
    @Query(sort: \Program.name) private var programs: [Program]
    @Query(sort: \WorkoutSession.startedAt, order: .reverse) private var sessions: [WorkoutSession]
    @Query(sort: \LoggedSet.loggedAt) private var allLoggedSets: [LoggedSet]

    /// `nil` means "All Logged Exercises".
    @State private var selectedProgramID: Int?
    @State private var didInitializeSelection = false
    @State private var selectedExerciseID: Int?
    @State private var dataScope: AnalyticsDataScope = .thisProgram
    @State private var trendMetric: AnalyticsTrendMetric = .load

    @State private var selectedLoadDate: Date?
    @State private var selectedVolumeDate: Date?
    @State private var selectedRestLabel: String?

    private static let allLoggedTag = -1

    private var availableExercises: [Exercise] {
        var unique: [Int: Exercise] = [:]
        if let programID = selectedProgramID,
           let program = programs.first(where: { $0.externalID == programID }) {
            for day in program.days {
                for ps in day.sets {
                    if let ex = ps.exercise {
                        unique[ex.externalID] = ex
                    }
                }
            }
        } else {
            for set in allLoggedSets {
                if let ex = set.exercise {
                    unique[ex.externalID] = ex
                }
            }
        }
        return unique.values.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private var selectedExercise: Exercise? {
        guard let id = selectedExerciseID else { return nil }
        return availableExercises.first(where: { $0.externalID == id })
    }

    private var isScopedToSpecificProgram: Bool {
        dataScope == .thisProgram && selectedProgramID != nil
    }

    private var lifetimeSetsForSelectedExercise: [LoggedSet] {
        guard let exID = selectedExerciseID else { return [] }
        return allLoggedSets.filter { set in
            set.exercise?.externalID == exID && set.session != nil
        }
    }

    private var setsForSelectedExercise: [LoggedSet] {
        guard isScopedToSpecificProgram, let programID = selectedProgramID else {
            return lifetimeSetsForSelectedExercise
        }
        return lifetimeSetsForSelectedExercise.filter { set in
            set.session?.programDay?.program?.externalID == programID
        }
    }

    /// Groups sets by session ID, excluding empty sessions.
    private var groupedBySession: [(session: WorkoutSession, sets: [LoggedSet])] {
        var map: [Int: (WorkoutSession, [LoggedSet])] = [:]
        for set in setsForSelectedExercise {
            guard let session = set.session else { continue }
            if var existing = map[session.externalID] {
                existing.1.append(set)
                map[session.externalID] = existing
            } else {
                map[session.externalID] = (session, [set])
            }
        }
        return map.values
            .filter { !$0.1.isEmpty }
            .sorted { lhs, rhs in
                if lhs.0.startedAt != rhs.0.startedAt {
                    return lhs.0.startedAt < rhs.0.startedAt
                }
                return lhs.0.externalID < rhs.0.externalID
            }
    }

    /// Load Trend: picks the actual single best eligible set (`working`, `amrap`, `failure`)
    /// per session using `WorkoutLogic.bestSet` — fixing the old Python independent max bug.
    private var loadTrendPoints: [LoadTrendPoint] {
        groupedBySession.compactMap { entry in
            let eligible = entry.sets.filter { $0.setType.countsTowardPR }
            let snapshots = eligible.map {
                SetPerformanceSnapshot(weightLb: $0.weightLb, reps: $0.reps, setType: $0.setType)
            }
            guard let best = WorkoutLogic.bestSet(from: snapshots) else { return nil }
            let hadPR = eligible.contains(where: { $0.isPR })
            return LoadTrendPoint(
                id: entry.session.externalID,
                date: entry.session.startedAt,
                weightLb: best.weightLb,
                reps: best.reps,
                setType: best.setType,
                hadPR: hadPR
            )
        }
    }

    /// Estimated Volume Trend: sum of `weightLb * reps` for non-warmup sets per session.
    private var volumeTrendPoints: [VolumeTrendPoint] {
        groupedBySession.compactMap { entry in
            let nonWarmups = entry.sets.filter { $0.setType != .warmup }
            guard !nonWarmups.isEmpty else { return nil }
            let totalVolume = nonWarmups.reduce(0.0) { $0 + ($1.weightLb * Double($1.reps)) }
            return VolumeTrendPoint(
                id: entry.session.externalID,
                date: entry.session.startedAt,
                volumeLb: totalVolume,
                workingSetCount: nonWarmups.count
            )
        }
    }

    /// Average Rest Per Session in minutes, excluding nil/0 restSecs and empty sessions.
    private var restIntervalPoints: [RestIntervalPoint] {
        let dayFormatter = DateFormatter()
        dayFormatter.dateFormat = "MMM d"

        var baseCounts: [String: Int] = [:]
        var rows: [(session: WorkoutSession, baseLabel: String, avgSecs: Double, count: Int)] = []

        for entry in groupedBySession {
            let validRests = entry.sets.compactMap { set -> Int? in
                guard let rest = set.restSecs, rest > 0 else { return nil }
                return rest
            }
            guard !validRests.isEmpty else { continue }
            let avg = Double(validRests.reduce(0, +)) / Double(validRests.count)
            let label = dayFormatter.string(from: entry.session.startedAt)
            baseCounts[label, default: 0] += 1
            rows.append((entry.session, label, avg, validRests.count))
        }

        var seenCounts: [String: Int] = [:]
        return rows.map { row in
            let label: String
            if (baseCounts[row.baseLabel] ?? 0) > 1 {
                let idx = (seenCounts[row.baseLabel] ?? 0) + 1
                seenCounts[row.baseLabel] = idx
                label = "\(row.baseLabel) #\(idx)"
            } else {
                label = row.baseLabel
            }
            return RestIntervalPoint(
                id: row.session.externalID,
                date: row.session.startedAt,
                axisLabel: label,
                avgRestSeconds: row.avgSecs,
                sampleCount: row.count
            )
        }
    }

    private var prHistoryRows: [PRHistoryRow] {
        setsForSelectedExercise
            .filter(\.isPR)
            .sorted { lhs, rhs in
                if lhs.loggedAt != rhs.loggedAt {
                    return lhs.loggedAt > rhs.loggedAt
                }
                return lhs.externalID > rhs.externalID
            }
            .map { set in
                PRHistoryRow(
                    id: set.externalID,
                    date: set.session?.startedAt ?? set.loggedAt,
                    weightLb: set.weightLb,
                    reps: set.reps,
                    setType: set.setType,
                    rir: set.rir
                )
            }
    }

    private var allTimeBestSet: SetPerformanceSnapshot? {
        let eligible = setsForSelectedExercise
            .filter { $0.setType.countsTowardPR }
            .map { SetPerformanceSnapshot(weightLb: $0.weightLb, reps: $0.reps, setType: $0.setType) }
        return WorkoutLogic.bestSet(from: eligible)
    }

    private var selectedLoadPoint: LoadTrendPoint? {
        guard let target = selectedLoadDate, !loadTrendPoints.isEmpty else { return nil }
        return loadTrendPoints.min {
            abs($0.date.timeIntervalSince(target)) < abs($1.date.timeIntervalSince(target))
        }
    }

    private var selectedVolumePoint: VolumeTrendPoint? {
        guard let target = selectedVolumeDate, !volumeTrendPoints.isEmpty else { return nil }
        return volumeTrendPoints.min {
            abs($0.date.timeIntervalSince(target)) < abs($1.date.timeIntervalSince(target))
        }
    }

    private var selectedRestPoint: RestIntervalPoint? {
        guard let label = selectedRestLabel else { return nil }
        return restIntervalPoints.first(where: { $0.axisLabel == label })
    }

    private var programPickerBinding: Binding<Int> {
        Binding(
            get: { selectedProgramID ?? Self.allLoggedTag },
            set: { newValue in
                selectedProgramID = (newValue == Self.allLoggedTag) ? nil : newValue
                reconcileExerciseSelection()
                clearChartSelections()
            }
        )
    }

    var body: some View {
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()

                if programs.isEmpty && allLoggedSets.isEmpty {
                    ContentUnavailableView(
                        "No Workout Data Yet",
                        systemImage: "chart.xyaxis.line",
                        description: Text("Import a program or log a session to see load trends, volume, rest intervals, and PR history.")
                    )
                    .foregroundStyle(theme.primaryText, theme.secondaryText)
                } else {
                    ScrollView {
                        VStack(spacing: 16) {
                            selectorCard

                            if selectedExercise == nil {
                                emptyCard(
                                    icon: "dumbbell",
                                    title: "No Exercises Available",
                                    message: selectedProgramID == nil
                                        ? "Log at least one set to inspect exercise trends."
                                        : "This program has no planned exercises yet."
                                )
                            } else if isScopedToSpecificProgram && setsForSelectedExercise.isEmpty {
                                if !lifetimeSetsForSelectedExercise.isEmpty {
                                    VStack(spacing: 12) {
                                        emptyCard(
                                            icon: "calendar.badge.clock",
                                            title: "No Sets for This Program",
                                            message: "No sets logged for this program yet — switch to All Programs to view your lifetime history."
                                        )
                                        Button {
                                            dataScope = .allPrograms
                                        } label: {
                                            Label("View All Programs", systemImage: "chart.xyaxis.line")
                                                .font(.subheadline.bold())
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .tint(theme.accent)
                                    }
                                } else {
                                    emptyCard(
                                        icon: "chart.line.uptrend.xyaxis",
                                        title: "No Logged Sets Yet",
                                        message: "Log at least one set for this exercise to see trends, rest intervals, and PR history."
                                    )
                                }
                            } else {
                                summaryStatsRow
                                trendChartCard
                                restChartCard
                                prHistoryCard
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                    .scrollIndicators(.hidden)
                }
            }
            .navigationTitle("Analytics")
            .onAppear {
                initializeIfNeeded()
                reconcileSelections()
            }
            .onChange(of: programs.map(\.externalID)) { _, _ in
                reconcileSelections()
            }
            .onChange(of: selectedExerciseID) { _, _ in
                clearChartSelections()
            }
            .onChange(of: dataScope) { _, _ in
                clearChartSelections()
            }
        }
    }

    // MARK: - Selectors

    private var selectorCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                sectionLabel("Program")
                Picker("Program", selection: programPickerBinding) {
                    Text("All Logged Exercises").tag(Self.allLoggedTag)
                    ForEach(programs) { program in
                        Text(program.name).tag(program.externalID)
                    }
                }
                .pickerStyle(.menu)
                .tint(theme.primaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(theme.background)
                .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 2)))
                .overlay(
                    RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 2))
                        .stroke(theme.surfaceBorder, lineWidth: 1)
                )
            }

            if !availableExercises.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    sectionLabel("Exercise")
                    Picker("Exercise", selection: Binding(
                        get: { selectedExerciseID ?? availableExercises.first?.externalID ?? 0 },
                        set: { selectedExerciseID = $0 }
                    )) {
                        ForEach(availableExercises) { ex in
                            Text(ex.name).tag(ex.externalID)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(theme.primaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(theme.background)
                    .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 2)))
                    .overlay(
                        RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 2))
                            .stroke(theme.surfaceBorder, lineWidth: 1)
                    )
                }

                if let ex = selectedExercise {
                    HStack(spacing: 8) {
                        metadataPill(ex.primaryMuscle)
                        metadataPill(ex.equipment)
                        metadataPill(ex.movementPattern)
                    }
                }

                if selectedProgramID != nil {
                    VStack(alignment: .leading, spacing: 6) {
                        sectionLabel("Data Scope")
                        Picker("Data Scope", selection: $dataScope) {
                            ForEach(AnalyticsDataScope.allCases) { scope in
                                Text(scope.rawValue).tag(scope)
                            }
                        }
                        .pickerStyle(.segmented)

                        if dataScope == .allPrograms {
                            Text("Showing lifetime history across all programs.")
                                .font(.caption2)
                                .foregroundStyle(theme.secondaryText)
                        }
                    }
                    .padding(.top, 2)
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

    // MARK: - Summary KPIs

    private var summaryStatsRow: some View {
        let isLifetime = !isScopedToSpecificProgram
        return HStack(spacing: 10) {
            statTile(
                title: isLifetime ? "All-Time Max" : "Program Max",
                value: allTimeBestSet.map { "\(formatNumber($0.weightLb)) × \($0.reps)" } ?? "—",
                unit: allTimeBestSet != nil ? "lb" : nil,
                highlight: false
            )
            statTile(
                title: "Working Sessions",
                value: "\(loadTrendPoints.count)",
                unit: nil,
                highlight: false
            )
            statTile(
                title: isLifetime ? "All-Time PRs" : "Program PRs",
                value: "\(prHistoryRows.count)",
                unit: nil,
                highlight: !prHistoryRows.isEmpty
            )
        }
    }

    private func statTile(title: String, value: String, unit: String?, highlight: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            sectionLabel(title)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(.headline, design: theme.headerDesign).bold().monospacedDigit())
                    .foregroundStyle(highlight ? theme.success : theme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let unit {
                    Text(unit)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(theme.secondaryText)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                .stroke(highlight ? theme.success.opacity(0.5) : theme.surfaceBorder, lineWidth: 1)
        )
    }

    // MARK: - Load / Volume Trend Chart

    private var trendChartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                sectionTitle(trendMetric == .load ? "Top Set Load Trend" : "Estimated Volume Trend")
                Spacer()
            }

            Picker("Metric", selection: $trendMetric) {
                ForEach(AnalyticsTrendMetric.allCases) { metric in
                    Text(metric.rawValue).tag(metric)
                }
            }
            .pickerStyle(.segmented)

            switch trendMetric {
            case .load:
                loadTrendContent
            case .volume:
                volumeTrendContent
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

    @ViewBuilder
    private var loadTrendContent: some View {
        if loadTrendPoints.isEmpty {
            inlineEmptyState(
                icon: "chart.line.uptrend.xyaxis",
                message: "No working, AMRAP, or failure sets logged yet for this exercise."
            )
        } else {
            if let point = selectedLoadPoint {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(point.date, format: .dateTime.month(.abbreviated).day().year())
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(theme.secondaryText)
                        HStack(spacing: 6) {
                            Text("\(WorkoutLogic.formatWeight(point.weightLb)) × \(point.reps)")
                                .font(.subheadline.bold().monospacedDigit())
                                .foregroundStyle(theme.primaryText)
                            setTypeBadge(point.setType)
                            if point.hadPR {
                                prMiniBadge
                            }
                        }
                    }
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(theme.background)
                .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 2)))
            } else {
                Text("Tap or drag across the chart to inspect a session's top set.")
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)
            }

            let yDomain = loadYDomain
            Chart(loadTrendPoints) { point in
                AreaMark(
                    x: .value("Date", point.date),
                    yStart: .value("Min", yDomain.lowerBound),
                    yEnd: .value("Top Set", point.weightLb)
                )
                .foregroundStyle(
                    LinearGradient(
                        colors: [theme.accent.opacity(0.28), theme.accent.opacity(0.02)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .interpolationMethod(.catmullRom)

                LineMark(
                    x: .value("Date", point.date),
                    y: .value("Top Set (lb)", point.weightLb)
                )
                .foregroundStyle(theme.accent)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                .interpolationMethod(.catmullRom)

                PointMark(
                    x: .value("Date", point.date),
                    y: .value("Top Set (lb)", point.weightLb)
                )
                .foregroundStyle(point.hadPR ? theme.success : theme.accent)
                .symbolSize(selectedLoadPoint?.id == point.id ? 95 : 48)

                if let active = selectedLoadPoint, active.id == point.id {
                    RuleMark(x: .value("Selected", active.date))
                        .foregroundStyle(theme.secondaryText.opacity(0.5))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
            }
            .chartYScale(domain: yDomain)
            .chartXSelection(value: $selectedLoadDate)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine().foregroundStyle(theme.surfaceBorder.opacity(0.45))
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(theme.secondaryText)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine().foregroundStyle(theme.surfaceBorder.opacity(0.45))
                    AxisValueLabel {
                        if let weight = value.as(Double.self) {
                            Text(formatNumber(weight))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(theme.secondaryText)
                        }
                    }
                }
            }
            .frame(height: 220)

            HStack(spacing: 12) {
                legendDot(color: theme.accent, label: "Top Set (lb)")
                legendDot(color: theme.success, label: "PR Session")
                Spacer()
                Text("Best single set")
                    .font(.caption2)
                    .foregroundStyle(theme.secondaryText)
            }
        }
    }

    @ViewBuilder
    private var volumeTrendContent: some View {
        if volumeTrendPoints.isEmpty {
            inlineEmptyState(
                icon: "chart.bar.xaxis",
                message: "No non-warmup sets logged yet for this exercise."
            )
        } else {
            if let point = selectedVolumePoint {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(point.date, format: .dateTime.month(.abbreviated).day().year())
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(theme.secondaryText)
                        Text("\(formatVolume(point.volumeLb)) lb total • \(point.workingSetCount) set\(point.workingSetCount == 1 ? "" : "s")")
                            .font(.subheadline.bold().monospacedDigit())
                            .foregroundStyle(theme.primaryText)
                    }
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(theme.background)
                .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 2)))
            } else {
                Text("Total weight × reps across non-warmup sets per session.")
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)
            }

            Chart(volumeTrendPoints) { point in
                AreaMark(
                    x: .value("Date", point.date),
                    y: .value("Volume (lb)", point.volumeLb)
                )
                .foregroundStyle(
                    LinearGradient(
                        colors: [theme.accent.opacity(0.26), theme.accent.opacity(0.02)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                LineMark(
                    x: .value("Date", point.date),
                    y: .value("Volume (lb)", point.volumeLb)
                )
                .foregroundStyle(theme.accent)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))

                PointMark(
                    x: .value("Date", point.date),
                    y: .value("Volume (lb)", point.volumeLb)
                )
                .foregroundStyle(theme.accent)
                .symbolSize(selectedVolumePoint?.id == point.id ? 95 : 44)

                if let active = selectedVolumePoint, active.id == point.id {
                    RuleMark(x: .value("Selected", active.date))
                        .foregroundStyle(theme.secondaryText.opacity(0.5))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
            }
            .chartXSelection(value: $selectedVolumeDate)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine().foregroundStyle(theme.surfaceBorder.opacity(0.45))
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(theme.secondaryText)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine().foregroundStyle(theme.surfaceBorder.opacity(0.45))
                    AxisValueLabel {
                        if let vol = value.as(Double.self) {
                            Text(formatCompactVolume(vol))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(theme.secondaryText)
                        }
                    }
                }
            }
            .frame(height: 220)
        }
    }

    // MARK: - Avg Rest Per Session Bar Chart

    private var restChartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                sectionTitle("Avg Rest Per Session")
                Spacer()
                Text("mins")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(theme.secondaryText)
            }

            if restIntervalPoints.isEmpty {
                inlineEmptyState(
                    icon: "timer",
                    message: "No rest intervals recorded yet for this exercise."
                )
            } else {
                if let point = selectedRestPoint {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(point.date, format: .dateTime.month(.abbreviated).day().year())
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(theme.secondaryText)
                            Text("\(String(format: "%.2f", point.avgRestMinutes)) min (\(WorkoutLogic.formatDuration(seconds: Int(point.avgRestSeconds.rounded())))) • \(point.sampleCount) rest sample\(point.sampleCount == 1 ? "" : "s")")
                                .font(.subheadline.bold().monospacedDigit())
                                .foregroundStyle(theme.primaryText)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(theme.background)
                    .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cardCornerRadius - 2)))
                }

                let visibleLabels = thinnedRestLabels
                Chart(restIntervalPoints) { point in
                    BarMark(
                        x: .value("Session", point.axisLabel),
                        y: .value("Avg Rest (min)", point.avgRestMinutes)
                    )
                    .foregroundStyle(
                        selectedRestPoint == nil || selectedRestPoint?.id == point.id
                            ? theme.accent
                            : theme.accent.opacity(0.4)
                    )
                    .cornerRadius(3)
                }
                .chartXSelection(value: $selectedRestLabel)
                .chartXAxis {
                    AxisMarks(values: visibleLabels) { value in
                        AxisValueLabel {
                            if let label = value.as(String.self) {
                                Text(label)
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(theme.secondaryText)
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { value in
                        AxisGridLine().foregroundStyle(theme.surfaceBorder.opacity(0.45))
                        AxisValueLabel {
                            if let mins = value.as(Double.self) {
                                Text(String(format: "%.1f", mins))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(theme.secondaryText)
                            }
                        }
                    }
                }
                .frame(height: 190)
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

    // MARK: - PR History List

    private var prHistoryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                sectionTitle("PR History")
                Spacer()
                if !prHistoryRows.isEmpty {
                    Text("\(prHistoryRows.count)")
                        .font(.caption.bold().monospacedDigit())
                        .foregroundStyle(theme.success)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(theme.success.opacity(0.15))
                        .clipShape(Capsule())
                }
            }

            if prHistoryRows.isEmpty {
                inlineEmptyState(
                    icon: "trophy",
                    message: "No PRs recorded for this exercise yet. Your first working set establishes your baseline."
                )
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(prHistoryRows.enumerated()), id: \.element.id) { index, row in
                        HStack(spacing: 12) {
                            Image(systemName: "trophy.fill")
                                .font(.subheadline)
                                .foregroundStyle(theme.success)
                                .frame(width: 24)

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text("\(WorkoutLogic.formatWeight(row.weightLb)) × \(row.reps)")
                                        .font(.subheadline.bold().monospacedDigit())
                                        .foregroundStyle(theme.primaryText)
                                    setTypeBadge(row.setType)
                                }
                                Text(row.date, format: .dateTime.month(.abbreviated).day().year())
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(theme.secondaryText)
                            }

                            Spacer()

                            if let rir = row.rir {
                                Text("RIR \(rir)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(theme.secondaryText)
                            }
                        }
                        .padding(.vertical, 10)

                        if index < prHistoryRows.count - 1 {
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

    // MARK: - Helpers

    private var loadYDomain: ClosedRange<Double> {
        let weights = loadTrendPoints.map(\.weightLb)
        guard let minW = weights.min(), let maxW = weights.max() else {
            return 0...100
        }
        let span = maxW - minW
        let pad = span < 1 ? max(10, maxW * 0.1) : span * 0.18
        let lower = max(0, (minW - pad).rounded(.down))
        let upper = max(lower + 10, (maxW + pad).rounded(.up))
        return lower...upper
    }

    private var thinnedRestLabels: [String] {
        let labels = restIntervalPoints.map(\.axisLabel)
        let maxLabels = 5
        guard labels.count > maxLabels else { return labels }
        let stride = max(1, Int(ceil(Double(labels.count - 1) / Double(maxLabels - 1))))
        var result: [String] = []
        for idx in Swift.stride(from: 0, to: labels.count, by: stride) {
            result.append(labels[idx])
        }
        if let last = labels.last, result.last != last {
            result.append(last)
        }
        return result
    }

    private func mostRecentlyLoggedProgramID() -> Int? {
        let validIDs = Set(programs.map(\.externalID))
        return sessions.first(where: { session in
            guard !session.loggedSets.isEmpty,
                  let pid = session.programDay?.program?.externalID else {
                return false
            }
            return validIDs.contains(pid)
        })?.programDay?.program?.externalID
    }

    private func initializeIfNeeded() {
        guard !didInitializeSelection else { return }
        didInitializeSelection = true

        selectedProgramID = mostRecentlyLoggedProgramID() ?? programs.first?.externalID
        reconcileExerciseSelection()
    }

    private func reconcileSelections() {
        if let pid = selectedProgramID, !programs.contains(where: { $0.externalID == pid }) {
            selectedProgramID = mostRecentlyLoggedProgramID() ?? programs.first?.externalID
        }
        reconcileExerciseSelection()
    }

    private func reconcileExerciseSelection() {
        let options = availableExercises
        if let current = selectedExerciseID, options.contains(where: { $0.externalID == current }) {
            return
        }
        selectedExerciseID = options.first?.externalID
    }

    private func clearChartSelections() {
        selectedLoadDate = nil
        selectedVolumeDate = nil
        selectedRestLabel = nil
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(theme.usesUppercaseHeaders ? text.uppercased() : text)
            .font(.system(.subheadline, design: theme.headerDesign).bold())
            .foregroundStyle(theme.primaryText)
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(theme.usesUppercaseHeaders ? text.uppercased() : text)
            .font(.system(.caption2, design: theme.headerDesign).weight(.semibold))
            .foregroundStyle(theme.secondaryText)
    }

    private func metadataPill(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .foregroundStyle(theme.secondaryText)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(theme.background)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(theme.surfaceBorder, lineWidth: 1))
    }

    private func setTypeBadge(_ type: SetType) -> some View {
        Text(type.rawValue.uppercased())
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(type == .amrap || type == .failure ? theme.accent : theme.secondaryText)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background((type == .amrap || type == .failure ? theme.accent : theme.secondaryText).opacity(0.14))
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private var prMiniBadge: some View {
        Label("PR", systemImage: "trophy.fill")
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(theme.success)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(theme.success.opacity(0.16))
            .clipShape(Capsule())
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(label)
                .font(.caption2)
                .foregroundStyle(theme.secondaryText)
        }
    }

    private func inlineEmptyState(icon: String, message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(theme.secondaryText)
            Text(message)
                .font(.caption)
                .foregroundStyle(theme.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 14)
    }

    private func emptyCard(icon: String, title: String, message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.largeTitle)
                .foregroundStyle(theme.secondaryText)
            Text(title)
                .font(.headline)
                .foregroundStyle(theme.primaryText)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(theme.secondaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(28)
        .background(theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                .stroke(theme.surfaceBorder, lineWidth: 1)
        )
    }

    private func formatNumber(_ value: Double) -> String {
        if value.truncatingRemainder(dividingBy: 1) == 0 {
            return "\(Int(value))"
        }
        return String(format: "%.1f", value)
    }

    private func formatVolume(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        return formatter.string(from: NSNumber(value: value.rounded())) ?? "\(Int(value.rounded()))"
    }

    private func formatCompactVolume(_ value: Double) -> String {
        if value >= 1000 {
            return String(format: "%.1fk", value / 1000.0)
        }
        return "\(Int(value.rounded()))"
    }
}
