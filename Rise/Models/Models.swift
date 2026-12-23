import Foundation
import SwiftData

// MARK: - Missions

enum MissionType: String, Codable, CaseIterable, Identifiable {
    case math, shake, typing, memory, steps, squats, puzzle, oddTile, barcode, photo

    var id: String { rawValue }

    var title: String {
        switch self {
        case .math: return "Math"
        case .shake: return "Shake"
        case .typing: return "Typing"
        case .memory: return "Memory"
        case .steps: return "Steps"
        case .squats: return "Squats"
        case .puzzle: return "Puzzle"
        case .oddTile: return "Odd Tile"
        case .barcode: return "Barcode / QR"
        case .photo: return "Photo"
        }
    }

    var icon: String {
        switch self {
        case .math: return "plus.forwardslash.minus"
        case .shake: return "iphone.radiowaves.left.and.right"
        case .typing: return "keyboard"
        case .memory: return "square.grid.3x3.fill"
        case .steps: return "figure.walk"
        case .squats: return "figure.strengthtraining.functional"
        case .puzzle: return "puzzlepiece.extension.fill"
        case .oddTile: return "square.grid.3x3.middle.filled"
        case .barcode: return "barcode.viewfinder"
        case .photo: return "camera.fill"
        }
    }

    var blurb: String {
        switch self {
        case .math: return "Solve problems to prove your brain is on."
        case .shake: return "Shake your phone until the counter hits zero."
        case .typing: return "Type a sentence exactly as shown."
        case .memory: return "Repeat a growing sequence of tiles."
        case .steps: return "Get out of bed and walk."
        case .squats: return "Hold your phone at your chest and squat."
        case .puzzle: return "Slide the tiles back into order."
        case .oddTile: return "Spot the one tile that is a little brighter."
        case .barcode: return "Scan a code you registered somewhere in your home."
        case .photo: return "Photograph a spot you registered, like your sink."
        }
    }

    /// What the `count` field means for this mission.
    var countLabel: String {
        switch self {
        case .math: return "Problems"
        case .shake: return "Shakes"
        case .typing: return "Sentences"
        case .memory: return "Rounds"
        case .steps: return "Steps"
        case .squats: return "Squats"
        case .puzzle: return "Puzzles"
        case .oddTile: return "Boards"
        case .barcode, .photo: return ""
        }
    }

    var countRange: ClosedRange<Int> {
        switch self {
        case .math: return 1...10
        case .shake: return 10...990
        case .typing: return 1...5
        case .memory: return 1...6
        case .steps: return 10...990
        case .squats: return 5...50
        case .puzzle: return 1...3
        case .oddTile: return 1...15
        case .barcode, .photo: return 1...1
        }
    }

    var countStep: Int {
        switch self {
        case .shake, .steps: return 10
        case .squats: return 5
        default: return 1
        }
    }

    var defaultCount: Int {
        switch self {
        case .math: return 3
        case .shake: return 30
        case .typing: return 1
        case .memory: return 3
        case .steps: return 30
        case .squats: return 10
        case .oddTile: return 5
        case .puzzle, .barcode, .photo: return 1
        }
    }

    var usesDifficulty: Bool {
        switch self {
        case .shake, .steps, .barcode: return false
        default: return true
        }
    }

    var needsRegistration: Bool { self == .barcode || self == .photo }
}

enum Difficulty: Int, Codable, CaseIterable, Identifiable {
    case easy = 0, medium, hard, extreme
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .easy: return "Easy"
        case .medium: return "Medium"
        case .hard: return "Hard"
        case .extreme: return "Extreme"
        }
    }
}

struct MissionConfig: Codable, Hashable, Identifiable {
    var id = UUID()
    var type: MissionType
    var difficulty: Difficulty = .medium
    var count: Int
    var codeValue: String? = nil
    var referenceImageID: String? = nil

    init(type: MissionType, difficulty: Difficulty = AppSettings.defaultDifficulty) {
        self.type = type
        self.difficulty = difficulty
        self.count = type.defaultCount
    }

    var isReady: Bool {
        switch type {
        case .barcode: return !(codeValue ?? "").isEmpty
        case .photo: return referenceImageID != nil
        default: return true
        }
    }

