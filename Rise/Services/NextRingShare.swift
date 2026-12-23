import Foundation
import WidgetKit

/// Tells the widget about the next ring. Does nothing when the app was signed without its App Group.
enum NextRingShare {
    static func update(_ event: FireEvent?, label: String?) {
        guard FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: NextRing.group) != nil,
              let store = UserDefaults(suiteName: NextRing.group) else { return }
        let next = event.map { NextRing(date: $0.date, label: label ?? "Alarm") }
        guard next != NextRing.load() else { return }
        store.set(next.flatMap { try? JSONEncoder().encode($0) }, forKey: NextRing.key)
        WidgetCenter.shared.reloadTimelines(ofKind: NextRing.widgetKind)
    }
}
