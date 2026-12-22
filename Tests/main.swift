import Foundation

// Run with swiftc Rise/Services/YearInReview.swift Tests/main.swift -o /tmp/recap && /tmp/recap
var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}
func wake(_ date: Date, taps: Int = 0, won: Bool = true) -> RiseHistory.Wake {
    .init(scheduled: date, dismissed: won ? date : nil, won: won, snoozes: taps,
          missionSeconds: 45, missions: ["shake"])
}
let now = date(2026, 1, 15)
let boundary = date(2026, 1, 1)
let history = RiseHistory(
    wakes: [wake(boundary, taps: 3), wake(date(2025, 12, 30, 8)), wake(date(2025, 12, 31, 8)),
            wake(date(2026, 1, 3, 9), taps: 2, won: false), wake(date(2027, 1, 5))],
    sleep: [.init(start: date(2025, 12, 31, 22), end: date(2026, 1, 1, 7)),
            .init(start: date(2026, 1, 1, 4), end: date(2026, 1, 1, 8)),
            .init(start: now, end: boundary)],
    listening: [.init(start: boundary - 60, end: boundary + 90, sound: "rain"),
                .init(start: now - 10, end: now + 90, sound: "fan")],
    missionCount: 9, now: now, calendar: calendar)
let last = history.recap(for: 2025)
let current = history.recap(for: 2026)
precondition(history.years == [2026, 2025] && history.featuredYear == 2025)
precondition(last.sleepTime == 7200 && current.sleepTime == 28800)
precondition(last.soundTime == 60 && current.soundTime == 100)
precondition(current.favorite == "rain" && current.favoriteTime == 90)
precondition(current.snoozedAlarms == 2 && current.snoozes == 5)
precondition(current.wakeUps == 1 && current.alarmCount == 2)
precondition(last.awards.map(\.id) == ["first"])
precondition(Set(current.awards.map(\.id)) == ["s3", "early"])
let empty = history.recap(for: 2024)
precondition(empty.sleepTime == 0 && empty.soundTime == 0 && empty.favorite == nil)
precondition(empty.awards.isEmpty && empty.alarmCount == 0)

let nights: [RiseHistory.Span] = (8...14).map { day in
    .init(start: date(2026, 3, day, 1), end: date(2026, 3, day, 4))
}
let spring = RiseHistory(wakes: [], sleep: nights + [nights[0]], listening: [],
                         missionCount: 9, now: date(2026, 4, 1), calendar: calendar)
let march = spring.recap(for: 2026)
precondition(march.sleepTime == 20 * 3600) // One hour lost to daylight saving.
precondition(march.awards.first?.earned == nights.last?.end)
precondition(spring.featuredYear == 2026)
print("Year in Review checks passed")
