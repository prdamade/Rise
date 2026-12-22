import Foundation
import SwiftUI
import SwiftData
import UIKit
import UserNotifications

/// One concrete ring scheduled with the system.
struct FireEvent: Codable, Hashable, Identifiable {
    enum Kind: String, Codable { case main, smart, snooze, backup }
    var id: UUID = UUID()          // ID used with AlarmKit / notifications
    var alarmID: UUID
    var date: Date
    var kind: Kind
    /// The regular occurrence this ring belongs to (snoozes and backups point back to it).
    var occurrence: Date
    var snoozes: Int = 0
}

/// Owns every scheduled ring. Uses AlarmKit (iOS 26+) when allowed, otherwise local notifications.
@MainActor
final class AlarmEngine: ObservableObject {
    static let shared = AlarmEngine()

    enum Backend: String { case alarmKit = "System alarms (AlarmKit)", notifications = "Notifications" }

    @Published private(set) var scheduled: [FireEvent] = []
    @Published private(set) var backend: Backend = .notifications
    @Published private(set) var alarmKitSupported = false
    @Published private(set) var alarmKitAuthorized = false
    @Published private(set) var notificationStatus: UNAuthorizationStatus = .notDetermined
    @Published private(set) var lastError: String?

    private let d = UserDefaults.standard
    private let scheduledKey = "engine.scheduled"
    private let extrasKey = "engine.extras"
    private let doneKey = "engine.done"
    private var started = false
    private var deletionGeneration = 0

    func clearForDeletion() {
        deletionGeneration += 1
        scheduled = []
        lastError = nil
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { AlarmKitBridge.cancelAll() }
        #endif
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }

    private init() {
        scheduled = load(scheduledKey)
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { alarmKitSupported = true }
        #endif
    }

    // MARK: Lifecycle

