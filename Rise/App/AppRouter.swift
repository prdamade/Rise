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
    var extraLoud = false
    var autoStopMinutes = 0
    var wakeCheckMinutes = 0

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
        extraLoud = a.extraLoud
        autoStopMinutes = a.autoStopMinutes
        wakeCheckMinutes = a.wakeCheckMinutes
    }

    init(label: String, hour: Int, minute: Int, soundID: String, volume: Double, gradualSeconds: Int?,
         vibrate: Bool, snoozeEnabled: Bool, snoozeMinutes: Int, snoozeLimit: Int, missions: [MissionConfig],
         extraLoud: Bool = false, autoStopMinutes: Int = 0, wakeCheckMinutes: Int = 0) {
        self.label = label; self.hour = hour; self.minute = minute; self.soundID = soundID
        self.volume = volume; self.gradualSeconds = gradualSeconds; self.vibrate = vibrate
        self.snoozeEnabled = snoozeEnabled; self.snoozeMinutes = snoozeMinutes
        self.snoozeLimit = snoozeLimit; self.missions = missions
        self.extraLoud = extraLoud; self.autoStopMinutes = autoStopMinutes; self.wakeCheckMinutes = wakeCheckMinutes
    }
}

@MainActor
final class AppRouter: ObservableObject {
    static let shared = AppRouter()

    @Published var ringing: RingSession?
    @Published var selectedTab: Int = 0
    /// The mission is finished and the morning summary is showing.
    @Published var showingSummary = false

    private init() {}

    // MARK: Entry points

    /// From a notification tap or the AlarmKit "Wake Up" button.
    func handleFired(eventID: String, alarmID: String) {
        guard let aID = UUID(uuidString: alarmID) else { return }
        let engine = AlarmEngine.shared
        // A repeating system alarm sends the alarm's own ID, so look up the ring by date.
        guard let event = engine.currentRing(for: aID) ?? UUID(uuidString: eventID).flatMap({ engine.event(withID: $0) }),
              !engine.isDone(event.alarmID, event.occurrence) else {
            // A one-time alarm is switched off when it is answered. Still on means this ring was not tracked.
            if let a = engine.alarm(aID), a.isEnabled, a.isOneTime {
                ring(FireEvent(alarmID: aID, date: Date(), kind: .main, occurrence: Date()))
            } else {
                refreshSchedule()
            }
            return
        }
        ring(event)
    }

    /// AlarmKit reports an alerting alarm while the app is open.
    func handleSystemAlert(systemID: UUID) {
        let engine = AlarmEngine.shared
        guard let e = engine.event(withID: systemID) ?? engine.currentRing(for: systemID) else { return }
        ring(e)
    }

