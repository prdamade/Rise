import Foundation
import SwiftData
import UserNotifications

/// Daily wind-down and bedtime reminders.
enum SleepReminders {
    static func update() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["sleep-winddown", "sleep-bedtime"])
        guard AppSettings.bedtimeReminder else { return }

        let bed = AppSettings.bedtimeMinutes
        let wind = AppSettings.windDownMinutes
        let goal = AppSettings.sleepGoalHours

        func add(_ id: String, minutes: Int, title: String, body: String) {
            let m = (minutes + 24 * 60) % (24 * 60)
            var comps = DateComponents()
            comps.hour = m / 60
            comps.minute = m % 60
            let c = UNMutableNotificationContent()
            c.title = title
            c.body = body
            c.sound = .default
            c.interruptionLevel = .active
            center.add(UNNotificationRequest(identifier: id, content: c,
                                             trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)))
        }
        if wind > 0 {
            add("sleep-winddown", minutes: bed - wind, title: "Time to wind down",
                body: "Bedtime is in \(wind) minutes. Dim the lights and put the screens away.")
        }
        add("sleep-bedtime", minutes: bed, title: "Bedtime",
            body: "Head to bed now to get your \(goal.formatted(.number.precision(.fractionLength(0...1)))) hours.")
    }
}

/// JSON backup of alarms, wake history and sleep, for moving to a new phone.
struct BackupFile: Codable {
    struct A: Codable {
        var id: UUID; var hour: Int; var minute: Int; var label: String; var isEnabled: Bool
        var repeatDays: [Int]; var soundID: String; var volume: Double; var gradualVolume: Bool
        var gradualSeconds: Int; var vibrate: Bool; var snoozeEnabled: Bool; var snoozeMinutes: Int
        var snoozeLimit: Int; var missions: [MissionConfig]; var smartWakeEnabled: Bool
        var smartWindowMinutes: Int; var createdAt: Date
    }
    struct W: Codable {
        var id: UUID; var alarmID: UUID?; var label: String; var scheduledAt: Date; var dismissedAt: Date?
        var succeeded: Bool; var snoozeCount: Int; var missionSeconds: Double; var missionTypes: [String]
    }
    struct S: Codable { var id: UUID; var start: Date; var end: Date?; var source: String }

    struct Listening: Codable { var id: UUID; var sound: String; var start: Date; var end: Date }

    var version = 2
    var exportedAt = Date()
    var alarms: [A]
    var wakes: [W]
    var sleep: [S]
    var listening: [Listening]? // Absent in version 1 backups.
}

@MainActor
enum BackupService {
    static func export() throws -> URL {
        let ctx = Persistence.context
        let alarms = (try? ctx.fetch(FetchDescriptor<Alarm>())) ?? []
        let wakes = (try? ctx.fetch(FetchDescriptor<WakeRecord>())) ?? []
        let sleep = (try? ctx.fetch(FetchDescriptor<SleepSession>())) ?? []
        NoiseEngine.shared.checkpoint()
        let listening = try ctx.fetch(FetchDescriptor<ListeningSession>())
        let file = BackupFile(
            alarms: alarms.map { BackupFile.A(id: $0.id, hour: $0.hour, minute: $0.minute, label: $0.label, isEnabled: $0.isEnabled,
                                       repeatDays: $0.repeatDays, soundID: $0.soundID, volume: $0.volume,
                                       gradualVolume: $0.gradualVolume, gradualSeconds: $0.gradualSeconds, vibrate: $0.vibrate,
                                       snoozeEnabled: $0.snoozeEnabled, snoozeMinutes: $0.snoozeMinutes, snoozeLimit: $0.snoozeLimit,
                                       missions: $0.missions, smartWakeEnabled: $0.smartWakeEnabled,
                                       smartWindowMinutes: $0.smartWindowMinutes, createdAt: $0.createdAt) },
            wakes: wakes.map { BackupFile.W(id: $0.id, alarmID: $0.alarmID, label: $0.label, scheduledAt: $0.scheduledAt,
                                     dismissedAt: $0.dismissedAt, succeeded: $0.succeeded, snoozeCount: $0.snoozeCount,
                                     missionSeconds: $0.missionSeconds, missionTypes: $0.missionTypes) },
            sleep: sleep.map { BackupFile.S(id: $0.id, start: $0.start, end: $0.end, source: $0.source) },
            listening: listening.map { BackupFile.Listening(id: $0.id, sound: $0.sound, start: $0.start, end: $0.end) })
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Rise Backup.json")
        try enc.encode(file).write(to: url, options: .atomic)
        return url
    }

