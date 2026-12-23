import Foundation

/// A 0 to 100 summary of a night from times and optional snoring. A personal estimate, not a sleep-stage measurement.
struct SleepScore: Equatable {
    struct Part: Equatable, Identifiable {
        let title: String
        let points: Int
        let of: Int
        let detail: String
        var id: String { title }
    }
    let total: Int
    let parts: [Part]

    /// - recentStarts: bedtimes of earlier nights, for regularity. Needs 3.
    /// - snoreShare: snoring as a share of the recorded night. nil when nothing was recorded.
    static func make(hours: Double, goal: Double, start: Date, recentStarts: [Date], snoreShare: Double?,
                     snoozes: Int?, calendar: Calendar = .current) -> SleepScore? {
        guard hours >= 1, goal > 0 else { return nil }
        var parts: [Part] = []
        let ratio = hours / goal
        // Full marks from 95% to 115% of the goal. Oversleeping costs a little.
        let duration: Double = ratio < 0.95 ? max(0, (ratio - 0.4) / 0.55) : (ratio <= 1.15 ? 1 : max(0.7, 1 - (ratio - 1.15)))
        parts.append(Part(title: "Time asleep", points: Int((duration * 60).rounded()), of: 60,
                          detail: String(format: "%.1f of %.1f hours", hours, goal)))
        if recentStarts.count >= 3 {
            let usual = recentStarts.map { minutesFromNoon($0, calendar) }.reduce(0, +) / Double(recentStarts.count)
            let off = abs(minutesFromNoon(start, calendar) - usual)
            parts.append(Part(title: "Regular bedtime", points: Int((max(0, 1 - max(0, off - 15) / 105) * 20).rounded()), of: 20,
                              detail: off < 15 ? "Close to your usual time" : "\(Int(off)) min from your usual time"))
        }
        if let snoreShare {
            parts.append(Part(title: "Quiet night", points: Int((max(0, 1 - snoreShare / 0.4) * 10).rounded()), of: 10,
                              detail: snoreShare < 0.01 ? "Almost no snoring heard" : "Snoring in \(Int((snoreShare * 100).rounded()))% of the night"))
        }
        if let snoozes {
            parts.append(Part(title: "Up on time", points: max(0, 10 - snoozes * 4), of: 10,
                              detail: snoozes == 0 ? "No snooze" : "\(snoozes) snooze\(snoozes == 1 ? "" : "s")"))
        }
        // Missing parts do not count against you.
        let got = parts.reduce(0) { $0 + $1.points }, possible = parts.reduce(0) { $0 + $1.of }
        return SleepScore(total: Int((Double(got) / Double(possible) * 100).rounded()), parts: parts)
    }

    private static func minutesFromNoon(_ date: Date, _ calendar: Calendar) -> Double {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        let m = Double((c.hour ?? 0) * 60 + (c.minute ?? 0)) - 720
        return m < 0 ? m + 1440 : m
    }
}

/// Opens when the room gets clearly louder than its own background, and closes after a quiet spell.
/// Steady sleep sounds become part of the background.
struct SoundGate {
    enum Change: Equatable { case none, open, close }
    private(set) var floor: Double = -50
    private(set) var isOpen = false
    private var quiet: Double = 0
    private var length: Double = 0
    private var heard: Double = 0
    let rise: Double
    let hold: Double
    let maxLength: Double

    init(rise: Double = 9, hold: Double = 4, maxLength: Double = 25) {
        self.rise = rise; self.hold = hold; self.maxLength = maxLength
    }

    /// - level: decibels relative to full scale. - seconds: length of this reading.
    mutating func feed(level raw: Double, seconds: Double) -> Change {
        let level = raw.isFinite ? max(-90, min(0, raw)) : -90
        heard += seconds
        // Follow quiet quickly and loud slowly, so a snore does not become the new background.
        let speed = heard <= 10 ? 2 : (level < floor ? 1.5 : (isOpen ? 90 : 20))
        floor += (level - floor) * min(1, seconds / speed)
        // Learn the room before opening.
        guard heard > 10 else { return .none }
        let loud = level > max(floor + rise, -52)
        if !isOpen {
            guard loud else { return .none }
            isOpen = true; quiet = 0; length = 0
            return .open
        }
        length += seconds
        quiet = loud ? 0 : quiet + seconds
        if quiet >= hold || length >= maxLength { isOpen = false; return .close }
        return .none
    }
}
