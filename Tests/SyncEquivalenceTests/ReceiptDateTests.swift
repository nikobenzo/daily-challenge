import Foundation
import Testing
@testable import ChallengeCore
@testable import ReferenceCore

// When the server says it received an entry. The code at c419efb made a date parser for every
// entry of every sync. However today's code reads these texts, it must read every one of them the
// same way, the ones no server would send included.

private let owner = UUID(uuidString: "6F1C2A43-0B55-4B5E-9F3D-2C1A7E9B4D10")!
private let challengeID = UUID(uuidString: "0A0B0C0D-0102-0304-0506-0708090A0B0C")!
private let entryID = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
private let day = Date(timeIntervalSince1970: 1_791_417_600)

private func pair(_ text: String?, recordedAt: Date = day) -> (new: NewEvent, old: OldEvent) {
    let spec = ActivitySpec(id: entryID, day: day, recordedAt: recordedAt, action: .pour(450), undone: nil, deviceID: "device")
    return (NewEvent(ownerID: owner, challengeID: challengeID, activity: spec.new, receivedAt: text),
            OldEvent(ownerID: owner, challengeID: challengeID, activity: spec.old, receivedAt: text))
}

private func two(_ value: Int) -> String { String(format: "%02d", value) }

/// Texts a server sends, texts another server might, and texts that are wrong in every way that
/// could be thought of. Seeded: the same list on every run.
func receiptTexts(seed: UInt64, count: Int) -> [String] {
    var rng = Random(seed)
    let zones = ["+00:00", "Z", "z", "-05:00", "+05:30", "+0530", "+05", "", " +00:00", "+24:00", "+99:99", "UTC", "GMT",
                 "+00:00:00", "-00:00", "+1", "+001", "Z ", "ZZ", "+-01:00", "−01:00"]
    let separators = ["T", "T", "T", "t", " ", "_", ""]
    func canonical(_ rng: inout Random) -> String {
        let year = rng.pick([2024, 2025, 2026, 2026, 2026, 2027, 2030, 1970, 1969, 2000, 2038, 2100, 9999, 1, 0, 10_000])
        let month = rng.chance(0.03) ? rng.pick([0, 13, 99]) : rng.int(1...12)
        let dayOfMonth = rng.chance(0.05) ? rng.pick([0, 29, 30, 31, 32]) : rng.int(1...28)
        let hour = rng.chance(0.03) ? rng.pick([24, 25, 99]) : rng.int(0...23)
        let minute = rng.chance(0.03) ? rng.pick([60, 61, 99]) : rng.int(0...59)
        let second = rng.chance(0.03) ? rng.pick([60, 61, 99]) : rng.int(0...59)
        let digits = rng.chance(0.6) ? 6 : rng.pick([0, 1, 2, 3, 4, 5, 7, 9, 12, 30])
        var fraction = ""
        if digits > 0 { fraction = "." + (0..<digits).map { _ in String(rng.int(0...9)) }.joined() }
        if rng.chance(0.02) { fraction = "." }
        if rng.chance(0.02) { fraction = "," + String(rng.int(0...999)) }
        let zone = rng.chance(0.6) ? "+00:00" : rng.pick(zones)
        let separator = rng.chance(0.85) ? "T" : rng.pick(separators)
        let yearText = year < 0 ? "-0001" : String(format: "%04d", year)
        return "\(yearText)-\(two(month))-\(two(dayOfMonth))\(separator)\(two(hour)):\(two(minute)):\(two(second))\(fraction)\(zone)"
    }
    let oddities = ["", " ", "null", "0", "2026", "2026-10-09", "14:00:00Z", "20261009T140000Z", "2026-W41-5T14:00:00Z",
                    "2026-282T14:00:00Z", "2026-10-09T14:00Z", "2026-10-09T14Z", "2026-10-09T14:00:00", "2026-10-09 14:00:00+00",
                    "２０２６-10-09T14:00:00Z", "2026-10-09T14:00:00.٤٨٢Z", "2026-10-09T14:00:00Z\n", "\n2026-10-09T14:00:00Z",
                    " 2026-10-09T14:00:00Z", "2026-10-09T14:00:00Z ", "2026-10-09T14:00:00.482915+00:00 trailing",
                    "2026-02-29T00:00:00Z", "2024-02-29T00:00:00Z", "2026-02-30T00:00:00Z", "2026-12-31T23:59:60Z",
                    "2026-10-09T24:00:00Z", "+2026-10-09T14:00:00Z", "2026-10-09T14:00:00.482915+00:00",
                    "2026-10-09T14:00:00.482915Z", "2026-10-09T14:00:00.48291500000000000000000000001Z",
                    "2026-10-09T14:00:00.Z", "2026-10-09T14:00:00..5Z", "2026-10-09T14:00:00.5.5Z", "2026/10/09T14:00:00Z",
                    "2026-10-09T14.00.00Z", "2026-1-9T4:0:0Z", "0000-00-00T00:00:00Z", "9999-12-31T23:59:59.999999+00:00",
                    "1970-01-01T00:00:00Z", "1969-12-31T23:59:59.999999Z", "2026-10-09T14:00:00+00:00Z", "T", "Z", "🙂"]
    var texts = oddities
    let alphabet = Array("0123456789-:.TZ+ tz,_/")
    while texts.count < count {
        var text = canonical(&rng)
        // One in four is damaged: a character dropped, changed or added.
        if rng.chance(0.25), !text.isEmpty {
            var characters = Array(text)
            let at = rng.int(0...characters.count - 1)
            switch rng.int(0...2) {
            case 0: characters.remove(at: at)
            case 1: characters[at] = rng.pick(alphabet)
            default: characters.insert(rng.pick(alphabet), at: at)
            }
            text = String(characters)
        }
        texts.append(text)
    }
    return texts
}