    /// Merges a backup into the current data. Items with the same ID are skipped.
    static func importBackup(from url: URL) throws -> String {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let file = try dec.decode(BackupFile.self, from: Data(contentsOf: url))
        let ctx = Persistence.context
        let haveA = Set(((try? ctx.fetch(FetchDescriptor<Alarm>())) ?? []).map(\.id))
        let haveW = Set(((try? ctx.fetch(FetchDescriptor<WakeRecord>())) ?? []).map(\.id))
        let haveS = Set(((try? ctx.fetch(FetchDescriptor<SleepSession>())) ?? []).map(\.id))
        let existing = try ctx.fetch(FetchDescriptor<ListeningSession>())
        var byID = Dictionary(existing.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var n = 0
        for b in file.alarms where !haveA.contains(b.id) {
            let a = Alarm()
            a.id = b.id; a.hour = b.hour; a.minute = b.minute; a.label = b.label; a.isEnabled = b.isEnabled
            a.repeatDays = b.repeatDays; a.soundID = b.soundID; a.volume = b.volume; a.gradualVolume = b.gradualVolume
            a.gradualSeconds = b.gradualSeconds; a.vibrate = b.vibrate; a.snoozeEnabled = b.snoozeEnabled
            a.snoozeMinutes = b.snoozeMinutes; a.snoozeLimit = b.snoozeLimit; a.missions = b.missions
            a.smartWakeEnabled = b.smartWakeEnabled; a.smartWindowMinutes = b.smartWindowMinutes; a.createdAt = b.createdAt
            ctx.insert(a); n += 1
        }
        for w in file.wakes where !haveW.contains(w.id) {
            let r = WakeRecord(alarmID: w.alarmID, label: w.label, scheduledAt: w.scheduledAt, dismissedAt: w.dismissedAt,
                               succeeded: w.succeeded, snoozeCount: w.snoozeCount, missionSeconds: w.missionSeconds,
                               missionTypes: w.missionTypes)
            r.id = w.id
            ctx.insert(r); n += 1
        }
        for s in file.sleep where !haveS.contains(s.id) {
            let x = SleepSession(start: s.start, end: s.end, source: s.source)
            x.id = s.id
            ctx.insert(x); n += 1
        }
        for entry in file.listening ?? [] where entry.end > entry.start && entry.end <= Date() {
            guard SleepSound(rawValue: entry.sound) != nil else { continue }
            if let saved = byID[entry.id] {
                if saved.end < entry.end { saved.end = entry.end; n += 1 }
            } else {
                let row = ListeningSession(sound: entry.sound, start: entry.start, end: entry.end)
                row.id = entry.id
                ctx.insert(row)
                byID[row.id] = row
                n += 1
            }
        }
        try ctx.save()
        return "Restored \(n) item\(n == 1 ? "" : "s")."
    }

    static func deleteEverything() {
        let ctx = Persistence.context
        NoiseEngine.shared.stop()
        try? ctx.delete(model: ListeningSession.self)
        try? ctx.delete(model: Alarm.self)
        try? ctx.delete(model: WakeRecord.self)
        try? ctx.delete(model: SleepSession.self)
        try? ctx.save()
        MissionPhotos.deleteAll()
        try? WallpaperStore.shared.remove()
    }
}
