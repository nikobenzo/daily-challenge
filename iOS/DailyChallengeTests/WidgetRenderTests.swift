import ChallengeCore
import SwiftUI
import WidgetKit
import XCTest
@testable import Daily_Challenge

/// In-process production view snapshots. These cannot establish Home Screen acceptance:
/// no system compositor, margins, tint or Lock Screen vibrancy.
final class WidgetRenderTests: XCTestCase {
    /// iPhone 17 / iOS 27 widget sizes, measured from placed Home Screen captures.
    static let small = CGSize(width: 163, height: 163)
    static let medium = CGSize(width: 349, height: 163)
    static let large = CGSize(width: 349, height: 365)
    static let circular = CGSize(width: 72, height: 72)
    /// The smallest widgets iOS 26 draws (a 375-point-wide phone): where a row runs out of room first.
    static let narrowSmall = CGSize(width: 155, height: 155)
    static let narrowMedium = CGSize(width: 329, height: 155)
    let now = ISO8601DateFormatter().date(from: "2026-10-10T12:00:00Z")!

    /// The same synthetic variants as the `-widget-fixture` launch (`PhoneFixtures.widgetApp`).
    static func fixture(_ variant: String, at now: Date) throws -> Challenge {
        let twoDaysAgo = now.addingTimeInterval(-2 * 86_400)
        var challenge = Challenge(ownerID: UUID(), startDate: variant == "carry-over" ? twoDaysAgo : now,
                                  timeZone: Challenge.legacyTimeZone)
        let amount = ["full", "complete"].contains(variant) ? 4000 : variant == "overflow" ? 4500
            : ["empty", "pending", "extras-empty"].contains(variant) ? 0 : 2250
        // Custom goals: Gym, Yoga, No sugar, Audiobook and 3,000 ml; long goals: 20-character names.
        let targets = variant == "custom-goals" ? PhoneFixtures.customTargets : variant == "long-goals" ? longTargets : nil
        for action in targets?.changes() ?? [] { _ = try challenge.record(action, on: now, at: now) }
        if amount > 0 { _ = try challenge.record(.pour(amount), on: now, at: now) }
        if !["empty", "pending"].contains(variant) {
            _ = try challenge.record(.setHabit(.workout, completed: true), on: now, at: now)
            _ = try challenge.record(.setDiet(variant == "missed" ? .missed : .clean), on: now, at: now)
        }
        if variant == "complete" {
            for habit in [Challenge.Habit.walk, .bibleReading] { _ = try challenge.record(.setHabit(habit, completed: true), on: now, at: now) }
        }
        if variant == "recurring" {
            // 10 October 2026 is a Saturday: every day, every 2 days, Saturdays, and a to-do.
            let rules: [(String, Challenge.ExtraSchedule)] = [("Stretch", .every(1)), ("Water the plants", .every(2)),
                                                              ("Call Mum", .weekdays([6])), ("Book dentist", .once)]
            for (index, (title, rule)) in rules.enumerated() {
                let id = UUID()
                _ = try challenge.record(.defineExtra(id: id, title: title), on: now, at: now)
                if rule != .once { _ = try challenge.record(rule.action(for: id), on: now, at: now) }
                if index == 0 { _ = try challenge.record(.setExtra(id: id, completed: true), on: now, at: now) }
            }
            return challenge
        }
        if variant == "carry-over" {
            // Stretch and Read a chapter carried over (late), Call family done two days ago
            // (gone), Prepare tomorrow’s healthy lunch added and done today.
            var ids: [String: UUID] = [:]
            for title in ["Stretch", "Read a chapter", "Call family", "Prepare tomorrow’s healthy lunch"] { ids[title] = UUID() }
            for title in ["Stretch", "Read a chapter", "Call family"] {
                _ = try challenge.record(.defineExtra(id: ids[title]!, title: title), on: twoDaysAgo, at: twoDaysAgo)
            }
            _ = try challenge.record(.setExtra(id: ids["Call family"]!, completed: true), on: twoDaysAgo, at: twoDaysAgo)
            let lunch = ids["Prepare tomorrow’s healthy lunch"]!
            _ = try challenge.record(.defineExtra(id: lunch, title: "Prepare tomorrow’s healthy lunch"), on: now, at: now)
            _ = try challenge.record(.setExtra(id: lunch, completed: true), on: now, at: now)
        } else if !["empty", "extras-empty"].contains(variant) {
            let count = ["extras-ten", "long-names", "overflow"].contains(variant) ? 10 : 3
            for (index, title) in PhoneFixtures.widgetExtraTitles(longNames: variant == "long-names").prefix(count).enumerated() {
                let id = UUID()
                _ = try challenge.record(.defineExtra(id: id, title: title), on: now, at: now)
                if index == 0 { _ = try challenge.record(.setExtra(id: id, completed: true), on: now, at: now) }
            }
        }
        return challenge
    }

