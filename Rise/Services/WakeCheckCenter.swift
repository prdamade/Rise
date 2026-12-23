import Foundation
import SwiftData
import UserNotifications

/// Runs the "are you up?" question after an alarm. The ring for no answer is booked before the question appears,
/// so it works even if the app is closed.
@MainActor
final class WakeCheckCenter: ObservableObject {
    static let shared = WakeCheckCenter()
    static let category = "WAKECHECK"
    static let confirmAction = "WAKECHECK_UP"

    @Published private(set) var pending: WakeCheck?
    @Published private(set) var now = Date()
    private var ticker: Timer?
    private let key = "wakeCheck.pending"
    private let notificationID = "wake-check"

    private init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode(WakeCheck.self, from: data) {
            pending = saved
            startTicking()
        }
    }

    var asking: WakeCheck? { pending.flatMap { $0.state(at: now) == .asking ? $0 : nil } }
    var waiting: WakeCheck? { pending.flatMap { $0.state(at: now) == .waiting ? $0 : nil } }

    static func registerActions() {
        let up = UNNotificationAction(identifier: confirmAction, title: "I'm up", options: [])
        UNUserNotificationCenter.current().setNotificationCategories(
            [UNNotificationCategory(identifier: category, actions: [up], intentIdentifiers: [], options: [])])
    }

    func begin(alarmID: UUID, recordID: UUID?, label: String, minutes: Int, afterRecheck: Bool) async {
        let previous = pending?.alarmID == alarmID ? pending : lastMissed
        let round = afterRecheck ? (previous?.round ?? 1) + 1 : 1
        guard round <= WakeCheck.maxRounds else { set(nil); return }
        if let open = pending { await AlarmEngine.shared.removeRecheck(open) }
        let check = WakeCheck(alarmID: alarmID, recordID: recordID ?? previous?.recordID, label: label,
                              due: Date().addingTimeInterval(Double(minutes) * 60), round: round)
        set(check)
        await AlarmEngine.shared.addRecheck(check)
        let c = UNMutableNotificationContent()
        c.title = "Are you up?"
        c.body = "Tap I'm up within \(WakeCheck.answerSeconds) seconds, or \(label) rings again."
        c.sound = .default
        c.interruptionLevel = .timeSensitive
        c.categoryIdentifier = Self.category
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, check.due.timeIntervalSinceNow), repeats: false)
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: notificationID, content: c, trigger: trigger))
    }

    /// "I'm up", from the app or the notification.
    func confirm() async {
        guard let check = pending, check.state(at: Date()) != .missed else { return }
        mark(check, "passed")
        set(nil)
        await AlarmEngine.shared.removeRecheck(check)
        Haptics.success()
    }

    private var lastMissed: WakeCheck?

    /// The alarm started ringing. If that is the answer to a missed check, remember it for the next round.
    func rang(_ event: FireEvent) {
        guard let check = pending, check.alarmID == event.alarmID else { return }
        if event.kind == .recheck || event.occurrence == check.deadline {
            mark(check, "missed")
            lastMissed = check
        }
        set(nil)
    }

    /// The alarm was switched off, deleted, or ended for safety.
    func cancel(alarmID: UUID) {
        guard let check = pending, check.alarmID == alarmID else { return }
        set(nil)
        Task { await AlarmEngine.shared.removeRecheck(check) }
    }

    func reset() { set(nil); lastMissed = nil }

    /// Nobody opened the app after the question and its ring. Do not carry it into another day.
    func dropStale() {
        if let check = pending, Date().timeIntervalSince(check.deadline) > 40 * 60 { set(nil) }
    }

    private func mark(_ check: WakeCheck, _ result: String) {
        guard let id = check.recordID,
              let record = ((try? Persistence.context.fetch(FetchDescriptor<WakeRecord>())) ?? []).first(where: { $0.id == id }) else { return }
        // One missed check stays on the record even if a later round passes.
        if record.wakeCheck != "missed" { record.wakeCheck = result }
        try? Persistence.context.save()
    }

    private func set(_ check: WakeCheck?) {
        pending = check
        now = Date()
        UserDefaults.standard.set(check.flatMap { try? JSONEncoder().encode($0) }, forKey: key)
        if check == nil {
            ticker?.invalidate()
            ticker = nil
            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: [notificationID])
            center.removeDeliveredNotifications(withIdentifiers: [notificationID])
        } else {
            startTicking()
        }
    }

    private func startTicking() {
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            Task { @MainActor in WakeCheckCenter.shared.now = Date() }
        }
    }
}
