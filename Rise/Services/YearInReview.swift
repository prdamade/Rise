import Foundation

/// Value snapshots keep calendar math independent of the database and the UI.
struct RiseHistory {
    struct Wake {
        let scheduled: Date
        let dismissed: Date?
        let won: Bool
        let snoozes: Int
        let missionSeconds: Double
        let missions: [String]
    }

    struct Span {
        let start: Date
        let end: Date
        var sound: String = ""
    }

    struct Badge: Identifiable {
        let id: String
        let title: String
        let detail: String
        let icon: String
        let earned: Date?
        var unlocked: Bool { earned != nil }
    }

    let calendar: Calendar
    let wakes: [Wake]
    let sleep: [Span]
    let listening: [Span]
    let badges: [Badge]
    let now: Date

    init(wakes: [Wake], sleep: [Span], listening: [Span], missionCount: Int,
         now: Date = Date(), calendar: Calendar = .current) {
        self.calendar = calendar
        self.now = now
        self.wakes = wakes.filter { $0.scheduled <= now }.sorted { $0.scheduled < $1.scheduled }
        self.sleep = sleep.filter { $0.start < $0.end && $0.end <= now }
        self.listening = listening.filter { $0.start < $0.end && $0.start < now }

        // Record the first unlock across all years, including streaks crossing New Year.
        var dates: [String: Date] = [:]
        var streak = 0, wins = 0, clean = 0
        var types = Set<String>()
        for wake in self.wakes {
            if !wake.won { streak = 0; continue }
            let date = wake.dismissed ?? wake.scheduled
            streak += 1
            wins += 1
            types.formUnion(wake.missions)
            if wake.snoozes == 0 { clean += 1 }
            func award(_ name: String, _ qualifies: Bool) {
                if qualifies && dates[name] == nil { dates[name] = date }
            }
            award("first", wins == 1)
            award("s3", streak == 3)
            award("s7", streak == 7)
            award("s30", streak == 30)
            award("w50", wins == 50)
            award("w100", wins == 100)
            award("early", wake.dismissed != nil && calendar.component(.hour, from: date) < 6)
            award("fast", wake.missionSeconds > 0 && wake.missionSeconds < 30)
            award("nosnooze", clean == 10)
            award("variety", types.count >= 5)
            award("all", types.count >= missionCount)
        }
        var nights = Set<Date>()
        for span in self.sleep.sorted(by: { $0.end < $1.end }) {
            nights.insert(calendar.startOfDay(for: span.end))
            if nights.count == 7 { dates["sleep"] = span.end; break }
        }
        func badge(_ id: String, _ title: String, _ detail: String, _ icon: String) -> Badge {
            Badge(id: id, title: title, detail: detail, icon: icon, earned: dates[id])
        }
        badges = [
            badge("first", "First Light", "Finish your first alarm", "sunrise.fill"),
            badge("s3", "Warming Up", "3 wake-ups in a row", "flame"),
            badge("s7", "On Fire", "7 in a row", "flame.fill"),
            badge("s30", "Unstoppable", "30 in a row", "bolt.fill"),
            badge("w50", "Half Century", "50 wake-ups", "50.circle.fill"),
            badge("w100", "Centurion", "100 wake-ups", "star.circle.fill"),
            badge("early", "Early Bird", "Up before 6 AM", "bird.fill"),
            badge("fast", "Quick Draw", "Mission under 30s", "hare.fill"),
            badge("nosnooze", "No Snooze Club", "10 wake-ups without snoozing", "hand.raised.fill"),
            badge("variety", "Explorer", "Complete 5 mission types", "map.fill"),
            badge("sleep", "Well Rested", "Log 7 nights of sleep", "bed.double.fill"),
            badge("all", "Completionist", "Complete all \(missionCount) mission types", "crown.fill")
        ]
    }

    var currentYear: Int { calendar.component(.year, from: now) }

    var years: [Int] {
        var result: Set<Int> = [currentYear]
        for wake in wakes { result.insert(calendar.component(.year, from: wake.scheduled)) }
        for badge in badges {
            if let date = badge.earned { result.insert(calendar.component(.year, from: date)) }
        }
        for span in sleep + listening {
            let first = calendar.component(.year, from: span.start)
            let last = calendar.component(.year, from: min(now, span.end).addingTimeInterval(-0.000001))
            if first <= last { result.formUnion(first...last) }
        }
        return result.sorted(by: >)
    }

    var featuredYear: Int {
        if calendar.component(.month, from: now) == 1, years.contains(currentYear - 1) {
            return currentYear - 1
        }
        return currentYear
    }

    struct Recap {
        let year: Int
        let sleepTime: TimeInterval
        let snoozedAlarms: Int
        let snoozes: Int
        let alarmCount: Int
        let wakeUps: Int
        let soundTime: TimeInterval
        let favorite: String?
        let favoriteTime: TimeInterval
        let awards: [Badge]
    }

    func recap(for year: Int) -> Recap {
        let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1))!
        let end = calendar.date(byAdding: .year, value: 1, to: start)!
        let window = start..<end
        let alarms = wakes.filter { window.contains($0.scheduled) }
        let sounds = Dictionary(grouping: listening, by: \.sound)

        // Clip at local midnight and merge overlaps (for example Health and manual sleep).
        func duration(_ spans: [Span]) -> TimeInterval {
            var total = 0.0
            var through = start
            for span in spans.sorted(by: { $0.start < $1.start }) {
                let lower = max(through, span.start)
                let upper = min(now, end, span.end)
                if upper > lower {
                    total += upper.timeIntervalSince(lower)
                    through = upper
                }
            }
            return total
        }
        let times = sounds.mapValues(duration).filter { $0.value > 0 }
        let favorite = times.keys.sorted().max { times[$0, default: 0] < times[$1, default: 0] }
        return Recap(
            year: year, sleepTime: duration(sleep),
            snoozedAlarms: alarms.filter { $0.snoozes > 0 }.count,
            snoozes: alarms.reduce(0) { $0 + max(0, $1.snoozes) },
            alarmCount: alarms.count, wakeUps: alarms.filter(\.won).count,
            soundTime: duration(listening), favorite: favorite, favoriteTime: times.values.max() ?? 0,
            awards: badges.filter { $0.earned.map { window.contains($0) } ?? false }
                .sorted { ($0.earned ?? now) < ($1.earned ?? now) }
        )
    }
}
