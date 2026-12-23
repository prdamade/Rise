import Foundation

// swiftc Rise/Logic/*.swift Tests/Logic/main.swift -o /tmp/logic && /tmp/logic
var checks = 0
func check(_ ok: Bool, _ name: String, line: Int = #line) {
    checks += 1
    guard ok else { print("FAILED line \(line): \(name)"); exit(1) }
}

var cal = Calendar(identifier: .gregorian)
cal.timeZone = TimeZone(identifier: "America/Chicago")!
func at(_ mo: Int, _ d: Int, _ h: Int, _ m: Int = 0, _ s: Int = 0, year: Int = 2026) -> Date {
    cal.date(from: DateComponents(year: year, month: mo, day: d, hour: h, minute: m, second: s))!
}
let id = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
let other = UUID(uuidString: "99999999-2222-3333-4444-555555555555")!
let everyDay = [1, 2, 3, 4, 5, 6, 7]
func plan(_ items: [RingPlanner.Item], _ now: Date, vacation: Date? = nil, sleep: Date? = nil, extras: [FireEvent] = [],
          previous: [FireEvent] = [], limits: RingPlanner.Limits = .system, done: Set<Date> = []) -> [FireEvent] {
    RingPlanner.plan(items, now: now, vacationUntil: vacation, sleepStart: sleep, extras: extras, previous: previous,
                     limits: limits, isDone: { _, d in done.contains(d) }, calendar: cal)
}
func mains(_ e: [FireEvent]) -> [Date] { e.filter { $0.kind == .main }.map(\.date) }
func chain(_ e: [FireEvent]) -> [Date] { e.filter { $0.kind == .followUp }.map(\.date) }

// Repeating alarm: one endless system alarm plus three follow-ups.
let daily = RingPlanner.Item(id: id, repeatDays: everyDay)
let night = at(6, 1, 22)
var p = plan([daily], night)
check(Set(p.filter { $0.kind == .main }.map(\.systemID)) == [id], "daily alarm uses one repeating system alarm")
check(mains(p).first == at(6, 2, 7), "next ring is tomorrow at 7")
check(chain(p) == [at(6, 2, 7, 3), at(6, 2, 7, 7), at(6, 2, 7, 12)], "follow-ups at 3, 7 and 12 minutes")
check(plan([daily], night) == p, "planning twice gives the same rings")
check(Set(p.map(\.id)).count == p.count, "ring IDs are unique")

// The app never opened: follow-ups stay booked after the main ring was silenced.
p = plan([daily], at(6, 2, 7, 1), previous: p)
check(chain(p).prefix(3) == [at(6, 2, 7, 3), at(6, 2, 7, 7), at(6, 2, 7, 12)], "follow-ups survive a sync during the ring")
check(mains(p).first == at(6, 3, 7), "tomorrow is still booked")
p = plan([daily], at(6, 2, 7, 5), previous: p)
check(chain(p).first == at(6, 2, 7, 7), "remaining follow-ups survive")
// Mission finished: today's follow-ups go, tomorrow's stay.
p = plan([daily], at(6, 2, 7, 6), previous: p, done: [at(6, 2, 7)])
check(chain(p) == [at(6, 3, 7, 3), at(6, 3, 7, 7), at(6, 3, 7, 12)], "finishing cancels today's follow-ups")

// No mission means no follow-ups.
check(chain(plan([.init(id: id, repeatDays: everyDay, hasMissions: false)], night)).isEmpty, "no follow-ups without a mission")

// Snooze replaces the first chain and brings its own.
var before = plan([daily], night)
let snooze = FireEvent(stable: .snooze, alarmID: id, date: at(6, 2, 7, 9), occurrence: at(6, 2, 7), snoozes: 1)
p = plan([daily], at(6, 2, 7, 4), extras: [snooze], previous: before)
check(chain(p).filter { $0 < at(6, 3, 0) } == [at(6, 2, 7, 12), at(6, 2, 7, 16), at(6, 2, 7, 21)], "snooze has its own follow-ups")
check(p.first?.kind == .snooze, "nothing rings before the snooze ends")
p = plan([daily], at(6, 2, 7, 11), extras: [], previous: p)
check(chain(p).filter { $0 < at(6, 3, 0) } == [at(6, 2, 7, 12), at(6, 2, 7, 16), at(6, 2, 7, 21)], "snooze follow-ups survive")