    /// Called whenever the app becomes active: catches rings that fired while the app was closed,
    /// and logs alarms that were never dismissed as missed.
    func checkPendingRings() {
        WakeCheckCenter.shared.dropStale()
        guard ringing == nil else { return }
        let engine = AlarmEngine.shared
        let now = Date()
        let past = engine.scheduled.filter { $0.date <= now.addingTimeInterval(1) }
        guard !past.isEmpty else { return }

        for e in past where now.timeIntervalSince(e.date) > 20 * 60 {
            // One miss per occurrence, however many times it rang. Follow-ups may still be on their way.
            let more = engine.scheduled.contains { $0.alarmID == e.alarmID && $0.occurrence == e.occurrence && $0.date > now.addingTimeInterval(-20 * 60) }
            if e.kind != .smart, !more, !engine.isDone(e.alarmID, e.occurrence) {
                recordMissed(e)
                engine.markDone(e.alarmID, e.occurrence)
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
            AlarmEngine.shared.silenceSystem(for: event)
            AlarmEngine.shared.consume(event)
            return
        }
        guard AlarmEngine.shared.alarm(event.alarmID) != nil else {
            AlarmEngine.shared.consume(event)   // alarm was deleted
            return
        }
        AlarmEngine.shared.consume(event)
        WakeCheckCenter.shared.rang(event)
        showingSummary = false
        ringing = RingSession(event: event, isPreview: false)
    }

    func preview(_ snapshot: AlarmSnapshot) {
        let e = FireEvent(alarmID: UUID(), date: Date(), kind: .main, occurrence: Date())
        showingSummary = false
        ringing = RingSession(event: e, isPreview: true, previewConfig: snapshot)
    }

    // MARK: Outcomes

    /// Returns the history entry, so the summary can add a mood to it.
    @discardableResult
    func finish(session: RingSession, missionSeconds: Double, missionTypes: [String]) -> WakeRecord? {
        AlarmAudio.shared.stop()
        showingSummary = true
        guard !session.isPreview else { return nil }
        let e = session.event
        let engine = AlarmEngine.shared
        engine.silenceSystem(for: e)
        let a = engine.alarm(e.alarmID)
        let ctx = Persistence.context
        var record: WakeRecord?
        // Ringing again after a missed wake-up check belongs to the same morning.
        if e.kind != .recheck {
            let r = WakeRecord(alarmID: e.alarmID, label: a?.displayLabel ?? "Alarm", scheduledAt: e.occurrence,
                               dismissedAt: Date(), succeeded: true, snoozeCount: e.snoozes,
                               missionSeconds: missionSeconds, missionTypes: missionTypes)
            ctx.insert(r)
            record = r
        }
        endSleep()
        try? ctx.save()
        let checkMinutes = a?.isQuick == true ? 0 : (a?.wakeCheckMinutes ?? 0)
        let recordID = record?.id
        Task {
            await engine.complete(e)
            if checkMinutes > 0 {
                await WakeCheckCenter.shared.begin(alarmID: e.alarmID, recordID: recordID, label: a?.displayLabel ?? "Alarm",
                                                   minutes: checkMinutes, afterRecheck: e.kind == .recheck)
            }
        }
        return record
    }

    /// Waking up closes any open sleep session.
    private func endSleep() {
        NightRecorder.shared.stop(reason: "")
        guard AppSettings.autoLogSleep,
              let open = ((try? Persistence.context.fetch(FetchDescriptor<SleepSession>())) ?? []).first(where: { $0.end == nil })
        else { return }
        open.end = Date()
    }

    func snooze(session: RingSession, minutes: Int) {
        AlarmAudio.shared.stop()
        ringing = nil
        guard !session.isPreview else { return }
        AlarmEngine.shared.silenceSystem(for: session.event)
        Task { await AlarmEngine.shared.addSnooze(for: session.event, minutes: minutes) }
    }

    /// The 10 second hold. Ends everything for this alarm, without a wake-up check.
    func endForSafety(_ session: RingSession) {
        close()
        guard !session.isPreview else { return }
        AlarmEngine.shared.silenceSystem(for: session.event)
        WakeCheckCenter.shared.cancel(alarmID: session.event.alarmID)
        Task { await AlarmEngine.shared.complete(session.event) }
    }

    /// The alarm rang for as long as the user allows and nobody answered.
    func giveUp(_ session: RingSession) {
        close()
        guard !session.isPreview else { return }
        AlarmEngine.shared.silenceSystem(for: session.event)
        recordMissed(session.event)
    }

    func close() {
        AlarmAudio.shared.stop()
        ringing = nil
        showingSummary = false
    }

    private func recordMissed(_ e: FireEvent) {
        let engine = AlarmEngine.shared
        if e.kind != .recheck {
            let ctx = Persistence.context
            ctx.insert(WakeRecord(alarmID: e.alarmID, label: engine.alarm(e.alarmID)?.displayLabel ?? "Alarm", scheduledAt: e.occurrence,
                                  dismissedAt: nil, succeeded: false, snoozeCount: e.snoozes))
            try? ctx.save()
        } else {
            WakeCheckCenter.shared.rang(e)
        }
        // Mark it right away so it isn't logged twice.
        engine.markDone(e.alarmID, e.occurrence)
        Task { await engine.complete(e) }
    }
}
