import SwiftUI

struct WorkoutSummaryData: Identifiable {
    let id = UUID()
    let programName: String
    let dayLabel: String
    let durationSeconds: Int
    let totalSets: Int
    let totalVolumeLb: Double
    let prHighlights: [(exerciseName: String, weightLb: Double, reps: Int)]
    let avgRestSeconds: Int?
    let notes: String?
}

struct WorkoutSummaryView: View {
    @Environment(\.appTheme) private var theme
    let summary: WorkoutSummaryData
    let onDone: () -> Void

    private static let numberFormatter: NumberFormatter = {
        let nf = NumberFormatter()
        nf.numberStyle = .decimal
        nf.maximumFractionDigits = 0
        return nf
    }()

    private var formattedVolume: String {
        let rounded = summary.totalVolumeLb.rounded()
        return "\(Self.numberFormatter.string(from: NSNumber(value: rounded)) ?? "\(Int(rounded))") lb"
    }

    private var formattedAvgRest: String {
        guard let avg = summary.avgRestSeconds, avg > 0 else { return "--" }
        return WorkoutLogic.formatDuration(seconds: avg)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 20) {
                        VStack(spacing: 10) {
                            Image(systemName: summary.prHighlights.isEmpty ? "checkmark.seal.fill" : "trophy.fill")
                                .font(.system(size: 54))
                                .foregroundStyle(summary.prHighlights.isEmpty ? theme.accent : theme.success)
                                .padding(.top, 12)

                            Text(theme.usesUppercaseHeaders ? "SESSION COMPLETE" : "Session Complete")
                                .font(.system(.title, design: theme.headerDesign).bold())
                                .foregroundStyle(theme.primaryText)

                            Text("\(summary.programName) • \(summary.dayLabel)")
                                .font(.subheadline)
                                .foregroundStyle(theme.secondaryText)
                                .multilineTextAlignment(.center)
                        }

                        LazyVGrid(
                            columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                            spacing: 12
                        ) {
                            metricCard(
                                title: "Duration",
                                value: WorkoutLogic.formatDuration(seconds: summary.durationSeconds),
                                icon: "clock.fill",
                                accent: theme.accent
                            )
                            metricCard(
                                title: "Total Sets",
                                value: "\(summary.totalSets)",
                                icon: "number.square.fill",
                                accent: theme.primaryText
                            )
                            metricCard(
                                title: "Total Volume",
                                value: formattedVolume,
                                icon: "scalemass.fill",
                                accent: theme.primaryText
                            )
                            metricCard(
                                title: "PRs Hit",
                                value: "\(summary.prHighlights.count)",
                                icon: "trophy.fill",
                                accent: summary.prHighlights.isEmpty ? theme.secondaryText : theme.success
                            )
                        }

                        HStack {
                            Label("Average Rest Between Sets", systemImage: "timer")
                                .font(.subheadline)
                                .foregroundStyle(theme.secondaryText)
                            Spacer()
                            Text(formattedAvgRest)
                                .font(.subheadline.bold().monospacedDigit())
                                .foregroundStyle(theme.primaryText)
                        }
                        .padding()
                        .background(theme.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                                .stroke(theme.surfaceBorder, lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))

                        if !summary.prHighlights.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(theme.usesUppercaseHeaders ? "PERSONAL RECORDS" : "Personal Records")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(theme.success)

                                ForEach(Array(summary.prHighlights.enumerated()), id: \.offset) { index, pr in
                                    HStack {
                                        Image(systemName: "trophy.fill")
                                            .font(.caption)
                                            .foregroundStyle(theme.success)
                                        Text(pr.exerciseName)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(theme.primaryText)
                                        Spacer()
                                        Text("\(WorkoutLogic.formatWeight(pr.weightLb)) × \(pr.reps)")
                                            .font(.subheadline.bold().monospacedDigit())
                                            .foregroundStyle(theme.success)
                                    }
                                    if index < summary.prHighlights.count - 1 {
                                        Divider().overlay(theme.surfaceBorder)
                                    }
                                }
                            }
                            .padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(theme.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                                    .stroke(theme.success.opacity(0.45), lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
                        }

                        if let notes = summary.notes, !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(theme.usesUppercaseHeaders ? "NOTES" : "Notes")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(theme.secondaryText)
                                Text(notes)
                                    .font(.subheadline)
                                    .foregroundStyle(theme.primaryText)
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

                        Button(action: onDone) {
                            Text(theme.usesUppercaseHeaders ? "DONE" : "Done")
                                .font(.system(.headline, design: theme.headerDesign).bold())
                                .foregroundStyle(theme.accentText)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(theme.accent)
                                .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
                        }
                        .padding(.top, 8)
                    }
                    .padding()
                }
            }
            .interactiveDismissDisabled()
            .toolbarColorScheme(theme.colorScheme, for: .navigationBar)
        }
    }

    private func metricCard(title: String, value: String, icon: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .font(.caption)
                    .foregroundStyle(accent)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)
            }
            Text(value)
                .font(.system(.title3, design: theme.headerDesign).bold().monospacedDigit())
                .foregroundStyle(accent == theme.secondaryText ? theme.primaryText : accent)
                .minimumScaleFactor(0.75)
                .lineLimit(1)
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
}
