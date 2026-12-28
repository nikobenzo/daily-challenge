import ChallengeCore
import Foundation
import Testing

// The shared progress vectors in test-vectors/progress-rules.json. Their expected values
// come from the generator's own model of docs/progress-rules.md, so this run checks that
// model and ChallengeCore against each other; a port of the rules runs the same file.

private typealias Progress = Challenge.Progress

private func vectors() -> [String: Any] {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("test-vectors/progress-rules.json")
    return try! JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
}

private func list(_ key: String) -> [[String: Any]] { vectors()[key] as! [[String: Any]] }
private func date(_ value: Any?) -> Date { ISO8601DateFormatter().date(from: value as! String)! }
private func uuid(_ value: Any?) -> UUID { UUID(uuidString: value as! String)! }
private func text(_ date: Date) -> String { date.ISO8601Format() }
private func orNull(_ value: Any?) -> Any { value ?? NSNull() }

/// One spelling for a JSON value, so two values are equal when their texts are.
private func canonical(_ value: Any?) -> String {
    String(decoding: try! JSONSerialization.data(withJSONObject: orNull(value), options: [.sortedKeys, .fragmentsAllowed]),
           as: UTF8.self)
}

private func json(_ stage: Progress.Stage) -> [String: Any] {
    ["name": stage.rawValue, "index": stage.index, "firstDay": stage.days.lowerBound, "lastDay": stage.days.upperBound]
}

private func json(_ level: Progress.Level) -> [String: Any] {
    ["number": level.number, "dropsIntoLevel": level.dropsIntoLevel, "dropsForLevel": level.dropsForLevel]
}

private func json(_ target: Challenge.Target) -> [String: Any] {
    ["name": target.name, "amount": orNull(target.amount), "unit": orNull(target.unit?.rawValue), "icon": orNull(target.icon)]
}

/// Everything a `Progress` holds, in the vectors' own shape.
private func json(_ progress: Progress) -> [String: Any] {
    let letters: [Challenge.DayStatus: String] = [.complete: "C", .missed: "M", .inProgress: "T", .future: "F"]
    let comeback: [String: Any] = switch progress.comeback {
    case .unavailable: ["state": "unavailable"]
    case .open(let daysLeft): ["state": "open", "daysLeft": daysLeft]
    case .earned(let day, let date): ["state": "earned", "day": day, "date": text(date)]
    }
    let nextUp: [String: Any] = switch progress.nextUp {
    case .water(let millilitresLeft, let glassesLeft, let target):
        ["kind": "water", "millilitresLeft": millilitresLeft, "glassesLeft": glassesLeft, "goal": target.goal, "glass": target.glass]
    case .slot(let slot, let target): json(target).merging(["kind": "slot", "slot": slot.rawValue]) { $1 }
    case .nothingLeft: ["kind": "nothingLeft"]
    }
    return [
        "day": progress.day, "completeDays": progress.completeDays, "currentStreak": progress.currentStreak,
        "bestStreak": progress.bestStreak,
        "today": ["complete": progress.today.isComplete, "requirementsMet": progress.today.requirementsMet,
                  "drops": progress.today.drops],
        "badges": progress.badges.map { ["milestone": $0.milestone, "day": $0.day, "date": text($0.date)] },
        "nextBadge": orNull(progress.nextBadge.map {
            ["milestone": $0.milestone, "daysLeft": $0.daysLeft, "day": $0.day, "date": text($0.date)]
        }),
        "comeback": comeback, "drops": progress.drops, "level": json(progress.level), "stage": json(progress.stage),
        "week": progress.week.map { day -> [String: Any] in
            ["number": day.number, "date": text(day.date), "status": day.status.rawValue, "today": day.isToday,
             "requirementsMet": day.requirementsMet, "earnedBadge": orNull(day.earnedBadge),
             "carriesNextBadge": day.carriesNextBadge]
        },
        "dayStatuses": progress.days.map { letters[$0.status] ?? "?" }.joined(),
        "dayRequirementsMet": progress.days.map { String($0.requirementsMet) }.joined(),
        "nextUp": nextUp,
        "afterMiss": orNull(progress.afterMiss.map { miss -> [String: Any] in
            ["slippedDay": miss.slippedDay, "slippedDate": text(miss.slippedDate), "missedDays": miss.missedDays,
             "streakLost": miss.streakLost, "round": miss.round,
             "kept": ["completeDays": miss.kept.completeDays, "drops": miss.kept.drops, "level": miss.kept.level,
                      "badges": miss.kept.badges, "bestStreak": miss.kept.bestStreak]]
        }),
        "dayEnding": progress.dayEnding,
    ]
}