// Exceptions use fixed dates.
var skip = daily; skip.skipUntil = at(6, 2, 7)
p = plan([skip], night)
check(p.allSatisfy { $0.weekly != true } && mains(p).first == at(6, 3, 7), "skip next uses fixed dates")
check(mains(p).count == 9, "nine more days are booked after a skip")
check(plan([skip], at(6, 2, 8)).contains { $0.weekly == true }, "goes back to repeating after the skipped day")
p = plan([daily], night, vacation: at(6, 10, 0))
check(mains(p).first == at(6, 10, 7) && p.allSatisfy { $0.weekly != true }, "vacation starts again on the chosen day")
p = plan([daily], at(6, 2, 6, 55))
check(mains(p).first == at(6, 2, 7) && p.allSatisfy { $0.weekly != true }, "a close alarm uses fixed dates")
p = plan([daily], at(6, 2, 6), done: [at(6, 2, 7)])
check(mains(p).first == at(6, 3, 7), "woke early: today does not ring again")

// One-time and quick alarms.
let once = RingPlanner.Item(id: id)
p = plan([once], night)
check(mains(p) == [at(6, 2, 7)] && p[0].weekly != true, "one-time alarm rings once")
p = plan([once], at(6, 2, 7, 1), previous: p)
check(mains(p).isEmpty && chain(p).count == 3, "one-time alarm does not roll over while ringing")
let quick = RingPlanner.Item(id: id, fireDate: at(6, 1, 22, 7, 30), hasMissions: false)
check(mains(plan([quick], night)) == [at(6, 1, 22, 7, 30)], "quick alarm keeps its seconds")
check(plan([quick], at(6, 1, 23)).isEmpty, "quick alarm never repeats")

// Wake-up check rings even when a one-time alarm is already off.
var off = once; off.isEnabled = false
let recheck = FireEvent(stable: .recheck, alarmID: id, date: at(6, 2, 7, 10), occurrence: at(6, 2, 7, 10))
check(plan([off], at(6, 2, 7, 5), extras: [recheck]).map(\.kind) == [.recheck, .followUp, .followUp, .followUp], "recheck works on a finished one-time alarm")
check(plan([], at(6, 2, 7, 5), extras: [recheck]).isEmpty, "deleting the alarm removes its rings")

// Limits.
let many = (0..<30).map { RingPlanner.Item(id: UUID(), hour: 5 + $0 / 12, minute: $0 * 5 % 60, repeatDays: everyDay, skipUntil: at(6, 2, 12)) }
p = plan(many, night)
check(Set(p.map(\.systemID)).count <= 40 && chain(p).count == 12, "never more than 40 rings or 12 follow-ups")
p = plan(many, night, limits: .notifications)
check(p.count <= 8 && p.allSatisfy { $0.weekly != true }, "notification mode stays under the iOS limit")

// Smart wake rings early, and the real alarm still follows.
var smart = daily; smart.smartWindow = 45
p = plan([smart], at(6, 1, 23), sleep: at(6, 1, 22, 50))
check(p.contains { $0.kind == .smart && $0.date < at(6, 2, 7) && $0.date >= at(6, 2, 6, 15) }, "smart ring inside the window")
check(mains(p).first == at(6, 2, 7), "real alarm still booked")

// Daylight saving: 2:30 does not exist on March 8, 2026 in Chicago.
let dst = Occurrences.next(hour: 2, minute: 30, repeatDays: everyDay, after: at(3, 7, 12), count: 3, calendar: cal)
check(dst.count == 3 && cal.component(.day, from: dst[0]) == 8 && cal.component(.day, from: dst[1]) == 9, "spring forward still rings each day")
let fall = Occurrences.next(hour: 1, minute: 30, repeatDays: everyDay, after: at(10, 31, 12), count: 2, calendar: cal)
check(cal.component(.day, from: fall[0]) == 1 && cal.component(.day, from: fall[1]) == 2, "fall back rings once")
check(Occurrences.next(hour: 7, minute: 0, repeatDays: [2], after: night, count: 10, calendar: cal).count == 10, "weekly alarm finds ten dates")

// Rings saved by the old version still load.
let old = #"[{"id":"11111111-2222-3333-4444-555555555555","alarmID":"11111111-2222-3333-4444-555555555555","date":0,"kind":"main","occurrence":0,"snoozes":0}]"#
check((try? JSONDecoder().decode([FireEvent].self, from: Data(old.utf8)))?.count == 1, "old saved rings decode")

// Unanswered rings.
before = plan([daily], night)
check(RingPlanner.unanswered(before, now: at(6, 2, 7, 1), planned: [], isDone: { _, _ in false }).map(\.kind) == [.main], "unanswered ring is remembered")

