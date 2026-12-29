import ChallengeCore
import SwiftUI

/// Where you stand: the stage with its five-step marker, the level and drops with a bar towards
/// the next level, and finished days, streak and best streak as three plain figures. After a
/// missed day, a kind line says what is kept. One row leads to the badges, and the last opens
/// "How progress works".
struct JourneyStanding: View {
    let progress: Challenge.Progress
    /// Scrolls to the badge shelf.
    let showBadges: () -> Void
    /// Opens "How progress works".
    let showGuide: () -> Void

    var body: some View {
        let _ = noteUpdate("JourneyStanding")
        RowGroup {
            SectionSeparator()
            stage.padding(.vertical, 16)
            SectionSeparator()
            level.padding(.vertical, 16)
            SectionSeparator()
            figures.padding(.vertical, 16)
            SectionSeparator()
            if let miss = progress.afterMiss {
                JourneyAfterMissNote(miss: miss, comeback: progress.comeback)
                    .padding(.vertical, 14)
                SectionSeparator()
            }
            badges
            SectionSeparator()
            guide
            SectionSeparator()
        }
        .id("journey-standing")
    }

    // MARK: Stage

    private var stage: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) { stageLine.fixedSize(); Spacer(minLength: 8); dayLine.fixedSize() }
                VStack(alignment: .leading, spacing: 2) { stageLine; dayLine }
            }
            JourneyStageMarker(current: progress.stage)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Stage \(progress.stage.index) of 5, \(JourneyWords.stageName(progress.stage)), \(JourneyWords.dayLine(progress))")
        .accessibilityIdentifier("journey-stage")
    }

    private var stageLine: some View {
        Text(JourneyWords.stageLine(progress.stage)).brandText(.title2).foregroundStyle(Brand.text)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var dayLine: some View {
        Text(JourneyWords.dayLine(progress)).brandText(.bodyStrong).foregroundStyle(Brand.textSecondary)
    }

    // MARK: Level

    private var level: some View {
        let level = progress.level
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                PictogramView(.drop, size: 24).foregroundStyle(Brand.accent)
                Text(JourneyWords.levelLine(progress)).brandText(.headline).foregroundStyle(Brand.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ProgressBar(value: Double(level.dropsIntoLevel) / Double(max(1, level.dropsForLevel)))
            Text(JourneyWords.dropsLeft(level)).brandText(.footnote).foregroundStyle(Brand.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Level \(level.number), \(JourneyWords.count(progress.drops, "drop", "drops"))")
        .accessibilityValue(JourneyWords.dropsLeft(level))
        .accessibilityIdentifier("journey-level")
    }

    // MARK: Figures

    /// Side by side while the three names fit on one line each, and as rows when they do not.
    private var figures: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 12) {
                figure(progress.completeDays, "Finished days", id: "journey-finished", wide: false)
                figure(progress.currentStreak, "Streak", flame: true, id: "journey-streak", wide: false)
                figure(progress.bestStreak, "Best streak", id: "journey-best", wide: false)
            }
            VStack(spacing: 10) {
                figure(progress.completeDays, "Finished days", id: "journey-finished", wide: true)
                figure(progress.currentStreak, "Streak", flame: true, id: "journey-streak", wide: true)
                figure(progress.bestStreak, "Best streak", id: "journey-best", wide: true)
            }
        }
    }

    private func figure(_ value: Int, _ name: String, flame: Bool = false, id: String, wide: Bool) -> some View {
        let number = Text("\(value)").brandText(.display).monospacedDigit().foregroundStyle(Brand.text)
            .lineLimit(1).minimumScaleFactor(0.6)
        let label = HStack(spacing: 4) {
            if flame {
                Image(systemName: "flame.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(Brand.detail)
            }
            Text(name).brandText(.footnote).foregroundStyle(Brand.textSecondary).lineLimit(wide ? 2 : 1)
                .fixedSize(horizontal: !wide, vertical: true)
        }
        return Group {
            if wide {
                HStack(alignment: .firstTextBaseline) { label; Spacer(minLength: 8); number }
            } else {
                VStack(alignment: .leading, spacing: 0) { number; label }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name): \(JourneyWords.days(value))")
        .accessibilityIdentifier(id)
    }

    // MARK: Badges

    /// "3 of 9 badges" with the next badge and the days to it; tapping scrolls to the shelf.
    private var badges: some View {
        Button(action: showBadges) {
            HStack(spacing: 14) {
                if let next = progress.nextBadge {
                    JourneyBadgeArt(milestone: next.milestone, earned: false, size: 52, tint: Brand.accentSoft,
                                    numberTint: Brand.onAccentSoft)
                } else {
                    JourneyBadgeArt(milestone: 75, earned: true, size: 52)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(JourneyWords.badgeCount(progress)).brandText(.bodyStrong).foregroundStyle(Brand.text)
                    if let line = JourneyWords.nextBadgeLine(progress) {
                        Text(line).brandText(.footnote).foregroundStyle(Brand.textSecondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Image(systemName: "chevron.down").font(.system(size: 14, weight: .bold)).foregroundStyle(Brand.outline)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 72)
            .contentShape(Rectangle())
        }
        .buttonStyle(QuietButtonStyle())
        .accessibilityLabel([JourneyWords.badgeCount(progress), JourneyWords.nextBadgeLine(progress)].compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint("Shows your badges")
        .accessibilityIdentifier("journey-badges-row")
    }
}

extension JourneyStanding {
    /// "How progress works", under the numbers it explains. Its glyph stands in the badge
    /// picture's column, so the two rows' words line up.
    fileprivate var guide: some View {
        Button(action: showGuide) {
            HStack(spacing: 14) {
                Image(systemName: "questionmark.circle").font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Brand.text)
                    .frame(width: 52)
                    .accessibilityHidden(true)
                Text(ProgressGuide.title).brandText(.bodyStrong).foregroundStyle(Brand.text)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                RowChevron()
            }
            .frame(minHeight: Brand.Metric.row)
            .contentShape(Rectangle())
        }
        .buttonStyle(QuietButtonStyle())
        .accessibilityHint(ProgressGuide.hint)
        .accessibilityIdentifier("journey-guide")
    }
}

/// The five stages as five steps joined by the path: a tick on the stages behind you, the accent
/// on the one you are in, and the names under them when they fit.
struct JourneyStageMarker: View {
    let current: Challenge.Progress.Stage

    var body: some View {
        ViewThatFits(in: .horizontal) {
            steps(named: true)
            steps(named: false)
        }
        .accessibilityHidden(true)
    }

    private func steps(named: Bool) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Challenge.Progress.Stage.allCases, id: \.self) { stage in
                VStack(spacing: 6) {
                    ZStack {
                        // The path runs through the middle of every step, and stops at the ends.
                        HStack(spacing: 0) {
                            line(stage.index <= current.index ? JourneyTone.strong(stage) : JourneyTone.faint(stage))
                                .opacity(stage.index == 1 ? 0 : 1)
                            line(stage.index < current.index ? JourneyTone.strong(stage) : JourneyTone.faint(stage))
                                .opacity(stage.index == Challenge.Progress.Stage.allCases.count ? 0 : 1)
                        }
                        mark(stage)
                    }
                    .frame(height: 32)
                    if named {
                        Text(JourneyWords.stageName(stage)).brandText(stage == current ? .label : .footnote)
                            .foregroundStyle(stage == current ? Brand.text : Brand.textSecondary)
                            .lineLimit(1).fixedSize()
                            // Room between two names, so that "they fit" means they read apart.
                            .padding(.horizontal, 5)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func line(_ colour: Color) -> some View {
        Rectangle().fill(colour).frame(height: 6)
    }

    @ViewBuilder private func mark(_ stage: Challenge.Progress.Stage) -> some View {
        if stage == current {
            Circle().fill(Brand.accent).frame(width: 32, height: 32)
            Text("\(stage.index)").font(.system(size: 16, weight: .heavy)).foregroundStyle(Brand.onAccent)
        } else if stage.index < current.index {
            Circle().fill(JourneyTone.strong(stage)).frame(width: 24, height: 24)
            Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(JourneyTone.onStrong(stage))
        } else {
            Circle().fill(Brand.ground).frame(width: 24, height: 24)
            Circle().fill(JourneyTone.faint(stage)).frame(width: 24, height: 24)
        }
    }
}

/// The morning after a missed day: what slipped, and everything that is kept. Never red, never a
/// telling-off; the jug waves.
struct JourneyAfterMissNote: View {
    let miss: Challenge.Progress.AfterMiss
    let comeback: Challenge.Progress.Comeback
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let hint = JourneyWords.comebackHint(comeback)
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 14))
        layout {
            Image("JugHello").resizable().interpolation(.high).scaledToFit()
                .frame(width: 62, height: 80)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(JourneyWords.afterMissTitle(miss)).brandText(.bodyStrong).foregroundStyle(Brand.text)
                Text(JourneyWords.afterMissKept(miss)).brandText(.footnote).foregroundStyle(Brand.text)
                if let hint {
                    Text(hint).brandText(.footnote).foregroundStyle(Brand.textSecondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Brand.surface))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([JourneyWords.afterMissTitle(miss), JourneyWords.afterMissKept(miss), hint].compactMap { $0 }.joined(separator: " "))
        .accessibilityIdentifier("journey-after-miss")
    }
}

/// Compared by what it shows; its buttons do the same thing however often they are made again.
extension JourneyStanding: Equatable {
    nonisolated static func == (old: JourneyStanding, new: JourneyStanding) -> Bool {
        old.progress == new.progress
    }
}