    static let longTargets = Challenge.Targets(
        water: Challenge.WaterTarget(goal: 2_500, glass: 500),
        workout: Challenge.Target(name: "Weight training club", amount: 60, unit: .minutes, icon: "dumbbell"),
        walk: Challenge.Target(name: "Evening stretch time", amount: 20, unit: .minutes, icon: "stretch"),
        diet: Challenge.Target(name: "No processed sugar"),
        bibleReading: Challenge.Target(name: "Psalms and Proverbs", amount: 2, unit: .chapters, icon: "bible"))

    @MainActor func testCustomGoalEntriesCarryTheDaysTargetsAndRepeats() throws {
        let custom = try XCTUnwrap(ChallengeWidgetEntry.derive(try Self.fixture("custom-goals", at: now), at: now).summary)
        XCTAssertEqual(custom.targets, PhoneFixtures.customTargets)
        XCTAssertEqual(custom.waterMillilitres, 2_250)
        XCTAssertFalse(custom.waterComplete)
        XCTAssertEqual(Self.longTargets.changes().count, 5)
        for slot in Challenge.TargetSlot.allCases { XCTAssertTrue(Self.longTargets[slot].isValid(for: slot)) }
        let recurring = try XCTUnwrap(ChallengeWidgetEntry.derive(try Self.fixture("recurring", at: now), at: now).summary)
        XCTAssertEqual(recurring.extras.map(\.title), ["Stretch", "Water the plants", "Call Mum", "Book dentist"])
        XCTAssertEqual(recurring.extras.map { GoalWords.repeatCaption($0.schedule(on: recurring.interval.start)) },
                       ["every day", "every 2 days", "Saturdays", nil])
    }

    @MainActor func testMaximumLengthTitlesAreValid() {
        let titles = PhoneFixtures.widgetExtraTitles(longNames: true)
        XCTAssertEqual(titles.count, 10)
        for title in titles { XCTAssertEqual(Challenge.extraTitle(title), title); XCTAssertEqual(title.count, 40) }
    }

    @MainActor func testCarryOverShowsLateExtrasAndDropsCompletedOnes() throws {
        let summary = try XCTUnwrap(ChallengeWidgetEntry.derive(try Self.fixture("carry-over", at: now), at: now).summary)
        XCTAssertEqual(summary.extras.map(\.title), ["Stretch", "Read a chapter", "Prepare tomorrow’s healthy lunch"])
        XCTAssertEqual(summary.extras.map(summary.isLate), [true, true, false])
        XCTAssertEqual(summary.extrasDone, 1)
    }

    @MainActor func testExtrasRowBudget() {
        XCTAssertEqual(ExtrasWidgetView.visibleRows(large: true, accessibility: false), 10)
        XCTAssertEqual(ExtrasWidgetView.visibleRows(large: false, accessibility: false), 3)
        XCTAssertLessThan(ExtrasWidgetView.visibleRows(large: true, accessibility: true), 10)
        XCTAssertGreaterThanOrEqual(ExtrasWidgetView.visibleRows(large: false, accessibility: true), 1)
    }