// Wake-up check.
let wc = WakeCheck(alarmID: id, recordID: nil, label: "Work", due: at(6, 2, 7, 5))
check(wc.state(at: at(6, 2, 7, 4)) == .waiting && wc.state(at: at(6, 2, 7, 5, 30)) == .asking, "check asks when due")
check(wc.secondsLeft(at: wc.due) == 100 && wc.state(at: wc.deadline) == .missed, "100 seconds to answer")
check(WakeCheck.matches("  My feet are on THE floor. ", WakeCheck.phrases[0]) && !WakeCheck.matches("my feet", WakeCheck.phrases[0]), "phrase match")

// Edit lock.
check(EditLock.isLocked(minutes: 30, nextRing: at(6, 2, 7), hasMissions: true, now: at(6, 2, 6, 40)), "locked 20 minutes before")
check(!EditLock.isLocked(minutes: 30, nextRing: at(6, 2, 7), hasMissions: true, now: at(6, 2, 6, 20)), "open 40 minutes before")
check(!EditLock.isLocked(minutes: 0, nextRing: at(6, 2, 7), hasMissions: true, now: at(6, 2, 6, 59)), "off means never locked")

// Random sound.
let sounds = (0..<9).map { "s\($0)" }
let picks = (1...27).map { SoundChoice.pick(from: sounds, alarmID: id, date: at(6, $0, 7), calendar: cal)! }
check(zip(picks, picks.dropFirst()).allSatisfy { $0 != $1 } && Set(picks).count == 9, "never the same sound two days running")
check(SoundChoice.pick(from: [], alarmID: id, date: night) == nil, "no sounds, no pick")

// Loudness.
func rms(_ x: [Float]) -> Float { sqrt(x.reduce(0) { $0 + $1 * $1 } / Float(x.count)) }
let tone = (0..<22_050).map { i in Float(sin(Double(i) * 0.12)) * (i % 4000 < 900 ? 0.8 : 0.08) }
let loud = LoudnessBoost.process(tone, sampleRate: 22_050)
check(rms(loud) > rms(tone) * 1.5 && loud.allSatisfy { abs($0) <= 1 }, "boost is louder and never clips")
check(LoudnessBoost.process([0, 0, 0], sampleRate: 22_050) == [0, 0, 0], "silence stays silent")

// Odd tile.
var rng = SystemRandomNumberGenerator()
for level in 0...3 { for _ in 0..<50 { let b = OddTileBoard.make(level: level, using: &rng); check(b.odd < b.side * b.side, "tile on the board") } }

// Sleep score.
let usual = [at(6, 1, 23), at(6, 2, 23, 10), at(6, 3, 22, 50)]
let great = SleepScore.make(hours: 8, goal: 8, start: at(6, 4, 23), recentStarts: usual, snoreShare: 0, snoozes: 0, calendar: cal)!
let poor = SleepScore.make(hours: 5, goal: 8, start: at(6, 5, 2), recentStarts: usual, snoreShare: 0.4, snoozes: 3, calendar: cal)!
check(great.total == 100, "a full regular night scores 100")
check(poor.total < 45 && poor.total >= 0, "a short late night scores low")
check(SleepScore.make(hours: 8, goal: 8, start: night, recentStarts: [], snoreShare: nil, snoozes: nil)!.total == 100, "missing data is not a penalty")
check(SleepScore.make(hours: 0.5, goal: 8, start: night, recentStarts: [], snoreShare: nil, snoozes: nil) == nil, "a nap gets no score")

// Sound gate: quiet room, three snores, then steady rain.
func run(_ levels: [Double]) -> Int {
    var g = SoundGate(), opens = 0
    for l in levels where g.feed(level: l, seconds: 0.1) == .open { opens += 1 }
    return opens
}
let quiet = [Double](repeating: -62, count: 600), snore = [Double](repeating: -34, count: 12)
check(run(quiet) == 0, "a quiet room records nothing")
check(run(quiet + snore + quiet + snore + quiet + snore + quiet) == 3, "three separate sounds, three clips")
check(run([Double](repeating: -35, count: 6000)) == 0, "steady rain from the start is background")
check(run(quiet + [Double](repeating: -35, count: 18_000)) < 25, "rain that starts later becomes background")
check(run([.nan, -.infinity] + quiet) == 0, "bad readings are ignored")

print("Logic checks passed (\(checks))")
