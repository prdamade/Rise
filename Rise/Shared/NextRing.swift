import Foundation

/// The next alarm, shared with the widget through the App Group.
struct NextRing: Codable, Equatable {
    static let group = "group.com.rise.alarm"
    static let key = "nextRing"
    static let widgetKind = "NextAlarm"
    var date: Date
    var label: String

    static func load() -> NextRing? {
        guard let data = UserDefaults(suiteName: group)?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(NextRing.self, from: data)
    }
}
