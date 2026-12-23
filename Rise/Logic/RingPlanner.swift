import Foundation

/// One concrete ring.
struct FireEvent: Codable, Hashable, Identifiable {
    enum Kind: String, Codable {
        case main, smart, snooze
        /// Returns if the app closes during a mission.
        case backup
        /// Booked together with another ring, in case that one is silenced without opening the app.
        case followUp
        /// Nobody answered the wake-up check.
        case recheck
    }
    var id: UUID = UUID()
    var alarmID: UUID
    var date: Date
    var kind: Kind
    /// The regular occurrence this ring belongs to (snoozes and backups point back to it).
    var occurrence: Date
    var snoozes: Int = 0
    /// Part of a repeating system alarm. Optional so rings saved by older versions still load.
    var weekly: Bool? = nil

    /// The ID iOS knows this ring by. A repeating alarm has one ID for all its dates.
    var systemID: UUID { weekly == true ? alarmID : id }

    init(id: UUID = UUID(), alarmID: UUID, date: Date, kind: Kind, occurrence: Date, snoozes: Int = 0, weekly: Bool? = nil) {
        self.id = id; self.alarmID = alarmID; self.date = date; self.kind = kind
        self.occurrence = occurrence; self.snoozes = snoozes; self.weekly = weekly
    }

    /// The same ring always gets the same ID, so booking it twice changes nothing.
    init(stable kind: Kind, alarmID: UUID, date: Date, occurrence: Date, snoozes: Int = 0, weekly: Bool? = nil) {
        self.init(id: FireEvent.stableID(alarmID, kind, date), alarmID: alarmID, date: date, kind: kind,
                  occurrence: occurrence, snoozes: snoozes, weekly: weekly)
    }

    static func stableID(_ alarmID: UUID, _ kind: Kind, _ date: Date) -> UUID {
        let text = "\(alarmID.uuidString)|\(kind.rawValue)|\(Int(date.timeIntervalSince1970))"
        func hash(_ seed: UInt64) -> UInt64 {
            text.utf8.reduce(seed) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
        }
        var bytes: [UInt8] = []
        for word in [hash(0xCBF2_9CE4_8422_2325), hash(0x8422_2325_CBF2_9CE4)] {
            for shift in stride(from: 56, through: 0, by: -8) { bytes.append(UInt8(truncatingIfNeeded: word >> UInt64(shift))) }
        }
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }
}

enum Occurrences {
    /// Next dates for a clock time, honoring weekdays (1 = Sunday). Handles DST and time zone changes.
    static func next(hour: Int, minute: Int, repeatDays: [Int], after start: Date, count: Int,
                     calendar: Calendar = .current) -> [Date] {
        var results: [Date] = []
        var cursor = start
        var comps = DateComponents()
        comps.hour = hour
        comps.minute = minute
        comps.second = 0
        for _ in 0..<max(8, count * 8) where results.count < count {
            guard let d = calendar.nextDate(after: cursor, matching: comps, matchingPolicy: .nextTime,
                                            repeatedTimePolicy: .first, direction: .forward) else { break }
            if repeatDays.isEmpty { return [d] }
            if repeatDays.contains(calendar.component(.weekday, from: d)) { results.append(d) }
            cursor = d
        }
        return results
    }
}

/// Decides every ring that should be booked. Pure, so it can be tested without an iPhone.
enum RingPlanner {
    /// What the planner needs to know about an alarm.
    struct Item {
        var id: UUID
        var isEnabled = true
        var hour = 7
        var minute = 0
        var repeatDays: [Int] = []
        /// Exact time for a quick alarm.
        var fireDate: Date? = nil
        var skipUntil: Date? = nil
        var hasMissions = true
        /// Minutes before the alarm that smart wake may use. nil = off.
        var smartWindow: Int? = nil
    }

    struct Limits {
        var rings: Int
        var followUps: Int
        var weekly: Bool
        /// iOS allows 64 pending notifications and each ring uses 7.
        static let notifications = Limits(rings: 8, followUps: 2, weekly: false)
        /// Apple advises against long chains of alarms, so follow-ups stay few.
        static let system = Limits(rings: 40, followUps: 12, weekly: true)
    }

    static let followUpOffsets: [TimeInterval] = [180, 420, 720]
    static let fixedAhead = 10
    static let trackedAhead = 7
    /// A repeating system alarm set too close to its time can land on the next day.
    static let weeklyNeeds: TimeInterval = 600