    @MainActor func testWidgetSnapshotMatrix() throws {
        for appearance in [ColorScheme.light, .dark] {
            for variant in ["empty", "partial", "full", "overflow", "pending", "complete", "missed", "extras-empty", "extras-ten", "long-names",
                            "carry-over", "custom-goals", "long-goals", "recurring"] {
                let entry = ChallengeWidgetEntry.derive(try Self.fixture(variant, at: now), at: now)
                if ["empty", "partial", "full", "overflow", "complete", "custom-goals"].contains(variant) {
                    render(WaterWidgetView(entry: entry, familyOverride: .systemSmall), size: Self.small, appearance: appearance, name: "water-small-\(variant)")
                    render(WaterWidgetView(entry: entry, familyOverride: .systemMedium), size: Self.medium, appearance: appearance, name: "water-medium-\(variant)")
                }
                if ["pending", "partial", "complete", "missed", "custom-goals", "long-goals"].contains(variant) {
                    render(RequirementsWidgetView(entry: entry), size: Self.medium, appearance: appearance, name: "requirements-medium-\(variant)")
                }
                if ["extras-empty", "partial", "extras-ten", "long-names", "overflow", "carry-over", "recurring"].contains(variant) {
                    render(ExtrasWidgetView(entry: entry, familyOverride: .systemMedium), size: Self.medium, appearance: appearance, name: "extras-medium-\(variant)")
                    render(ExtrasWidgetView(entry: entry, familyOverride: .systemLarge), size: Self.large, appearance: appearance, name: "extras-large-\(variant)")
                }
            }
            // The day before the challenge starts: no day number, nothing logged.
            let early = ChallengeWidgetEntry.derive(try Self.fixture("pending", at: now), at: now.addingTimeInterval(-86_400))
            XCTAssertNil(early.dayNumber)
            render(WaterWidgetView(entry: early, familyOverride: .systemSmall), size: Self.small, appearance: appearance, name: "water-small-before-start")
            render(WaterWidgetView(entry: early, familyOverride: .systemMedium), size: Self.medium, appearance: appearance, name: "water-medium-before-start")
            render(RequirementsWidgetView(entry: early), size: Self.medium, appearance: appearance, name: "requirements-medium-before-start")
            // Signed out, signed in without a challenge, unreadable storage: no cached data.
            for state in [ChallengeWidgetEntry.State.signedOut, .noChallenge, .unavailable] {
                let entry = ChallengeWidgetEntry.derive(nil, at: now, state: state)
                render(WidgetStatusView(state: entry.state, compact: true), size: Self.small, appearance: appearance, name: "state-small-\(state.rawValue)")
                render(WidgetStatusView(state: entry.state), size: Self.medium, appearance: appearance, name: "state-medium-\(state.rawValue)")
                render(WidgetStatusView(state: entry.state), size: Self.large, appearance: appearance, name: "state-large-\(state.rawValue)")
            }
        }
    }

    @MainActor func testSpokenDayKeepsCountingBeyondTheMilestone() {
        XCTAssertEqual(RequirementsWidgetView.spokenDay(nil, complete: false), "Challenge starts soon")
        XCTAssertEqual(RequirementsWidgetView.spokenDay(75, complete: true), "Day 75 of 75, all five complete")
        XCTAssertEqual(RequirementsWidgetView.spokenDay(76, complete: false), "Day 76")
        XCTAssertEqual(RequirementsWidgetView.spokenDay(100, complete: true), "Day 100, all five complete")
    }