@Test func everyReceiptTextIsReadAsBefore() {
    let texts = receiptTexts(seed: 1, count: 6_000)
    var read = 0, refused = 0
    for text in texts {
        let both = pair(text)
        let expected = both.old.receiptDate
        // Asked twice: the first answer is worked out, the second remembered.
        for _ in 0..<2 {
            let found = both.new.receiptDate
            #expect(found?.timeIntervalSinceReferenceDate.bitPattern == expected?.timeIntervalSinceReferenceDate.bitPattern,
                    "\(text.debugDescription): was \(String(describing: expected)), is \(String(describing: found))")
        }
        if expected == nil { refused += 1 } else { read += 1 }
    }
    // The list really holds both kinds, in number.
    #expect(read > 2_000)
    #expect(refused > 500)
    #expect(pair(nil).new.receiptDate == nil)
    #expect(pair(nil).old.receiptDate == nil)
}

@Test func theClockWarningFallsWhereItDid() {
    var rng = Random(2)
    for text in receiptTexts(seed: 3, count: 1_500) {
        guard let receipt = pair(text).old.receiptDate else {
            #expect(pair(text, recordedAt: day).new.hasClockWarning == pair(text, recordedAt: day).old.hasClockWarning)
            continue
        }
        // Exactly five minutes after receipt does not warn; a moment more does.
        for offset in [-86_400.0, -300, 0, 299.999, 300, 300.000_001, 300.001, 301, 86_400, Double(rng.int(-900...900))] {
            let both = pair(text, recordedAt: receipt.addingTimeInterval(offset))
            #expect(both.new.hasClockWarning == both.old.hasClockWarning, "\(text.debugDescription) \(offset)")
        }
    }
}

@Test func manyThreadsAskingAtOnceGetTheSameAnswers() {
    let texts = receiptTexts(seed: 4, count: 1_200)
    let expected = texts.map { pair($0).old.receiptDate }
    let wrong = Wrong()
    DispatchQueue.concurrentPerform(iterations: 8) { worker in
        for index in texts.indices {
            // Each worker starts somewhere else, so they meet on different texts.
            let at = (index + worker * 149) % texts.count
            if pair(texts[at]).new.receiptDate != expected[at] { wrong.note() }
        }
    }
    #expect(wrong.count == 0)
}

