import SwiftUI

// MARK: - Header Wordmark & Level Pill

struct IronArcadeWordmarkView: View {
    @Environment(\.appTheme) private var theme

    var body: some View {
        switch theme.wordmarkStyle {
        case .arcadeBadge:
            arcadeBadge
        case .studioClean:
            Text("Iron Arcade")
                .font(.system(.title2, design: .rounded).weight(.heavy))
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        case .terminalPrompt:
            HStack(spacing: 4) {
                Text(">")
                    .foregroundStyle(theme.accent)
                Text("IRON_ARCADE")
                    .foregroundStyle(theme.primaryText)
            }
            .font(.system(.title3, design: .monospaced).bold())
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
    }

    private var arcadeBadge: some View {
        VStack(alignment: .leading, spacing: -2) {
            Text("IRON")
                .font(.system(size: 16, weight: .black, design: .rounded))
                .tracking(1.6)
                .foregroundStyle(theme.accentText)
            Text("ARCADE")
                .font(.system(size: 12, weight: .black, design: .rounded))
                .tracking(2.2)
                .foregroundStyle(theme.accentText.opacity(0.95))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: theme.badgeCornerRadius)
                .fill(theme.accent)
                .shadow(color: theme.colorScheme == .light ? theme.primaryText.opacity(0.18) : .black.opacity(0.5), radius: 0, x: 2, y: 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: theme.badgeCornerRadius)
                .stroke(theme.primaryText.opacity(theme.colorScheme == .light ? 0.25 : 0.35), lineWidth: 1.5)
        )
        .rotationEffect(.degrees(-2))
        .fixedSize(horizontal: true, vertical: true)
        .accessibilityLabel("Iron Arcade")
    }
}

struct LevelXPPillView: View {
    @Environment(\.appTheme) private var theme
    let level: Int
    let xpIntoLevel: Int
    let xpPerLevel: Int
    let progressFraction: Double

    var body: some View {
        HStack(spacing: 8) {
            Text("LV \(level)")
                .font(.system(size: 11, weight: .black, design: theme.headerDesign).monospacedDigit())
                .foregroundStyle(theme.accentText)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(theme.accent)
                .clipShape(RoundedRectangle(cornerRadius: max(4, theme.badgeCornerRadius - 4)))
                .fixedSize(horizontal: true, vertical: false)

            VStack(alignment: .trailing, spacing: 3) {
                Text("\(xpIntoLevel)/\(xpPerLevel) XP")
                    .font(.system(size: 11, weight: .bold, design: theme.headerDesign).monospacedDigit())
                    .foregroundStyle(theme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(theme.surfaceBorder.opacity(0.55))
                        Capsule()
                            .fill(theme.accent)
                            .frame(width: max(4, geo.size.width * min(1, max(0, progressFraction))))
                    }
                }
                .frame(width: 68, height: 5)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(theme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: theme.badgeCornerRadius)
                .stroke(theme.surfaceBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: theme.badgeCornerRadius))
        .fixedSize(horizontal: true, vertical: false)
    }
}

// MARK: - Weekly Training Snapshot Banner (replaces Streak)

struct WeeklySnapshotBannerView: View {
    @Environment(\.appTheme) private var theme
    let weekly: WeeklySnapshot

    private var workoutsWord: String {
        weekly.completedWorkouts == 1 ? "workout" : "workouts"
    }