    @MainActor func testDayTwelveWithElevenDayStreak() throws {
        let calendar = Challenge.calendar(for: Challenge.legacyTimeZone)
        let start = try XCTUnwrap(calendar.date(byAdding: .day, value: -11, to: now))
        var challenge = Challenge(ownerID: UUID(), startDate: start, timeZone: Challenge.legacyTimeZone)
        for index in 0..<11 {
            let day = try XCTUnwrap(calendar.date(byAdding: .day, value: index, to: start))
            for action in [Challenge.Action.pour(4_000), .setHabit(.workout, completed: true), .setHabit(.walk, completed: true),
                           .setHabit(.bibleReading, completed: true), .setDiet(.clean)] {
                _ = try challenge.record(action, on: day, at: day)
            }
        }
        var targets = Challenge.Targets.standard
        targets.diet = Challenge.Target(name: "Eat well")
        targets.bibleReading = Challenge.Target(name: "Read", amount: 10, unit: .pages)
        for action in targets.changes() + [.pour(3_150), .setHabit(.workout, completed: true), .setDiet(.clean)] {
            _ = try challenge.record(action, on: now, at: now)
        }
        let entry = ChallengeWidgetEntry.derive(challenge, at: now)
        XCTAssertEqual(entry.dayNumber, 12)
        XCTAssertEqual(entry.streak, 11)
        for appearance in [ColorScheme.light, .dark] {
            render(WaterWidgetView(entry: entry, familyOverride: .systemSmall), size: Self.small, appearance: appearance, name: "water-small-day12")
            render(RequirementsWidgetView(entry: entry), size: Self.medium, appearance: appearance, name: "requirements-medium-day12")
        }
    }

    /// The level-to-picture choice (`WidgetJugLevel.step`): 0 only at 0 ml, 8 only once the day's
    /// own goal is reached, otherwise the nearest step from 1 to 7.
    @MainActor func testJugPictureFollowsTheDaysWaterAndGoal() {
        let step = WidgetJugLevel.step
        XCTAssertEqual(step(0, 4_000), 0)
        XCTAssertEqual(step(-50, 4_000), 0)
        XCTAssertEqual(step(1, 4_000), 1, "any water shows as the first step, never the empty jug")
        XCTAssertEqual(step(250, 4_000), 1)
        XCTAssertEqual(step(450, 4_000), 1)
        XCTAssertEqual(step(750, 4_000), 1, "a tie goes to the lower step")
        XCTAssertEqual(step(751, 4_000), 2)
        XCTAssertEqual(step(2_000, 4_000), 4)
        XCTAssertEqual(step(2_250, 4_000), 4)
        XCTAssertEqual(step(2_251, 4_000), 5)
        XCTAssertEqual(step(3_150, 4_000), 6)
        XCTAssertEqual(step(3_750, 4_000), 7)
        XCTAssertEqual(step(3_999, 4_000), 7, "the full jug only once the goal is reached")
        XCTAssertEqual(step(4_000, 4_000), 8)
        XCTAssertEqual(step(4_500, 4_000), 8)
        // The day's own goal, not 4,000.
        XCTAssertEqual(step(1_500, 3_000), 4)
        XCTAssertEqual(step(2_999, 3_000), 7)
        XCTAssertEqual(step(3_000, 3_000), 8)
        XCTAssertEqual(step(2_250, 2_500), 7)
        XCTAssertEqual(step(100, 0), 8, "no goal to fall short of")
        for goal in [250, 1_000, 2_500, 3_000, 4_000, 6_000] {
            var last = 0
            for millilitres in 0...(goal + 500) {
                let now = step(millilitres, goal)
                XCTAssertGreaterThanOrEqual(now, last, "\(millilitres) of \(goal): the level never falls as water is added")
                XCTAssertEqual(now == 0, millilitres == 0, "\(millilitres) of \(goal)")
                XCTAssertEqual(now == 8, millilitres >= goal, "\(millilitres) of \(goal)")
                last = now
            }
        }
        XCTAssertEqual(WidgetJugPicture.fill(3).asset, "JugFill3")
        XCTAssertEqual(WidgetJugPicture.fill(12).asset, "JugFill8")

        // The ring rounds to the nearest percent, with 100 reserved for the goal.
        XCTAssertEqual(WidgetJugLevel.percent(millilitres: 0, goal: 4_000), 0)
        XCTAssertEqual(WidgetJugLevel.percent(millilitres: 2_250, goal: 4_000), 56)
        XCTAssertEqual(WidgetJugLevel.percent(millilitres: 3_150, goal: 4_000), 79)
        XCTAssertEqual(WidgetJugLevel.percent(millilitres: 3_990, goal: 4_000), 99)
        XCTAssertEqual(WidgetJugLevel.percent(millilitres: 4_000, goal: 4_000), 100)
        XCTAssertEqual(WidgetJugLevel.percent(millilitres: 4_500, goal: 4_000), 100)
        XCTAssertEqual(WidgetJugLevel.progress(millilitres: 4_500, goal: 4_000), 1)
        XCTAssertEqual(WidgetJugLevel.progress(millilitres: 1_000, goal: 4_000), 0.25)
        // Glasses still to pour, rounded up, at the day's glass size.
        XCTAssertEqual(WidgetJugLevel.glassesToGo(millilitres: 0, goal: 4_000, glass: 450), 9)
        XCTAssertEqual(WidgetJugLevel.glassesToGo(millilitres: 3_150, goal: 4_000, glass: 450), 2)
        XCTAssertEqual(WidgetJugLevel.glassesToGo(millilitres: 3_999, goal: 4_000, glass: 450), 1)
        XCTAssertEqual(WidgetJugLevel.glassesToGo(millilitres: 4_000, goal: 4_000, glass: 450), 0)
        XCTAssertEqual(WidgetJugLevel.glassesToGo(millilitres: 2_250, goal: 3_000, glass: 330), 3)
    }

