import Foundation

/// "Are you up?" a few minutes after an alarm was turned off.
struct WakeCheck: Codable, Hashable, Identifiable {
    enum State { case waiting, asking, missed }
    static let answerSeconds = 100
    /// The check stops repeating after this many rounds, so a phone left at home goes quiet.
    static let maxRounds = 5
    static let delays = [0, 1, 3, 5, 10, 15]

    var alarmID: UUID
    var recordID: UUID?
    var label: String
    /// When the question appears.
    var due: Date
    var round = 1

    var id: String { "\(alarmID.uuidString)|\(Int(due.timeIntervalSince1970))" }
    /// The alarm rings again at this time without an answer.
    var deadline: Date { due.addingTimeInterval(Double(Self.answerSeconds)) }

    func state(at now: Date) -> State {
        if now < due { return .waiting }
        return now < deadline ? .asking : .missed
    }

    func secondsLeft(at now: Date) -> Int { max(0, Int(deadline.timeIntervalSince(now).rounded(.up))) }

    static let phrases = ["my feet are on the floor", "i am out of bed for real", "the day has started and so have i",
                          "no more pillow for me today", "i choose the morning over the snooze"]

    static func phrase(for id: String) -> String {
        phrases[id.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) & 0xFFFF } % phrases.count]
    }

    static func matches(_ typed: String, _ phrase: String) -> Bool {
        func clean(_ s: String) -> String {
            s.lowercased().filter { $0.isLetter || $0 == " " }.split(separator: " ").joined(separator: " ")
        }
        return clean(typed) == clean(phrase)
    }
}

/// Keeps a sleepy hand from switching the alarm off just before it rings.
enum EditLock {
    static let choices = [0, 15, 30, 60, 120]

    static func isLocked(minutes: Int, nextRing: Date?, hasMissions: Bool, now: Date) -> Bool {
        guard minutes > 0, hasMissions, let nextRing else { return false }
        let left = nextRing.timeIntervalSince(now)
        return left > 0 && left <= Double(minutes) * 60
    }
}

/// Which sound rings on a given day when the alarm is set to "Surprise me".
enum SoundChoice {
    static let random = "random"

    static func pick(from ids: [String], alarmID: UUID, date: Date, calendar: Calendar = .current) -> String? {
        guard !ids.isEmpty else { return nil }
        let day = calendar.ordinality(of: .day, in: .era, for: date) ?? 0
        let offset = alarmID.uuidString.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) & 0xFFFF }
        // Stepping by one day through a fixed order means two days in a row never match.
        let order = ids.sorted { spread($0) < spread($1) }
        return order[(day + offset) % order.count]
    }

    private static func spread(_ s: String) -> UInt64 {
        s.utf8.reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
    }
}

/// Makes a sound feel louder without clipping: evens out quiet parts, then limits the peaks.
enum LoudnessBoost {
    static func process(_ input: [Float], sampleRate: Double, targetRMS: Float = 0.85) -> [Float] {
        guard let peak = input.map({ abs($0) }).max(), peak > 0.0001 else { return input }
        let attack = Float(exp(-1 / (0.004 * sampleRate))), release = Float(exp(-1 / (0.12 * sampleRate)))
        var envelope: Float = 0
        var out = input.map { sample -> Float in
            let level = abs(sample) / peak
            envelope = level > envelope ? attack * envelope + (1 - attack) * level : release * envelope + (1 - release) * level
            // 4:1 above a low threshold. Silence stays silent.
            let threshold: Float = 0.12
            let gain = envelope > threshold ? pow(envelope / threshold, -0.75) : 1
            return sample / peak * gain
        }
        let loudPart = out.filter { abs($0) > 0.01 }
        let rms = sqrt(loudPart.reduce(0) { $0 + $1 * $1 } / Float(max(1, loudPart.count)))
        let drive = rms > 0 ? min(16, targetRMS / rms) : 1
        for i in out.indices { out[i] = tanh(out[i] * drive * 1.15) * 0.98 }
        return out
    }
}

/// Find-the-odd-tile puzzle. Tiles differ in brightness, not hue, so it works with color blindness.
struct OddTileBoard: Equatable {
    let side: Int
    let odd: Int
    /// 0...1
    let hue: Double
    /// How much lighter the odd tile is, 0...1.
    let difference: Double

    static func make(level: Int, using rng: inout some RandomNumberGenerator) -> OddTileBoard {
        let l = min(3, max(0, level))
        let side = [3, 4, 5, 6][l]
        return OddTileBoard(side: side, odd: Int.random(in: 0..<(side * side), using: &rng),
                            hue: Double.random(in: 0..<1, using: &rng), difference: [0.22, 0.17, 0.13, 0.10][l])
    }
}