@Test func progressCasesMatchChallengeCore() throws {
    var checks = 0
    for vector in list("cases") {
        let name = vector["name"] as! String
        var challenge = Challenge(ownerID: uuid(vector["owner"]), startDate: date(vector["start"]),
                                  timeZone: Challenge.canonicalTimeZone(vector["timeZone"] as! String)!)
        for (index, step) in (vector["steps"] as! [[String: Any]]).enumerated() {
            switch step["op"] as! String {
            case "record":
                let action = try JSONDecoder().decode(
                    Challenge.Action.self, from: JSONSerialization.data(withJSONObject: step["action"]!))
                let result = try challenge.record(action, on: date(step["on"]), at: date(step["at"]), id: uuid(step["id"]))
                #expect(result == uuid(step["id"]), "\(name), step \(index + 1)")
            case "progress":
                let progress = challenge.progress(asOf: date(step["asOf"]))
                let actual = json(progress)
                #expect(Set(actual.keys) == Set(step.keys).subtracting(["op", "asOf"]), "\(name), step \(index + 1)")
                for (key, value) in actual {
                    #expect(canonical(value) == canonical(step[key]), "\(name), step \(index + 1), as of \(step["asOf"]!): \(key)")
                }
                // The map marks each badge on the day it was earned, and holds the strip.
                #expect(progress.days.compactMap(\.earnedBadge) == progress.badges.map(\.milestone), "\(name), step \(index + 1)")
                #expect(progress.days.filter { $0.earnedBadge != nil }.map(\.number) == progress.badges.map(\.day),
                        "\(name), step \(index + 1)")
                for day in progress.week where day.number <= progress.days.count {
                    #expect(progress.days[day.number - 1] == day, "\(name), step \(index + 1)")
                }
                checks += 1
            default:
                Issue.record("Unknown op \(step["op"]!) in \(name)")
            }
        }
    }
    #expect(checks > 100)
}

@Test func progressConstantsAndSmallRulesMatchChallengeCore() {
    let constants = vectors()["constants"] as! [String: Any]
    #expect(constants["length"] as? Int == Progress.length)
    #expect(constants["milestones"] as? [Int] == Progress.milestones)
    #expect(constants["comebackRun"] as? Int == Progress.comebackRun)
    #expect(constants["dropsPerRequirement"] as? Int == Progress.dropsPerRequirement)
    #expect(constants["completeDayBonus"] as? Int == Progress.completeDayBonus)
    #expect(constants["dayEndings"] as? Int == Progress.dayEndings)
    #expect(canonical(constants["stages"]) == canonical(Progress.Stage.allCases.map { stage -> [String: Any] in
        ["name": stage.rawValue, "firstDay": stage.days.lowerBound, "lastDay": stage.days.upperBound]
    }))
    for entry in list("levels") {
        let drops = entry["drops"] as! Int
        #expect(canonical(json(Progress.Level(drops: drops)).merging(["drops": drops]) { $1 }) == canonical(entry), "\(drops) drops")
    }
    for entry in list("weekStarts") {
        #expect(Challenge.weekStart(forDay: entry["day"] as! Int) == entry["start"] as! Int, "day \(entry["day"]!)")
    }
    for entry in list("stages") {
        let day = entry["day"] as! Int
        #expect(canonical(json(Progress.Stage(day: day)).merging(["day": day]) { $1 }) == canonical(entry), "day \(day)")
    }
    for entry in list("dayEndings") {
        let challenge = Challenge(ownerID: uuid(entry["owner"]), startDate: date(entry["start"]),
                                  timeZone: Challenge.canonicalTimeZone(entry["timeZone"] as! String)!)
        let endings = entry["endings"] as! [Int]
        #expect((1...endings.count).map(challenge.dayEnding) == endings, "\(entry["owner"]!) from \(entry["start"]!)")
    }
}