    /// Every still the widgets name is in the catalogue the extension ships, in both looks, on the
    /// one canvas, and the standing ones end on the ground line the layout places them by.
    @MainActor func testJugStillsShareOneCanvasAndGroundLine() throws {
        let pictures = (0...8).map(WidgetJugPicture.fill) + [.hello, .sleep]
        let canvas = WidgetJugPicture.canvas
        for picture in pictures {
            for style in [UIUserInterfaceStyle.light, .dark] {
                let image = try XCTUnwrap(UIImage(named: picture.asset, in: .main, compatibleWith: UITraitCollection(userInterfaceStyle: style)),
                                          "\(picture.asset) is missing")
                let pixels = try XCTUnwrap(image.cgImage)
                XCTAssertLessThanOrEqual(pixels.bytesPerRow * pixels.height, 2 * 1_024 * 1_024,
                                         "\(picture.asset) must fit the widget's single-still budget")
                XCTAssertEqual(CGFloat(pixels.width) / CGFloat(pixels.height), canvas.width / canvas.height, accuracy: 0.002, picture.asset)
                // The lowest row with solid pixels, on the 1,240-row canvas of jug.json.
                let lowest = try XCTUnwrap(Self.lowestSolidRow(pixels)) * canvas.height / CGFloat(pixels.height)
                XCTAssertEqual(lowest, picture.box.maxY, accuracy: 4, "\(picture.asset) stands on the box's bottom edge")
                if picture.box == WidgetJugPicture.standing {
                    XCTAssertEqual(picture.box.maxY, WidgetJugPicture.groundLine)
                }
            }
        }
        XCTAssertTrue(pictures.prefix(9).allSatisfy { $0.box == WidgetJugPicture.standing },
                      "all water levels share one box, so a change of level never moves the jug")
    }

