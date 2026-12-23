#if canImport(AlarmKit)
import Foundation
import SwiftUI
import AlarmKit
import AppIntents
import ActivityKit

@available(iOS 26.0, *)
struct RiseAlarmMetadata: AlarmMetadata {
    var alarmID: String = ""
}

/// Runs when the user taps the alarm's button on the Lock Screen / Dynamic Island.
/// It opens Wake so the wake-up mission can start.
@available(iOS 26.0, *)
struct OpenMissionIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Start Wake-Up Mission"
    static var description = IntentDescription("Opens Wake to finish your wake-up mission.")
    static var openAppWhenRun: Bool = true
    static var isDiscoverable: Bool = false

    @Parameter(title: "Event ID")
    var eventID: String

    @Parameter(title: "Alarm ID")
    var alarmID: String

    init() {}

    init(eventID: String, alarmID: String) {
        self.eventID = eventID
        self.alarmID = alarmID
    }

    func perform() async throws -> some IntentResult {
        let e = eventID
        let a = alarmID
        await MainActor.run {
            AppRouter.shared.handleFired(eventID: e, alarmID: a)
        }
        return .result()
    }
}

@available(iOS 26.0, *)
@MainActor
enum AlarmKitBridge {
    static var isAuthorized: Bool {
        AlarmManager.shared.authorizationState == .authorized
    }

    static func requestAuthorization() async -> Bool {
        do {
            let state = try await AlarmManager.shared.requestAuthorization()
            return state == .authorized
        } catch {
            return false
        }
    }

    static func schedule(_ e: FireEvent, alarm: Alarm, title: String, soundFile: String, tint: Color) async throws {
        let stopButton = AlarmButton(text: "Wake Up", textColor: .white, systemImageName: "sun.max.fill")
        let alert = AlarmPresentation.Alert(title: "\(title)", stopButton: stopButton)
        let attributes = AlarmAttributes<RiseAlarmMetadata>(
            presentation: AlarmPresentation(alert: alert),
            metadata: RiseAlarmMetadata(alarmID: e.alarmID.uuidString),
            tintColor: tint)
        let config = AlarmManager.AlarmConfiguration<RiseAlarmMetadata>(
            countdownDuration: nil,
            schedule: e.weekly == true
                ? .relative(.init(time: .init(hour: alarm.hour, minute: alarm.minute),
                                  repeats: .weekly(alarm.repeatDays.compactMap(weekday))))
                : .fixed(e.date),
            attributes: attributes,
            stopIntent: OpenMissionIntent(eventID: e.systemID.uuidString, alarmID: e.alarmID.uuidString),
            secondaryIntent: nil,
            sound: .named(soundFile))
        _ = try await AlarmManager.shared.schedule(id: e.systemID, configuration: config)
    }

    /// 1 = Sunday ... 7 = Saturday
    private static func weekday(_ day: Int) -> Locale.Weekday? {
        let all: [Locale.Weekday] = [.sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday]
        return all.indices.contains(day - 1) ? all[day - 1] : nil
    }

    /// Every alarm iOS holds for the app, and whether it is sounding now.
    static func known() -> [UUID: Bool] {
        guard let alarms = try? AlarmManager.shared.alarms else { return [:] }
        return Dictionary(alarms.map { ($0.id, $0.state == .alerting) }, uniquingKeysWith: { a, b in a || b })
    }

    static func cancel(_ id: UUID) {
        try? AlarmManager.shared.cancel(id: id)
    }

    static func cancelAll() {
        guard let alarms = try? AlarmManager.shared.alarms else { return }
        for a in alarms {
            try? AlarmManager.shared.cancel(id: a.id)
        }
    }

    static func stop(_ id: UUID) {
        try? AlarmManager.shared.stop(id: id)
    }

    /// While Wake is open, an alerting system alarm switches straight to the in-app mission screen.
    static func observeAlerts(_ handler: @escaping @MainActor (UUID) -> Void) {
        Task {
            for await alarms in AlarmManager.shared.alarmUpdates {
                for a in alarms where a.state == .alerting {
                    await handler(a.id)
                }
            }
        }
    }
}
#endif