    private var setsWord: String {
        weekly.nonWarmupSets == 1 ? "set" : "sets"
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "calendar")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.accent)
                .frame(width: 28, height: 28)
                .background(theme.accent.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: max(4, theme.badgeCornerRadius - 4)))

            VStack(alignment: .leading, spacing: 2) {
                Text("This week: \(weekly.completedWorkouts) \(workoutsWord) • \(weekly.nonWarmupSets) \(setsWord)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(theme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)

                if let lastLabel = weekly.lastCompletedDayLabel {
                    let prefix = weekly.lastCompletedProgramName.map { "\($0) • " } ?? ""
                    Text("Last: \(prefix)\(lastLabel) (\(weekly.lastCompletedRelativeLabel))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                } else {
                    Text("Last: No completed workouts yet")
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            if weekly.totalVolumeLb > 0 {
                Text(GamificationEngine.formatCompactVolume(weekly.totalVolumeLb))
                    .font(.caption2.weight(.bold).monospacedDigit())
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(theme.surface.opacity(0.85))
                    .overlay(
                        Capsule()
                            .stroke(theme.bannerBorder, lineWidth: 1)
                    )
                    .clipShape(Capsule())
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.bannerBackground)
        .overlay(
            RoundedRectangle(cornerRadius: theme.badgeCornerRadius)
                .stroke(theme.bannerBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: theme.badgeCornerRadius))
    }
}

// MARK: - Hero Card

struct WorkoutHeroCardView: View {
    @Environment(\.appTheme) private var theme

    let programs: [Program]
    let selectedProgram: Program
    let availableWeeks: [Int]
    let selectedWeekNum: Int
    let availableDays: [ProgramDay]
    let selectedDay: ProgramDay
    let previewItems: [ExercisePreviewItem]
    let snapshot: GamificationSnapshot
    let showGamification: Bool
    let isShowingSuggestedSelection: Bool
    let openSession: WorkoutSession?

    let onSelectProgram: (Int) -> Void
    let onSelectWeek: (Int) -> Void
    let onSelectDay: (Int) -> Void
    let onStartFresh: () -> Void
    let onResumeSession: (WorkoutSession) -> Void
    let onAbandonTapped: (WorkoutSession) -> Void
    let onPreviewTapped: () -> Void

    private var totalPlannedSets: Int {
        selectedDay.sets.count
    }

    private var maxWeek: Int {
        availableWeeks.max() ?? selectedWeekNum
    }

    private var heroBorderColor: Color {
        switch theme.wordmarkStyle {
        case .arcadeBadge:
            return theme.accent.opacity(0.65)
        case .studioClean, .terminalPrompt:
            return theme.surfaceBorder
        }
    }

    private var heroBorderWidth: CGFloat {
        theme.wordmarkStyle == .arcadeBadge ? 1.5 : 1.0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            chipRow

            dayPickerHeading

            metadataRow

            if !previewItems.isEmpty {
                exercisePreviewStrip
            }

            if isShowingSuggestedSelection {
                Label("Suggested based on your previous lifts", systemImage: "lightbulb.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(theme.secondaryText)
            }

            if let openSession {
                openSessionPanel(openSession)
            } else {
                startCTAButton
            }

            previewSecondaryButton
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                .stroke(heroBorderColor, lineWidth: heroBorderWidth)
        )
        .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
        .shadow(
            color: theme.colorScheme == .light ? Color.black.opacity(0.06) : .clear,
            radius: 10,
            x: 0,
            y: 4
        )
    }

    private var chipRow: some View {
        HStack(spacing: 10) {
            Menu {
                ForEach(programs, id: \.externalID) { program in
                    Button {
                        onSelectProgram(program.externalID)
                    } label: {
                        if program.externalID == selectedProgram.externalID {
                            Label(program.name, systemImage: "checkmark")
                        } else {
                            Text(program.name)
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(selectedProgram.name)
                        .font(.system(.caption, design: theme.headerDesign).bold())
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                }
                .foregroundStyle(theme.accentText)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(theme.accent)
                .clipShape(chipShape)
            }
            .layoutPriority(0)

            Spacer(minLength: 4)

            Menu {
                ForEach(availableWeeks, id: \.self) { week in
                    Button {
                        onSelectWeek(week)
                    } label: {
                        if week == selectedWeekNum {
                            Label("Week \(week)", systemImage: "checkmark")
                        } else {
                            Text("Week \(week)")
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text("Week \(selectedWeekNum) / \(maxWeek)")
                        .font(.system(.caption, design: theme.headerDesign).weight(.semibold).monospacedDigit())
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                }
                .foregroundStyle(theme.primaryText)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(theme.background.opacity(0.65))
                .overlay(
                    chipShape
                        .stroke(theme.surfaceBorder, lineWidth: 1)
                )
                .clipShape(chipShape)
            }
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(1)
        }
    }

    private var chipShape: AnyShape {
        if theme.ctaIsCapsule {
            return AnyShape(Capsule())
        }
        return AnyShape(RoundedRectangle(cornerRadius: theme.badgeCornerRadius))
    }

    private var dayPickerHeading: some View {
        Menu {
            ForEach(availableDays, id: \.externalID) { day in
                Button {
                    onSelectDay(day.externalID)
                } label: {
                    if day.externalID == selectedDay.externalID {
                        Label(day.label, systemImage: "checkmark")
                    } else {
                        Text(day.label)
                    }
                }
            }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(selectedDay.label)
                    .font(.system(.title2, design: theme.headerDesign).bold())
                    .foregroundStyle(theme.primaryText)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(theme.accent)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var metadataRow: some View {
        HStack(spacing: 6) {
            if showGamification {
                Image(systemName: "bolt.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(theme.accent)
                Text("+\(snapshot.estimatedSessionXP) XP • \(snapshot.difficultyLabel) Difficulty")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(theme.primaryText)
            } else {
                Image(systemName: "list.number")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(theme.accent)
                Text("\(previewItems.count) \(previewItems.count == 1 ? "exercise" : "exercises") • \(totalPlannedSets) planned sets")
                    .font(.subheadline.weight(.medium).monospacedDigit())
                    .foregroundStyle(theme.secondaryText)
            }
            Spacer(minLength: 0)
        }
    }

    private var exercisePreviewStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(previewItems) { item in
                    Button(action: onPreviewTapped) {
                        ExercisePreviewTileView(item: item)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
        .padding(.horizontal, -2)
    }

    private var startCTAButton: some View {
        Button(action: onStartFresh) {
            HStack(spacing: 8) {
                Text(theme.startCTALabel)
                Image(systemName: "arrow.right")
                    .font(.subheadline.weight(.bold))
            }
            .font(.system(.headline, design: theme.headerDesign).bold())
            .tracking(theme.usesUppercaseHeaders ? 1.0 : 0)
            .foregroundStyle(theme.accentText)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(theme.accent)
            .clipShape(ctaShape)
        }
    }

    private var previewSecondaryButton: some View {
        let exWord = previewItems.count == 1 ? "Exercise" : "Exercises"
        return Button(action: onPreviewTapped) {
            HStack(spacing: 6) {
                Image(systemName: "eye")
                    .font(.caption.weight(.bold))
                Text("Preview Workout (\(previewItems.count) \(exWord))")
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .font(.system(.subheadline, design: theme.headerDesign).bold())
            .foregroundStyle(theme.accent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(theme.surface)
            .overlay(
                ctaShape
                    .stroke(theme.accent.opacity(0.6), lineWidth: 1.25)
            )
            .clipShape(ctaShape)
        }
    }

    private func openSessionPanel(_ openSession: WorkoutSession) -> some View {
        let count = openSession.loggedSets.count
        let noun = count == 1 ? "set" : "sets"
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(theme.warning)
                Text("Open session from today • \(count) \(noun) logged")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(theme.primaryText)
                    .lineLimit(2)
            }

            HStack(spacing: 10) {
                Button {
                    onResumeSession(openSession)
                } label: {
                    Text(theme.usesUppercaseHeaders ? "RESUME" : "Resume")
                        .font(.system(.subheadline, design: theme.headerDesign).bold())
                        .foregroundStyle(theme.accentText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(theme.accent)
                        .clipShape(ctaShape)
                }

                Button(action: onStartFresh) {
                    Text(theme.usesUppercaseHeaders ? "START FRESH" : "Start Fresh")
                        .font(.system(.subheadline, design: theme.headerDesign).bold())
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(theme.surface)
                        .overlay(
                            ctaShape
                                .stroke(theme.surfaceBorder, lineWidth: 1)
                        )
                        .clipShape(ctaShape)
                }
            }

            Button(role: .destructive) {
                onAbandonTapped(openSession)
            } label: {
                Label(
                    theme.usesUppercaseHeaders ? "ABANDON SESSION" : "Abandon Session",
                    systemImage: "trash"
                )
                .font(.system(.caption, design: theme.headerDesign).weight(.semibold))
                .foregroundStyle(Color.red)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(Color.red.opacity(0.08))
                .overlay(
                    ctaShape
                        .stroke(Color.red.opacity(0.35), lineWidth: 1)
                )
                .clipShape(ctaShape)
            }
        }
        .padding(12)
        .background(theme.warning.opacity(0.1))
        .overlay(
            RoundedRectangle(cornerRadius: theme.badgeCornerRadius)
                .stroke(theme.warning.opacity(0.45), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: theme.badgeCornerRadius))
    }

    private var ctaShape: AnyShape {
        if theme.ctaIsCapsule {
            return AnyShape(Capsule())
        }
        return AnyShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
    }
}

private struct ExercisePreviewTileView: View {
    @Environment(\.appTheme) private var theme
    let item: ExercisePreviewItem

    var body: some View {
        VStack(spacing: 6) {
            Text("\(item.orderIndex). \(item.name)")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(theme.primaryText)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 30, maxHeight: 30, alignment: .top)

            Image(systemName: item.iconSystemName)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(theme.accent)
                .frame(width: 38, height: 38)
                .background(theme.accent.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: max(6, theme.badgeCornerRadius - 2)))

            Text("\(item.setCount) \(item.setCount == 1 ? "set" : "sets")")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(theme.secondaryText)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 10)
        .frame(width: 108, height: 118)
        .background(theme.background.opacity(theme.colorScheme == .light ? 0.55 : 0.72))
        .overlay(
            RoundedRectangle(cornerRadius: theme.badgeCornerRadius)
                .stroke(theme.surfaceBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: theme.badgeCornerRadius))
    }
}

// MARK: - Daily Challenge Card

struct DailyChallengeCardView: View {
    @Environment(\.appTheme) private var theme
    let challenge: DailyChallenge

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "trophy.fill")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(theme.success)
                .frame(width: 40, height: 40)
                .background(theme.success.opacity(0.16))
                .clipShape(RoundedRectangle(cornerRadius: theme.badgeCornerRadius))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(theme.challengeSectionLabel)
                        .font(.caption2.weight(.bold))
                        .tracking(theme.usesUppercaseHeaders ? 0.9 : 0)
                        .foregroundStyle(theme.accent)

                    if let bonusXP = challenge.bonusXP {
                        Text("+\(bonusXP) XP")
                            .font(.system(size: 10, weight: .bold).monospacedDigit())
                            .foregroundStyle(theme.accentText)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(theme.accent)
                            .clipShape(Capsule())
                    }
                }

                Text(challenge.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(theme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                .stroke(theme.surfaceBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
        .shadow(
            color: theme.colorScheme == .light ? Color.black.opacity(0.05) : .clear,
            radius: 6,
            x: 0,
            y: 2
        )
    }
}

// MARK: - Collapsible ASCII Art Section (Iron Arcade theme only)

struct ProgramASCIIArtDisclosureView: View {
    @Environment(\.appTheme) private var theme
    let programName: String
    @State private var isExpanded: Bool = false

    var body: some View {
        if theme.id == .ironArcade, ProgramASCIIArt.art(for: programName) != nil {
            DisclosureGroup(isExpanded: $isExpanded) {
                ProgramASCIIArtView(programName: programName)
                    .padding(.top, 8)
            } label: {
                Text("PROGRAM ART")
                    .font(.caption.weight(.bold))
                    .tracking(1.0)
                    .foregroundStyle(theme.secondaryText)
            }
            .tint(theme.accent)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(theme.surface)
            .overlay(
                RoundedRectangle(cornerRadius: theme.cardCornerRadius)
                    .stroke(theme.surfaceBorder, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius))
        }
    }
}