    var summary: String {
        var parts: [String] = []
        if !type.countLabel.isEmpty { parts.append("\(count) \(type.countLabel.lowercased())") }
        if type.usesDifficulty { parts.append(difficulty.title) }
        if type == .barcode { parts.append(isReady ? "Code registered" : "No code yet") }
        if type == .photo { parts.append(isReady ? "Photo registered" : "No photo yet") }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Alarm

@Model
final class Alarm {
    var id: UUID = UUID()
    var hour: Int = 7
    var minute: Int = 0
    var label: String = ""
    var isEnabled: Bool = true
    /// Calendar weekdays, 1 = Sunday ... 7 = Saturday. Empty = one-time alarm.
    var repeatDays: [Int] = []
    var soundID: String = "classic"
    var volume: Double = 1.0
    var gradualVolume: Bool = true
    var gradualSeconds: Int = 30
    var vibrate: Bool = true
    var snoozeEnabled: Bool = true
    var snoozeMinutes: Int = 5
    /// 0 = unlimited
    var snoozeLimit: Int = 3
    var missionsData: Data = Data()
    var smartWakeEnabled: Bool = false
    var smartWindowMinutes: Int = 20
    /// Occurrences at or before this date are skipped ("Skip next").
    var skipUntil: Date? = nil
    var createdAt: Date = Date()
    /// Exact time of a quick alarm. Clock alarms leave this empty.
    var fireDate: Date? = nil
    /// Quick alarms are removed once they are turned off.
    var isQuick: Bool = false
    /// Ask "are you up?" this long after the alarm. 0 = off.
    var wakeCheckMinutes: Int = 0
    /// Give up after ringing this long. 0 = never.
    var autoStopMinutes: Int = 0
    var extraLoud: Bool = false
    /// Position when the list is in custom order.
    var sortIndex: Int = 0

    init() {}

    var missions: [MissionConfig] {
        get { (try? JSONDecoder().decode([MissionConfig].self, from: missionsData)) ?? [] }
        set { missionsData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }

    var displayLabel: String { label.isEmpty ? "Alarm" : label }
    var isOneTime: Bool { repeatDays.isEmpty }

    var plan: RingPlanner.Item {
        RingPlanner.Item(id: id, isEnabled: isEnabled, hour: hour, minute: minute, repeatDays: repeatDays, fireDate: fireDate,
                         skipUntil: skipUntil, hasMissions: !missions.isEmpty, smartWindow: smartWakeEnabled ? smartWindowMinutes : nil)
    }

    /// Next fire dates, honoring repeat days. Calendar.nextDate handles DST and time zone changes.
    func nextOccurrences(after start: Date, count: Int, calendar: Calendar = .current) -> [Date] {
        Alarm.occurrences(hour: hour, minute: minute, repeatDays: repeatDays, after: start, count: count, calendar: calendar)
    }

    static func occurrences(hour: Int, minute: Int, repeatDays: [Int], after start: Date, count: Int,
                            calendar: Calendar = .current) -> [Date] {
        Occurrences.next(hour: hour, minute: minute, repeatDays: repeatDays, after: start, count: count, calendar: calendar)
    }
}

// MARK: - History

@Model
final class WakeRecord {
    var id: UUID = UUID()
    var alarmID: UUID? = nil
    var label: String = ""
    var scheduledAt: Date = Date()
    var dismissedAt: Date? = nil
    var succeeded: Bool = false
    var snoozeCount: Int = 0
    var missionSeconds: Double = 0
    var missionTypes: [String] = []
    /// "passed" or "missed" when a wake-up check followed.
    var wakeCheck: String = ""
    /// 1 to 5, or 0 when not answered.
    var mood: Int = 0

    init(alarmID: UUID?, label: String, scheduledAt: Date, dismissedAt: Date?, succeeded: Bool,
         snoozeCount: Int = 0, missionSeconds: Double = 0, missionTypes: [String] = []) {
        self.alarmID = alarmID
        self.label = label
        self.scheduledAt = scheduledAt
        self.dismissedAt = dismissedAt
        self.succeeded = succeeded
        self.snoozeCount = snoozeCount
        self.missionSeconds = missionSeconds
        self.missionTypes = missionTypes
    }
}

@Model
final class SleepSession {
    var id: UUID = UUID()
    var start: Date = Date()
    var end: Date? = nil
    /// "manual", "alarm" or "health"
    var source: String = "manual"

    init(start: Date, end: Date? = nil, source: String = "manual") {
        self.start = start
        self.end = end
        self.source = source
    }

    var duration: TimeInterval { (end ?? Date()).timeIntervalSince(start) }
}

/// A checkpointed stretch of sleep-sound playback, including background audio.
@Model
final class ListeningSession {
    var id: UUID = UUID()
    var sound: String = ""
    var start: Date = Date()
    var end: Date = Date()

    init(sound: String, start: Date, end: Date) {
        self.sound = sound
        self.start = start
        self.end = end
    }
}

/// What the microphone found during one night. Belongs to a SleepSession.
@Model
final class NightReport {
    var id: UUID = UUID()
    var sessionID: UUID = UUID()
    var start: Date = Date()
    var end: Date = Date()
    var snoreSeconds: Double = 0
    var loudSeconds: Double = 0
    /// Why listening ended early, or empty.
    var stopReason: String = ""
    /// False until the clips have been sorted in the morning.
    var analyzed: Bool = false

    init(sessionID: UUID, start: Date) {
        self.sessionID = sessionID
        self.start = start
        self.end = start
    }

    var recorded: TimeInterval { max(0, end.timeIntervalSince(start)) }
    var snoreShare: Double? { recorded > 1800 && analyzed ? min(1, snoreSeconds / recorded) : nil }
}

/// A short recording of snoring, kept on this iPhone.
@Model
final class SnoreClip {
    var id: UUID = UUID()
    var reportID: UUID = UUID()
    var start: Date = Date()
    var seconds: Double = 0
    var peak: Double = -60
    var confidence: Double = 0
    var fileName: String = ""
    var kept: Bool = false

    init(reportID: UUID, start: Date, seconds: Double, peak: Double, fileName: String) {
        self.reportID = reportID
        self.start = start
        self.seconds = seconds
        self.peak = peak
        self.fileName = fileName
    }
}

// MARK: - Container

enum Persistence {
    @MainActor private(set) static var temporary = false
    @MainActor static let container: ModelContainer = {
        let schema = Schema([Alarm.self, WakeRecord.self, SleepSession.self, ListeningSession.self,
                             NightReport.self, SnoreClip.self])
        do {
            let config = ModelConfiguration(schema: schema, cloudKitDatabase: .none)
            // Keep the existing database URL, including its SQLite journal and sidecar files.
            var directory = config.url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try directory.setResourceValues(values)
            return try ModelContainer(for: schema, configurations: config)
        } catch {
            temporary = true
            // Last resort: in-memory store so the app still opens instead of crashing.
            return try! ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        }
    }()

    @MainActor static var context: ModelContext { container.mainContext }
}
