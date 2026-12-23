import Foundation
import SwiftUI
import SwiftData
import UIKit
import UserNotifications

/// Books every ring with iOS. RingPlanner decides which ones. Uses AlarmKit (iOS 26+) when allowed,
/// otherwise local notifications.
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
    private let bookedKey = "engine.booked"
    private var started = false
    private var deletionGeneration = 0
    private var syncing = false
    private var syncAgain = false

    /// How soon an unfinished mission rings again if the app is closed.
    static let backupDelay: TimeInterval = 240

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
        if #available(iOS 26.0, *) {
            alarmKitSupported = true
            // Known from the start, so an early sync never mistakes system alarms for unwanted ones.
            alarmKitAuthorized = AlarmKitBridge.isAuthorized
        }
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
        for name in [Notification.Name.NSSystemTimeZoneDidChange, .NSSystemClockDidChange, UIApplication.significantTimeChangeNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                Task { @MainActor in await AlarmEngine.shared.reschedule() }
            }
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

    // MARK: Extra rings (snooze, unfinished mission, wake-up check)

    private var extras: [FireEvent] {
        get { load(extrasKey) }
        set { save(newValue, extrasKey) }
    }

    private func replaceExtra(_ event: FireEvent) {
        extras = extras.filter { !($0.alarmID == event.alarmID && $0.occurrence == event.occurrence) } + [event]
    }

    func addSnooze(for event: FireEvent, minutes: Int) async {
        replaceExtra(FireEvent(stable: .snooze, alarmID: event.alarmID, date: Date().addingTimeInterval(Double(minutes) * 60),
                               occurrence: event.occurrence, snoozes: event.snoozes + 1))
        await reschedule()
    }

    /// Call often during a mission. Keeps a ring booked a few minutes ahead, so closing the app does not end the alarm.
    func keepBackup(for event: FireEvent) async {
        let current = extras.first { $0.alarmID == event.alarmID && $0.occurrence == event.occurrence && $0.kind == .backup }
        if let current, current.date.timeIntervalSinceNow > 90 { return }
        replaceExtra(FireEvent(stable: .backup, alarmID: event.alarmID, date: Date().addingTimeInterval(Self.backupDelay),
                               occurrence: event.occurrence, snoozes: event.snoozes))
        await reschedule()
    }

    /// Rings again if nobody answers a wake-up check. It works even when a one-time alarm is already off.
    func addRecheck(_ check: WakeCheck) async {
        replaceExtra(FireEvent(stable: .recheck, alarmID: check.alarmID, date: check.deadline, occurrence: check.deadline))
        await reschedule()
    }

    func removeRecheck(_ check: WakeCheck) async {
        markDone(check.alarmID, check.deadline)
        extras = extras.filter { !($0.alarmID == check.alarmID && $0.occurrence == check.deadline) }
        await reschedule()
    }

    func complete(_ event: FireEvent) async {
        markDone(event.alarmID, event.occurrence)
        extras = extras.filter { !($0.alarmID == event.alarmID && $0.occurrence == event.occurrence) }
        consume(event)
        if event.kind != .recheck, let a = alarm(event.alarmID), a.isOneTime {
            // One-time alarms turn off after they're dismissed. Quick ones disappear.
            if a.isQuick { Persistence.context.delete(a) } else { a.isEnabled = false }
            try? Persistence.context.save()
        }
        await reschedule()
    }

    /// Drops everything that belongs to an alarm the user switched off or deleted.
    func forget(_ alarmID: UUID) {
        extras = extras.filter { $0.alarmID != alarmID }
        for e in scheduled where e.alarmID == alarmID && e.occurrence <= Date() { markDone(alarmID, e.occurrence) }
        scheduled.removeAll { $0.alarmID == alarmID }
        save(scheduled, scheduledKey)
        WakeCheckCenter.shared.cancel(alarmID: alarmID)
    }

    /// Removes a ring that has gone off from the pending list.
    func consume(_ event: FireEvent) {
        scheduled.removeAll { $0.id == event.id }
        extras = extras.filter { $0.id != event.id }
        save(scheduled, scheduledKey)
        removeNotifications(for: event.id)
    }

    // MARK: Booking

    func alarm(_ id: UUID) -> Alarm? {
        let all = (try? Persistence.context.fetch(FetchDescriptor<Alarm>())) ?? []
        return all.first { $0.id == id }
    }

    func event(withID id: UUID) -> FireEvent? { scheduled.first { $0.id == id } }

    /// The unanswered ring this alarm is on right now. Repeating system alarms share one ID, so the date decides.
    func currentRing(for alarmID: UUID) -> FireEvent? {
        let now = Date().addingTimeInterval(5)
        if let known = scheduled.filter({ $0.alarmID == alarmID && $0.date <= now && !isDone(alarmID, $0.occurrence) })
            .max(by: { $0.date < $1.date }), now.timeIntervalSince(known.date) < 3600 { return known }
        // The app may have been closed for longer than the tracked dates.
        guard let a = alarm(alarmID), a.isEnabled, !a.isOneTime,
              let last = a.nextOccurrences(after: now.addingTimeInterval(-3600), count: 1).first,
              last <= now, !isDone(alarmID, last) else { return nil }
        return FireEvent(stable: .main, alarmID: alarmID, date: last, occurrence: last, weekly: true)
    }

    /// Brings iOS in line with the alarms. Safe to call often: only differences are changed, and one pass runs at a time.
    func reschedule() async {
        if syncing { syncAgain = true; return }
        syncing = true
        repeat {
            syncAgain = false
            await sync()
        } while syncAgain
        syncing = false
    }

    private func sync() async {
        guard !Persistence.temporary else { return }
        let generation = deletionGeneration
        let ctx = Persistence.context
        let alarms = (try? ctx.fetch(FetchDescriptor<Alarm>())) ?? []
        let now = Date()
        let openSleep = ((try? ctx.fetch(FetchDescriptor<SleepSession>())) ?? []).first { $0.end == nil }
        let useKit = alarmKitAuthorized
        backend = useKit ? .alarmKit : .notifications

        let finished = done
        let isDone: (UUID, Date) -> Bool = { id, occ in finished["\(id.uuidString)|\(Int(occ.timeIntervalSince1970))"] != nil }
        let plan = RingPlanner.plan(alarms.map(\.plan), now: now, vacationUntil: AppSettings.vacationUntil,
                                    sleepStart: openSleep?.start, extras: extras, previous: scheduled,
                                    limits: useKit ? .system : .notifications, isDone: isDone)
        extras = extras.filter { $0.date > now.addingTimeInterval(-60) }
        // Keep rings that already went off but haven't been handled yet, so the app can
        // reopen the mission or log them as missed.
        scheduled = RingPlanner.unanswered(scheduled, now: now, planned: plan, isDone: isDone) + plan
        save(scheduled, scheduledKey)
        NextRingShare.update(nextEvent, label: nextEvent.flatMap { e in alarms.first { $0.id == e.alarmID }?.displayLabel })

        let byID = Dictionary(alarms.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let upcoming = plan.filter { $0.date > now }
        lastError = nil
        await cancelNotifications()
        guard generation == deletionGeneration else { return }
        #if canImport(AlarmKit)
        if useKit, #available(iOS 26.0, *) {
            await syncSystem(upcoming, alarms: byID, generation: generation)
            return
        }
        if #available(iOS 26.0, *) { AlarmKitBridge.cancelAll() }
        #endif
        for e in upcoming {
            guard let a = byID[e.alarmID] else { continue }
            do { try await scheduleNotification(e, alarm: a) } catch { lastError = error.localizedDescription }
            guard generation == deletionGeneration else { removeNotifications(for: e.id); return }
        }
    }

    #if canImport(AlarmKit)
    @available(iOS 26.0, *)
    private func syncSystem(_ events: [FireEvent], alarms: [UUID: Alarm], generation: Int) async {
        var booked = d.dictionary(forKey: bookedKey) as? [String: String] ?? [:]
        let known = AlarmKitBridge.known()
        var wanted: [(event: FireEvent, alarm: Alarm, sound: String, signature: String)] = []
        var seen = Set<UUID>()
        for e in events where seen.insert(e.systemID).inserted {
            guard let a = alarms[e.alarmID] else { continue }
            let sound = await SystemSounds.fileName(for: a, event: e)
            let when = e.weekly == true ? "\(a.hour):\(a.minute) \(a.repeatDays)" : "\(Int(e.date.timeIntervalSince1970))"
            wanted.append((e, a, sound, "\(when)|\(title(e, a))|\(sound)|\(AccentTheme.current.rawValue)"))
        }
        guard generation == deletionGeneration else { return }
        let keep = Set(wanted.map { $0.event.systemID })
        // A ring that is sounding right now is never cancelled here. The ringing screen takes it over.
        for (id, alerting) in known where !alerting && !keep.contains(id) {
            AlarmKitBridge.cancel(id)
            booked[id.uuidString] = nil
        }
        for item in wanted {
            let id = item.event.systemID, key = id.uuidString
            if known[id] == true { continue }
            if known[id] != nil {
                if booked[key] == item.signature { continue }
                AlarmKitBridge.cancel(id)
            }
            do {
                try await AlarmKitBridge.schedule(item.event, alarm: item.alarm, title: title(item.event, item.alarm),
                                                  soundFile: item.sound, tint: AccentTheme.current.fill)
                booked[key] = item.signature
            } catch {
                guard generation == deletionGeneration else { return }
                lastError = error.localizedDescription
                booked[key] = nil
                // Fall back to a notification for this ring so it still goes off.
                try? await scheduleNotification(item.event, alarm: item.alarm)
            }
            guard generation == deletionGeneration else {
                removeNotifications(for: item.event.id)
                AlarmKitBridge.cancel(id)
                return
            }
        }
        let live = Set(keep.map(\.uuidString))
        d.set(booked.filter { live.contains($0.key) }, forKey: bookedKey)
    }
    #endif

    private func title(_ e: FireEvent, _ a: Alarm) -> String {
        switch e.kind {
        case .smart: return "\(a.displayLabel) · Smart wake"
        case .snooze: return "\(a.displayLabel) · Snoozed"
        case .backup, .followUp: return "\(a.displayLabel) · Finish your mission"
        case .recheck: return "\(a.displayLabel) · Still in bed?"
        case .main: return a.displayLabel
        }
    }

    private func scheduleNotification(_ e: FireEvent, alarm a: Alarm) async throws {
        let center = UNUserNotificationCenter.current()
        let sound = await SystemSounds.fileName(for: a, event: e)
        for k in 0..<7 {
            let fire = e.date.addingTimeInterval(Double(k) * 30)
            guard fire > Date() else { continue }
            let c = UNMutableNotificationContent()
            c.title = title(e, a)
            c.body = a.missions.isEmpty ? "Tap to turn off your alarm." : "Tap to start your wake-up mission."
            c.sound = UNNotificationSound(named: UNNotificationSoundName(sound))
            c.interruptionLevel = .timeSensitive
            c.categoryIdentifier = "ALARM"
            c.userInfo = ["eventID": e.id.uuidString, "alarmID": e.alarmID.uuidString]
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            try await center.add(UNNotificationRequest(identifier: "alarm-\(e.id.uuidString)-\(k)", content: c, trigger: trigger))
        }
    }

    private func cancelNotifications() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix("alarm-") })
    }

    func removeNotifications(for eventID: UUID) {
        let ids = (0..<7).map { "alarm-\(eventID.uuidString)-\($0)" }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids)
    }

    /// Stops the system sound once the in-app alarm has taken over or the mission is done.
    func silenceSystem(for event: FireEvent) {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            let mine = Set(scheduled.filter { $0.alarmID == event.alarmID }.map(\.systemID)).union([event.systemID, event.alarmID])
            for (id, alerting) in AlarmKitBridge.known() where alerting && mine.contains(id) { AlarmKitBridge.stop(id) }
        }
        #endif
        removeNotifications(for: event.id)
    }

    // MARK: Queries

    private func isUpcoming(_ e: FireEvent) -> Bool { e.date > Date() && e.kind != .backup && e.kind != .followUp }

    func nextRing(for alarmID: UUID) -> FireEvent? {
        scheduled.filter { $0.alarmID == alarmID && isUpcoming($0) }.min { $0.date < $1.date }
    }

    var nextEvent: FireEvent? {
        scheduled.filter(isUpcoming).min { $0.date < $1.date }
    }

    /// True when the edit lock protects this alarm right now, including while a mission or wake-up check is open.
    func isLocked(_ alarm: Alarm) -> Bool {
        let minutes = AppSettings.editLock
        guard minutes > 0, alarm.isEnabled || WakeCheckCenter.shared.pending?.alarmID == alarm.id else { return false }
        if !alarm.missions.isEmpty, scheduled.contains(where: { $0.alarmID == alarm.id && $0.occurrence <= Date() }) { return true }
        return EditLock.isLocked(minutes: minutes, nextRing: nextRing(for: alarm.id)?.date, hasMissions: !alarm.missions.isEmpty, now: Date())
    }

    var anyLocked: Bool {
        ((try? Persistence.context.fetch(FetchDescriptor<Alarm>())) ?? []).contains { isLocked($0) }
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

/// Refreshes the alarm schedule after any change from the UI.
@MainActor
func refreshSchedule() {
    Task { await AlarmEngine.shared.reschedule() }
}