private final class Wrong: @unchecked Sendable {
    private let lock = NSLock()
    private var total = 0
    func note() { lock.lock(); total += 1; lock.unlock() }
    var count: Int { lock.lock(); defer { lock.unlock() }; return total }
}

// How often a text is read. These use a reader of their own: the shared one serves every test
// in the run at once.

@Test func aTextIsReadOnceHoweverOftenItIsAsked() {
    let reader = ReceiptDates()
    let texts = (0..<785).map { serverTime(day.addingTimeInterval(Double($0) * 61.000_123)) }
    for _ in 0..<3 {
        for text in texts { #expect(reader.date(text) == pair(text).old.receiptDate) }
    }
    #expect(reader.parses == 785)
    #expect(reader.remembered == 785)
    // A text that cannot be read is remembered as that, and not tried again.
    for _ in 0..<5 { #expect(reader.date("yesterday") == nil) }
    #expect(reader.parses == 786)
}

@Test func rememberingStopsGrowingAndStaysRight() {
    let reader = ReceiptDates(limit: 100)
    let texts = (0..<1_000).map { serverTime(day.addingTimeInterval(Double($0) * 0.5)) }
    for text in texts {
        #expect(reader.date(text) == pair(text).old.receiptDate)
        #expect(reader.remembered <= 100)
    }
    // The ones let go are read again, to the same answer.
    for text in texts.prefix(250) { #expect(reader.date(text) == pair(text).old.receiptDate) }
    #expect(reader.parses > 1_000)
    #expect(reader.remembered <= 100)
}

@Test func twoSpellingsOfOneCharacterNeverShareAnAnswer() {
    // "é" as one character and as "e" with an accent: equal as strings, different as bytes.
    // Whatever the old code made of each, the new code makes the same, in either order.
    let spellings = ["2026-10-09T14:00:00Z\u{301}", "2026-10-09T14:00:00\u{179}", "2026-10-09T14:00:00.5\u{E9}", "2026-10-09T14:00:00.5e\u{301}",
                     "2026-10-09T14:00:00Z", "2026-10-09T14:00:00\u{17B}", "2026-10-09T14:00:00Z\u{307}"]
    let reader = ReceiptDates()
    for order in [spellings, spellings.reversed(), spellings + spellings] {
        for text in order {
            #expect(reader.date(text)?.timeIntervalSinceReferenceDate.bitPattern
                    == pair(text).old.receiptDate?.timeIntervalSinceReferenceDate.bitPattern, "\(text.unicodeScalars.map(\.value))")
            #expect(pair(text).new.receiptDate?.timeIntervalSinceReferenceDate.bitPattern
                    == pair(text).old.receiptDate?.timeIntervalSinceReferenceDate.bitPattern)
        }
    }
}

@Test func onlyEnoughUnreadTextsAreWorthAnotherThread() {
    let reader = ReceiptDates()
    func events(_ range: Range<Int>) -> [NewEvent] {
        range.map { pair(serverTime(day.addingTimeInterval(Double($0) * 3.5))).new }
    }
    #expect(!reader.hasUnread(in: [], atLeast: 1))
    #expect(!reader.hasUnread(in: [pair(nil).new], atLeast: 1))
    #expect(reader.hasUnread(in: events(0..<20), atLeast: 20))
    #expect(!reader.hasUnread(in: events(0..<19), atLeast: 20))
    // Asking reads nothing.
    #expect(reader.parses == 0)
    for event in events(0..<15) { _ = reader.date(event.receivedAt!) }
    // 785 known texts and one new one, as after a tick: nothing worth the trip.
    #expect(!reader.hasUnread(in: events(0..<34), atLeast: 20))
    #expect(reader.hasUnread(in: events(0..<35), atLeast: 20))
    #expect(ChallengeCore.ChallengeEvent.unreadWorthAnotherThread == 20)
}