    static func plan(_ items: [Item], now: Date, vacationUntil: Date? = nil, sleepStart: Date? = nil,
                     extras: [FireEvent] = [], previous: [FireEvent] = [], limits: Limits = .system,
                     isDone: (UUID, Date) -> Bool = { _, _ in false }, calendar: Calendar = .current) -> [FireEvent] {
        var rings: [FireEvent] = []
        var chains: [FireEvent] = []
        let paused = vacationUntil.map { $0 > now } ?? false

        for item in items where item.isEnabled {
            var dates: [Date]
            var weekly = false
            if let exact = item.fireDate {
                dates = exact > now && !isDone(item.id, exact) ? [exact] : []
            } else if item.repeatDays.isEmpty {
                // A one-time alarm that just rang must not roll over to tomorrow.
                let ringing = (previous + extras).contains {
                    $0.alarmID == item.id && $0.occurrence <= now && now.timeIntervalSince($0.occurrence) < 86_400
                        && !isDone(item.id, $0.occurrence)
                }
                dates = ringing ? [] : Occurrences.next(hour: item.hour, minute: item.minute, repeatDays: [],
                                                        after: paused ? vacationUntil! : now, count: 1, calendar: calendar)
                dates.removeAll { isDone(item.id, $0) }
            } else {
                let all = Occurrences.next(hour: item.hour, minute: item.minute, repeatDays: item.repeatDays,
                                           after: paused ? vacationUntil! : now, count: fixedAhead, calendar: calendar)
                dates = all.filter { date in !(item.skipUntil.map { date <= $0 } ?? false) && !isDone(item.id, date) }
                weekly = limits.weekly && !paused && dates == all
                    && (all.first.map { $0.timeIntervalSince(now) >= weeklyNeeds } ?? false)
                if weekly { dates = Array(dates.prefix(trackedAhead)) }
            }
            for date in dates {
                rings.append(FireEvent(stable: .main, alarmID: item.id, date: date, occurrence: date, weekly: weekly ? true : nil))
            }
            guard let first = dates.first else { continue }
            if let window = item.smartWindow, let sleepStart,
               let early = SmartWake.suggestedTime(sleepStart: sleepStart, alarm: first, windowMinutes: window), early > now {
                rings.append(FireEvent(stable: .smart, alarmID: item.id, date: early, occurrence: first))
            }
            if item.hasMissions { chains += followUps(after: first, alarmID: item.id, occurrence: first) }
        }

        let known = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for extra in extras where extra.date > now.addingTimeInterval(-60) {
            guard let item = known[extra.alarmID] else { continue }
            rings.append(extra)
            if item.hasMissions {
                chains += followUps(after: extra.date, alarmID: extra.alarmID, occurrence: extra.occurrence, snoozes: extra.snoozes)
            }
        }
        // Follow-ups of a ring that already started stay booked until its mission is finished.
        for old in previous where old.kind == .followUp && old.occurrence <= now {
            guard known[old.alarmID] != nil, !isDone(old.alarmID, old.occurrence),
                  !extras.contains(where: { $0.alarmID == old.alarmID && $0.occurrence == old.occurrence && $0.date > now.addingTimeInterval(-60) })
            else { continue }
            chains.append(old)
        }

        chains = Array(unique(chains.filter { $0.date > now }).prefix(limits.followUps))
        var used = Set<UUID>()
        var kept: [FireEvent] = []
        for ring in unique(rings) {
            if used.contains(ring.systemID) { kept.append(ring); continue }
            guard used.count < limits.rings - chains.count else { continue }
            used.insert(ring.systemID)
            kept.append(ring)
        }
        return unique(kept + chains)
    }

    static func followUps(after date: Date, alarmID: UUID, occurrence: Date, snoozes: Int = 0) -> [FireEvent] {
        followUpOffsets.map {
            FireEvent(stable: .followUp, alarmID: alarmID, date: date.addingTimeInterval($0), occurrence: occurrence, snoozes: snoozes)
        }
    }

    /// Rings that went off and were never answered, so the app can reopen the mission or log a miss.
    static func unanswered(_ previous: [FireEvent], now: Date, planned: [FireEvent], isDone: (UUID, Date) -> Bool) -> [FireEvent] {
        let ids = Set(planned.map(\.id))
        return previous.filter {
            $0.date <= now && now.timeIntervalSince($0.date) < 86_400 && !ids.contains($0.id) && !isDone($0.alarmID, $0.occurrence)
        }
    }

    private static func unique(_ events: [FireEvent]) -> [FireEvent] {
        var seen = Set<UUID>()
        return events.sorted { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }.filter { seen.insert($0.id).inserted }
    }
}

/// Smart wake estimate. Without a sensor that measures sleep stages, this uses ~90 minute
/// sleep cycles counted from when you started sleep tracking. It is an estimate, not a measurement.
enum SmartWake {
    static let fallAsleepMinutes: Double = 15
    static let cycleMinutes: Double = 90

    static func suggestedTime(sleepStart: Date, alarm: Date, windowMinutes: Int) -> Date? {
        let windowStart = alarm.addingTimeInterval(-Double(windowMinutes) * 60)
        guard windowStart > sleepStart else { return nil }
        let asleep = sleepStart.addingTimeInterval(fallAsleepMinutes * 60)
        var best: Date?
        var t = asleep
        while t < alarm {
            if t >= windowStart { best = t }
            t = t.addingTimeInterval(cycleMinutes * 60)
        }
        // Only ring early if a cycle ends inside the window, and not within 3 minutes of the real alarm.
        guard let b = best, alarm.timeIntervalSince(b) > 180 else { return nil }
        return b
    }
}
