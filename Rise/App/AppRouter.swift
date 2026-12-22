import Foundation
import SwiftUI
import SwiftData

/// A ring the user is currently dealing with.
struct RingSession: Identifiable {
    let id = UUID()
    let event: FireEvent
    let isPreview: Bool
    /// For previews of an unsaved alarm.
    var previewConfig: AlarmSnapshot? = nil
}

/// Value copy of an alarm's settings (used for previews and for the ringing screen).
struct AlarmSnapshot: Equatable {
    var label: String
    var hour: Int
    var minute: Int
    var soundID: String
    var volume: Double
    var gradualSeconds: Int?
    var vibrate: Bool
    var snoozeEnabled: Bool
    var snoozeMinutes: Int
    var snoozeLimit: Int
    var missions: [MissionConfig]

    init(_ a: Alarm) {
        label = a.displayLabel
        hour = a.hour
        minute = a.minute
        soundID = a.soundID
        volume = a.volume
        gradualSeconds = a.gradualVolume ? a.gradualSeconds : nil
        vibrate = a.vibrate
        snoozeEnabled = a.snoozeEnabled
        snoozeMinutes = a.snoozeMinutes
        snoozeLimit = a.snoozeLimit
        missions = a.missions
    }

    init(label: String, hour: Int, minute: Int, soundID: String, volume: Double, gradualSeconds: Int?,
         vibrate: Bool, snoozeEnabled: Bool, snoozeMinutes: Int, snoozeLimit: Int, missions: [MissionConfig]) {
        self.label = label; self.hour = hour; self.minute = minute; self.soundID = soundID
        self.volume = volume; self.gradualSeconds = gradualSeconds; self.vibrate = vibrate
        self.snoozeEnabled = snoozeEnabled; self.snoozeMinutes = snoozeMinutes
        self.snoozeLimit = snoozeLimit; self.missions = missions
    }
}

@MainActor
final class AppRouter: ObservableObject {
    static let shared = AppRouter()

    @Published var ringing: RingSession?
    @Published var selectedTab: Int = 0

    private init() {}

    // MARK: Entry points

    /// From a notification tap or the AlarmKit "Wake Up" button.
    func handleFired(eventID: String, alarmID: String) {
        guard let aID = UUID(uuidString: alarmID) else { return }
        let eID = UUID(uuidString: eventID)
        let engine = AlarmEngine.shared
        let event = eID.flatMap { engine.event(withID: $0) }
            ?? FireEvent(id: eID ?? UUID(), alarmID: aID, date: Date(), kind: .main, occurrence: Date())
        ring(event)
    }

    /// AlarmKit reports an alerting alarm while the app is open.
    func handleSystemAlert(systemID: UUID) {
        guard let e = AlarmEngine.shared.event(withID: systemID) else { return }
        ring(e)
    }

    /// Called whenever the app becomes active: catches rings that fired while the app was closed,
    /// and logs alarms that were never dismissed as missed.
    func checkPendingRings() {
        guard ringing == nil else { return }
        let engine = AlarmEngine.shared
        let now = Date()
        let past = engine.scheduled.filter { $0.date <= now.addingTimeInterval(1) }
        guard !past.isEmpty else { return }

        for e in past where now.timeIntervalSince(e.date) > 20 * 60 {
            if e.kind == .main || e.kind == .snooze || e.kind == .backup {
                if !engine.isDone(e.alarmID, e.occurrence) {
                    recordMissed(e)
                }
            }
            engine.consume(e)
        }
        if let recent = past.filter({ now.timeIntervalSince($0.date) <= 20 * 60 }).max(by: { $0.date < $1.date }),
           !engine.isDone(recent.alarmID, recent.occurrence) {
            ring(recent)
        }
        refreshSchedule()
    }

    func ring(_ event: FireEvent) {
        if let current = ringing, current.event.alarmID == event.alarmID {
            // Already handling this alarm in the app: silence the duplicate system ring.
            AlarmEngine.shared.stopSystemAlert(event.id)
            AlarmEngine.shared.consume(event)
            return
        }
        guard AlarmEngine.shared.alarm(event.alarmID) != nil else {
            AlarmEngine.shared.consume(event)   // alarm was deleted
            return
        }
        AlarmEngine.shared.consume(event)
        ringing = RingSession(event: event, isPreview: false)
    }

    func preview(_ snapshot: AlarmSnapshot) {
        let e = FireEvent(alarmID: UUID(), date: Date(), kind: .main, occurrence: Date())
        ringing = RingSession(event: e, isPreview: true, previewConfig: snapshot)
    }

    // MARK: Outcomes

    func finish(session: RingSession, missionSeconds: Double, missionTypes: [String]) {
        AlarmAudio.shared.stop()
        guard !session.isPreview else { return }
        let e = session.event
        AlarmEngine.shared.stopSystemAlert(e.id)
        let a = AlarmEngine.shared.alarm(e.alarmID)
        let ctx = Persistence.context
        ctx.insert(WakeRecord(alarmID: e.alarmID, label: a?.displayLabel ?? "Alarm", scheduledAt: e.occurrence,
                              dismissedAt: Date(), succeeded: true, snoozeCount: e.snoozes,
                              missionSeconds: missionSeconds, missionTypes: missionTypes))
        // Waking up closes any open sleep session.
        if AppSettings.autoLogSleep,
           let open = ((try? ctx.fetch(FetchDescriptor<SleepSession>())) ?? []).first(where: { $0.end == nil }) {
            open.end = Date()
        }
        try? ctx.save()
        Task { await AlarmEngine.shared.complete(e) }
    }

    func snooze(session: RingSession, minutes: Int) {
        AlarmAudio.shared.stop()
        ringing = nil
        guard !session.isPreview else { return }
        AlarmEngine.shared.stopSystemAlert(session.event.id)
        Task { await AlarmEngine.shared.addSnooze(for: session.event, minutes: minutes) }
    }

    func endForSafety(_ session: RingSession) {
        close()
        guard !session.isPreview else { return }
        AlarmEngine.shared.stopSystemAlert(session.event.id)
        Task { await AlarmEngine.shared.complete(session.event) }
    }

    func close() {
        AlarmAudio.shared.stop()
        ringing = nil
    }

    private func recordMissed(_ e: FireEvent) {
        let a = AlarmEngine.shared.alarm(e.alarmID)
        let ctx = Persistence.context
        ctx.insert(WakeRecord(alarmID: e.alarmID, label: a?.displayLabel ?? "Alarm", scheduledAt: e.occurrence,
                              dismissedAt: nil, succeeded: false, snoozeCount: e.snoozes))
        try? ctx.save()
        // Mark it right away so it isn't logged twice.
        AlarmEngine.shared.markDone(e.alarmID, e.occurrence)
        Task { await AlarmEngine.shared.complete(e) }
    }
}