    func start() {
        guard !started else { return }
        started = true
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            AlarmKitBridge.observeAlerts { id in
                AppRouter.shared.handleSystemAlert(systemID: id)
            }
        }
        #endif
        Task {
            await refreshPermissions()
            await reschedule()
        }
        NotificationCenter.default.addObserver(forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main) { _ in
            Task { @MainActor in await AlarmEngine.shared.reschedule() }
        }
        NotificationCenter.default.addObserver(forName: .NSSystemClockDidChange, object: nil, queue: .main) { _ in
            Task { @MainActor in await AlarmEngine.shared.reschedule() }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.significantTimeChangeNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in await AlarmEngine.shared.reschedule() }
        }
    }

    func refreshPermissions() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        notificationStatus = settings.authorizationStatus
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            alarmKitAuthorized = AlarmKitBridge.isAuthorized
        }
        #endif
        backend = alarmKitAuthorized ? .alarmKit : .notifications
    }

    func requestPermissions() async {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            _ = await AlarmKitBridge.requestAuthorization()
        }
        #endif
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        await refreshPermissions()
        await reschedule()
    }

    // MARK: Completed occurrences

    private var done: [String: Double] {
        get { d.dictionary(forKey: doneKey) as? [String: Double] ?? [:] }
        set { d.set(newValue, forKey: doneKey) }
    }

    private func occKey(_ alarmID: UUID, _ occ: Date) -> String {
        "\(alarmID.uuidString)|\(Int(occ.timeIntervalSince1970))"
    }

    func isDone(_ alarmID: UUID, _ occ: Date) -> Bool { done[occKey(alarmID, occ)] != nil }

    func markDone(_ alarmID: UUID, _ occ: Date) {
        var m = done
        m[occKey(alarmID, occ)] = Date().timeIntervalSince1970
        let cutoff = Date().addingTimeInterval(-3 * 86400).timeIntervalSince1970
        m = m.filter { $0.value > cutoff }
        done = m
    }

    // MARK: Extras (snooze / backup)

    private var extras: [FireEvent] {
        get { load(extrasKey) }
        set { save(newValue, extrasKey) }
    }

    func addSnooze(for event: FireEvent, minutes: Int) async {
        var x = extras.filter { !($0.alarmID == event.alarmID && $0.occurrence == event.occurrence) }
        x.append(FireEvent(alarmID: event.alarmID, date: Date().addingTimeInterval(Double(minutes) * 60),
                           kind: .snooze, occurrence: event.occurrence, snoozes: event.snoozes + 1))
        extras = x
        await reschedule()
    }

    /// A safety ring a few minutes out. If the app is closed mid-mission, the alarm comes back.
    func armBackup(for event: FireEvent, after seconds: TimeInterval = 150) async {
        var x = extras.filter { !($0.alarmID == event.alarmID && $0.occurrence == event.occurrence && $0.kind == .backup) }
        x.append(FireEvent(alarmID: event.alarmID, date: Date().addingTimeInterval(seconds),
                           kind: .backup, occurrence: event.occurrence, snoozes: event.snoozes))
        extras = x
        await reschedule()
    }

    func complete(_ event: FireEvent) async {
        markDone(event.alarmID, event.occurrence)
        extras = extras.filter { !($0.alarmID == event.alarmID && $0.occurrence == event.occurrence) }
        consume(event)
        // One-time alarms turn off after they're dismissed.
        if let a = alarm(event.alarmID), a.isOneTime {
            a.isEnabled = false
            try? Persistence.context.save()
        }
        await reschedule()
    }

    /// Removes a ring that has gone off from the pending list.
    func consume(_ event: FireEvent) {
        scheduled.removeAll { $0.id == event.id }
        extras = extras.filter { $0.id != event.id }
        save(scheduled, scheduledKey)
        removeNotifications(for: event.id)
    }

    // MARK: Scheduling

    func alarm(_ id: UUID) -> Alarm? {
        let all = (try? Persistence.context.fetch(FetchDescriptor<Alarm>())) ?? []
        return all.first { $0.id == id }
    }

    func event(withID id: UUID) -> FireEvent? { scheduled.first { $0.id == id } }

    /// Rebuilds every pending ring from the alarms. Safe to call often.
    func reschedule() async {
        guard !Persistence.temporary else { return }
        let generation = deletionGeneration
        let ctx = Persistence.context
        let alarms = (try? ctx.fetch(FetchDescriptor<Alarm>())) ?? []
        let now = Date()
        let start = max(now, AppSettings.vacationUntil ?? now)
        var events: [FireEvent] = []

        let openSleep = ((try? ctx.fetch(FetchDescriptor<SleepSession>())) ?? []).first { $0.end == nil }

        for a in alarms where a.isEnabled {
            let occs = a.nextOccurrences(after: start, count: a.isOneTime ? 1 : 3)
            for (i, occ) in occs.enumerated() {
                if let skip = a.skipUntil, occ <= skip { continue }
                if isDone(a.id, occ) { continue }
                events.append(FireEvent(alarmID: a.id, date: occ, kind: .main, occurrence: occ))
                // Smart wake: an earlier, gentler ring inside the window, estimated from sleep cycles.
                if i == 0, a.smartWakeEnabled, let sleep = openSleep,
                   let smart = SmartWake.suggestedTime(sleepStart: sleep.start, alarm: occ, windowMinutes: a.smartWindowMinutes),
                   smart > now {
                    events.append(FireEvent(alarmID: a.id, date: smart, kind: .smart, occurrence: occ))
                }
            }
        }
        let validIDs = Set(alarms.filter(\.isEnabled).map(\.id))
        let livingExtras = extras.filter { $0.date > now.addingTimeInterval(-60) && validIDs.contains($0.alarmID) }
        extras = livingExtras
        events += livingExtras
        events.sort { $0.date < $1.date }

        let useKit = alarmKitAuthorized
        backend = useKit ? .alarmKit : .notifications
        // Notifications are capped at 64 pending per app; each ring uses 7 (1 + 6 follow-ups).
        events = Array(events.prefix(useKit ? 40 : 8))

        await cancelAllSystem()
        guard generation == deletionGeneration else { return }
        lastError = nil
        for e in events {
            guard let a = alarms.first(where: { $0.id == e.alarmID }) else { continue }
            do {
                try await scheduleSystem(e, alarm: a, useKit: useKit)
            } catch {
                guard generation == deletionGeneration else { return }
                lastError = error.localizedDescription
                // Fall back to a notification for this ring so it still goes off.
                try? await scheduleNotification(e, alarm: a)
            }
            guard generation == deletionGeneration else {
                removeNotifications(for: e.id)
                #if canImport(AlarmKit)
                if #available(iOS 26.0, *) { AlarmKitBridge.cancel(e.id) }
                #endif
                return
            }
        }
        // Keep rings that already went off but haven't been handled yet, so the app can
        // reopen the mission or log them as missed.
        let futureIDs = Set(events.map(\.id))
        let unhandled = scheduled.filter {
            $0.date <= now && now.timeIntervalSince($0.date) < 86_400 && !futureIDs.contains($0.id)
        }
        scheduled = unhandled + events
        save(scheduled, scheduledKey)
    }

    private func scheduleSystem(_ e: FireEvent, alarm a: Alarm, useKit: Bool) async throws {
        #if canImport(AlarmKit)
        if useKit, #available(iOS 26.0, *) {
            let title: String
            switch e.kind {
            case .smart: title = "\(a.displayLabel) · Smart wake"
            case .snooze: title = "\(a.displayLabel) · Snoozed"
            case .backup: title = "\(a.displayLabel) · Finish your mission"
            case .main: title = a.displayLabel
            }
            // Smart wake uses a gentle sound.
            let soundID = e.kind == .smart ? "sunrise" : a.soundID
            try await AlarmKitBridge.schedule(e, title: title,
                                              soundFile: SoundLibrary.sound(soundID).fileName,
                                              tint: AccentTheme.current.color)
            return
        }
        #endif
        try await scheduleNotification(e, alarm: a)
    }

    private func scheduleNotification(_ e: FireEvent, alarm a: Alarm) async throws {
        let center = UNUserNotificationCenter.current()
        let snd = SoundLibrary.sound(e.kind == .smart ? "sunrise" : a.soundID)
        for k in 0..<7 {
            let fire = e.date.addingTimeInterval(Double(k) * 30)
            guard fire > Date() else { continue }
            let c = UNMutableNotificationContent()
            c.title = e.kind == .smart ? "\(a.displayLabel) · Smart wake" : a.displayLabel
            c.body = a.missions.isEmpty ? "Tap to turn off your alarm." : "Tap to start your wake-up mission."
            c.sound = UNNotificationSound(named: UNNotificationSoundName(snd.fileName))
            c.interruptionLevel = .timeSensitive
            c.categoryIdentifier = "ALARM"
            c.userInfo = ["eventID": e.id.uuidString, "alarmID": e.alarmID.uuidString]
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            try await center.add(UNNotificationRequest(identifier: "alarm-\(e.id.uuidString)-\(k)", content: c, trigger: trigger))
        }
    }

    private func cancelAllSystem() async {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { AlarmKitBridge.cancelAll() }
        #endif
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix("alarm-") })
    }

    func removeNotifications(for eventID: UUID) {
        let ids = (0..<7).map { "alarm-\(eventID.uuidString)-\($0)" }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids)
    }

    /// Stops a ringing system alarm (e.g. when the mission finishes in-app).
    func stopSystemAlert(_ id: UUID) {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { AlarmKitBridge.stop(id) }
        #endif
        removeNotifications(for: id)
    }

    // MARK: Queries

    func nextRing(for alarmID: UUID) -> FireEvent? {
        scheduled.filter { $0.alarmID == alarmID && $0.date > Date() && $0.kind != .backup }.min { $0.date < $1.date }
    }

    var nextEvent: FireEvent? {
        scheduled.filter { $0.date > Date() && $0.kind != .backup }.min { $0.date < $1.date }
    }

    // MARK: Persistence helpers

    private func load(_ key: String) -> [FireEvent] {
        guard let data = d.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([FireEvent].self, from: data)) ?? []
    }

    private func save(_ v: [FireEvent], _ key: String) {
        d.set(try? JSONEncoder().encode(v), forKey: key)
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

/// Refreshes the alarm schedule after any change from the UI.
@MainActor
func refreshSchedule() {
    Task { await AlarmEngine.shared.reschedule() }
}