    /// The last row (from the top) holding a pixel at least half opaque.
    static func lowestSolidRow(_ image: CGImage) -> CGFloat? {
        let width = image.width, height = image.height
        var alpha = [UInt8](repeating: 0, count: width * height)
        guard let context = CGContext(data: &alpha, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        for row in stride(from: height - 1, through: 0, by: -1) where alpha[(row * width)..<((row + 1) * width)].contains(where: { $0 >= 128 }) {
            return CGFloat(row + 1)
        }
        return nil
    }

    /// The five goal columns size their parts to the row's height, so they also fit the shorter
    /// medium widget of the smallest phones, with and without names.
    @MainActor func testGoalColumnsFitTheRowTheyAreGiven() {
        for height in stride(from: CGFloat(84), through: 104, by: 0.5) {
            for large in [false, true] {
                let metrics = WidgetGoalColumnMetrics(height: height, large: large)
                XCTAssertLessThanOrEqual(metrics.height, height + 0.01, "\(height) pt, large type \(large)")
                XCTAssertGreaterThanOrEqual(metrics.mark, 24)
                XCTAssertEqual(metrics.name > 0, !large)
            }
        }
        XCTAssertEqual(WidgetGoalColumnMetrics(height: 97, large: false).mark, 32, accuracy: 0.5)
        XCTAssertEqual(WidgetGoalColumnMetrics(height: 97, large: false).pictogram, 26)
    }

    /// The modes that draw no colour: a tinted or clear Home Screen (only opacity survives; the
    /// jug's still keeps its colours) and the Lock Screen's vibrant mode (the one-colour jug).
    /// In-process, so the ground is a stand-in for the system's glass.
    @MainActor func testWidgetRenderingModes() throws {
        for variant in ["empty", "partial", "complete", "missed", "custom-goals"] {
            let entry = ChallengeWidgetEntry.derive(try Self.fixture(variant, at: now), at: now)
            for (label, look) in [("tinted", WidgetLook.accented), ("vibrant", .vibrant)] {
                let options = RenderOptions(look: look)
                render(WaterWidgetView(entry: entry, familyOverride: .systemSmall), size: Self.small, appearance: .dark, name: "water-small-\(variant)-\(label)", options: options)
                render(WaterWidgetView(entry: entry, familyOverride: .systemMedium), size: Self.medium, appearance: .dark, name: "water-medium-\(variant)-\(label)", options: options)
                render(RequirementsWidgetView(entry: entry), size: Self.medium, appearance: .dark, name: "requirements-medium-\(variant)-\(label)", options: options)
                render(ExtrasWidgetView(entry: entry, familyOverride: .systemMedium), size: Self.medium, appearance: .dark, name: "extras-medium-\(variant)-\(label)", options: options)
                render(ExtrasWidgetView(entry: entry, familyOverride: .systemLarge), size: Self.large, appearance: .dark, name: "extras-large-\(variant)-\(label)", options: options)
            }
        }
        let state = RenderOptions(look: .accented)
        render(WidgetStatusView(state: .signedOut, compact: true), size: Self.small, appearance: .dark, name: "state-small-signedOut-tinted", options: state)
        render(WidgetStatusView(state: .unavailable), size: Self.medium, appearance: .dark, name: "state-medium-unavailable-tinted", options: state)
    }

    /// The smallest phone's widgets at the default text size and at the two sizes where the
    /// goal names stop growing: nothing may be clipped or pushed out.
    @MainActor func testWidgetsFitTheSmallestPhone() throws {
        var largest = Challenge(ownerID: UUID(), startDate: now, timeZone: Challenge.legacyTimeZone)
        _ = try largest.record(.setWater(goal: 5_000, pour: 1_000), on: now, at: now)
        let entry = ChallengeWidgetEntry.derive(largest, at: now)
        render(WaterWidgetView(entry: entry, familyOverride: .systemSmall), size: Self.narrowSmall, appearance: .light,
               name: "narrow-water-small-largest-glass", options: RenderOptions(typeSize: .accessibility5))
        for variant in ["partial", "complete", "custom-goals", "long-goals", "overflow"] {
            let entry = ChallengeWidgetEntry.derive(try Self.fixture(variant, at: now), at: now)
            for (label, size) in [("large", DynamicTypeSize.large), ("xlarge", .xLarge), ("xxxlarge", .xxxLarge), ("accessibility3", .accessibility3)] {
                let options = RenderOptions(typeSize: size)
                render(WaterWidgetView(entry: entry, familyOverride: .systemSmall), size: Self.narrowSmall, appearance: .light, name: "narrow-water-small-\(variant)-text-\(label)", options: options)
                render(WaterWidgetView(entry: entry, familyOverride: .systemMedium), size: Self.narrowMedium, appearance: .light, name: "narrow-water-medium-\(variant)-text-\(label)", options: options)
                render(RequirementsWidgetView(entry: entry), size: Self.narrowMedium, appearance: .light, name: "narrow-requirements-medium-\(variant)-text-\(label)", options: options)
            }
        }
    }

    /// Large text, Increase Contrast and Reduce Transparency on the partial and ten-extras days.
    @MainActor func testWidgetAccessibilityMatrix() throws {
        let partial = ChallengeWidgetEntry.derive(try Self.fixture("partial", at: now), at: now)
        let ten = ChallengeWidgetEntry.derive(try Self.fixture("extras-ten", at: now), at: now)
        let long = ChallengeWidgetEntry.derive(try Self.fixture("long-goals", at: now), at: now)
        for appearance in [ColorScheme.light, .dark] {
            for (label, size) in [("xlarge", DynamicTypeSize.xLarge), ("xxxlarge", .xxxLarge), ("accessibility3", .accessibility3)] {
                let options = RenderOptions(typeSize: size)
                render(WaterWidgetView(entry: partial, familyOverride: .systemSmall), size: Self.small, appearance: appearance, name: "water-small-text-\(label)", options: options)
                render(WaterWidgetView(entry: partial, familyOverride: .systemMedium), size: Self.medium, appearance: appearance, name: "water-medium-text-\(label)", options: options)
                render(RequirementsWidgetView(entry: partial), size: Self.medium, appearance: appearance, name: "requirements-medium-text-\(label)", options: options)
                render(RequirementsWidgetView(entry: long), size: Self.medium, appearance: appearance, name: "requirements-medium-long-goals-text-\(label)", options: options)
                render(ExtrasWidgetView(entry: ten, familyOverride: .systemMedium), size: Self.medium, appearance: appearance, name: "extras-medium-text-\(label)", options: options)
                render(ExtrasWidgetView(entry: ten, familyOverride: .systemLarge), size: Self.large, appearance: appearance, name: "extras-large-text-\(label)", options: options)
            }
            let contrast = RenderOptions(increaseContrast: true)
            render(WaterWidgetView(entry: partial, familyOverride: .systemMedium), size: Self.medium, appearance: appearance, name: "water-medium-increase-contrast", options: contrast)
            render(RequirementsWidgetView(entry: partial), size: Self.medium, appearance: appearance, name: "requirements-medium-increase-contrast", options: contrast)
            render(ExtrasWidgetView(entry: partial, familyOverride: .systemMedium), size: Self.medium, appearance: appearance, name: "extras-medium-increase-contrast", options: contrast)
            let opaque = RenderOptions(reduceTransparency: true)
            render(WaterWidgetView(entry: partial, familyOverride: .systemMedium), size: Self.medium, appearance: appearance, name: "water-medium-reduce-transparency", options: opaque)
            render(WaterWidgetView(entry: partial, familyOverride: .systemSmall), size: Self.small, appearance: appearance, name: "water-small-reduce-transparency", options: opaque)
        }
    }

    /// The Lock Screen total is read-only. Privacy redaction must also hide the water level.
    @MainActor func testLockScreenWaterRing() throws {
        for variant in ["empty", "partial", "full", "overflow"] {
            let entry = ChallengeWidgetEntry.derive(try Self.fixture(variant, at: now), at: now)
            XCTAssertNil(entry.binding, "The Lock Screen ring never carries an action binding here")
            render(WaterWidgetView(entry: entry, familyOverride: .accessoryCircular), size: Self.circular, appearance: .dark,
                   name: "lock-water-circular-\(variant)", options: RenderOptions(accessory: true))
        }
        let partial = ChallengeWidgetEntry.derive(try Self.fixture("partial", at: now), at: now)
        let full = ChallengeWidgetEntry.derive(try Self.fixture("full", at: now), at: now)
        let locked = RenderOptions(accessory: true, redacted: true)
        let first = render(WaterWidgetView(entry: partial, familyOverride: .accessoryCircular), size: Self.circular, appearance: .dark,
                           name: "lock-water-circular-redacted", options: locked)
        let second = render(WaterWidgetView(entry: full, familyOverride: .accessoryCircular), size: Self.circular, appearance: .dark,
                            name: "lock-water-circular-full-redacted", options: locked)
        XCTAssertEqual(try XCTUnwrap(first?.pngData()), try XCTUnwrap(second?.pngData()),
                       "A redacted shape must not reveal how much water has been logged")
        render(WaterWidgetView(entry: partial, familyOverride: .systemMedium), size: Self.medium, appearance: .light,
               name: "water-medium-redacted", options: RenderOptions(redacted: true))
    }

    struct RenderOptions {
        var typeSize: DynamicTypeSize = .large
        var increaseContrast = false
        var reduceTransparency = false
        var accessory = false
        var redacted = false
        /// The mode the system would draw in: `.accented` on a tinted or clear Home Screen,
        /// `.vibrant` on the Lock Screen and in StandBy at night.
        var look = WidgetLook.fullColor
    }

    @discardableResult @MainActor private func render<V: View>(_ content: V, size: CGSize, appearance: ColorScheme, name: String,
                                            options: RenderOptions = RenderOptions()) -> UIImage? {
        let shape = RoundedRectangle(cornerRadius: options.accessory ? size.width / 2 : 24, style: .continuous)
        let look = options.accessory ? WidgetLook.vibrant : options.look
        // The system's glass has no stand-in here: a flat tone shows what opacity alone carries.
        let ground: AnyShapeStyle = options.accessory ? AnyShapeStyle(Color.black)
            : look == .accented ? AnyShapeStyle(Color(red: 0.2, green: 0.22, blue: 0.3))
            : look == .vibrant ? AnyShapeStyle(Color(red: 0.3, green: 0.12, blue: 0.1)) : AnyShapeStyle(Brand.ground)
        let widget = content
            .modifier(WidgetPrivacy())
            .foregroundStyle(look == .fullColor ? Brand.text : Color.white)
            .padding(options.accessory ? 0 : 16)
            .frame(width: size.width, height: size.height)
            .background(ground)
            .clipShape(shape)
            .privacySensitive()
            .redacted(reason: options.redacted ? .privacy : [])
        let surface = widget
            .padding(8)
            .background(options.accessory ? Color(white: 0.15) : Color(white: appearance == .light ? 0.82 : 0.12))
            .environment(\.colorScheme, appearance)
            .environment(\.dynamicTypeSize, options.typeSize)
            .environment(\._colorSchemeContrast, options.increaseContrast ? .increased : .standard)
            .environment(\._accessibilityReduceTransparency, options.reduceTransparency)
            .environment(\.widgetLookOverride, look)
        let renderer = ImageRenderer(content: surface)
        renderer.scale = 2
        guard let image = renderer.uiImage else { XCTFail("No rendered image for \(name)"); return nil }
        let suffix = options.accessory || look != .fullColor ? "" : "-\(appearance == .light ? "light" : "dark")"
        let attachment = XCTAttachment(image: image)
        attachment.name = "rendered-\(name)\(suffix)"
        attachment.lifetime = .keepAlways; add(attachment)
        // `TEST_RUNNER_WIDGET_RENDER_DIR=<folder>` also writes each render there as a PNG file.
        if let folder = ProcessInfo.processInfo.environment["WIDGET_RENDER_DIR"], let data = image.pngData() {
            let directory = URL(fileURLWithPath: folder, isDirectory: true)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? data.write(to: directory.appendingPathComponent("rendered-\(name)\(suffix).png"))
        }
        return image
    }
}
