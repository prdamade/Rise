import SwiftUI
import UIKit

enum Keys {
    static let trainHorn = "nightTrainHorn"
    static let appearance = "appearance"            // 0 system, 1 light, 2 dark
    static let backgroundStrength = "wallpaperStrength"
    static let background = "landscape"
    static let accent = "accent"
    static let haptics = "haptics"
    static let userName = "userName"
    static let showWeather = "showWeather"
    static let fahrenheit = "fahrenheit"
    static let showQuotes = "showQuotes"
    static let defaultSound = "defaultSound"
    static let defaultSnooze = "defaultSnooze"
    static let defaultDifficulty = "defaultDifficulty"
    static let vacationUntil = "vacationUntil"      // TimeInterval since 1970, 0 = off
    static let favoriteSounds = "favoriteSounds"    // comma separated sound IDs
    static let bedtimeMinutes = "bedtimeMinutes"    // minutes after midnight
    static let wakeMinutes = "wakeMinutes"
    static let sleepGoalHours = "sleepGoalHours"
    static let bedtimeReminder = "bedtimeReminder"
    static let windDownMinutes = "windDownMinutes"
    static let onboarded = "onboarded"
    static let reduceMotion = "reduceAlarmMotion"
    static let largeMissionText = "largeMissionText"
    static let missionEscape = "missionEscape"
    static let autoLogSleep = "autoLogSleep"
}

enum AppSettings {
    static var d: UserDefaults { .standard }

    static var hapticsOn: Bool { d.object(forKey: Keys.haptics) as? Bool ?? true }
    static var userName: String { d.string(forKey: Keys.userName) ?? "" }
    static var defaultSound: String { d.string(forKey: Keys.defaultSound) ?? "classic" }
    static var defaultSnooze: Int { d.object(forKey: Keys.defaultSnooze) as? Int ?? 5 }
    static var defaultDifficulty: Difficulty {
        Difficulty(rawValue: d.object(forKey: Keys.defaultDifficulty) as? Int ?? 1) ?? .medium
    }
    static var vacationUntil: Date? {
        let t = d.double(forKey: Keys.vacationUntil)
        guard t > Date().timeIntervalSince1970 else { return nil }
        return Date(timeIntervalSince1970: t)
    }
    static var bedtimeMinutes: Int { d.object(forKey: Keys.bedtimeMinutes) as? Int ?? 23 * 60 }
    static var wakeMinutes: Int { d.object(forKey: Keys.wakeMinutes) as? Int ?? 7 * 60 }
    static var sleepGoalHours: Double { d.object(forKey: Keys.sleepGoalHours) as? Double ?? 8 }
    static var windDownMinutes: Int { d.object(forKey: Keys.windDownMinutes) as? Int ?? 30 }
    static var bedtimeReminder: Bool { d.object(forKey: Keys.bedtimeReminder) as? Bool ?? false }
    static var missionEscape: Bool { d.object(forKey: Keys.missionEscape) as? Bool ?? true }
    static var autoLogSleep: Bool { d.object(forKey: Keys.autoLogSleep) as? Bool ?? true }

    static var favoriteSounds: Set<String> {
        get { Set((d.string(forKey: Keys.favoriteSounds) ?? "").split(separator: ",").map(String.init)) }
        set { d.set(newValue.sorted().joined(separator: ","), forKey: Keys.favoriteSounds) }
    }
}

enum AccentTheme: String, CaseIterable, Identifiable {
    case sunrise, indigo, ocean, mint, rose, graphite
    var id: String { rawValue }
    var name: String { rawValue.capitalized }
    var color: Color {
        switch self {
        case .sunrise: return Color(red: 1.00, green: 0.55, blue: 0.20)
        case .indigo: return Color(red: 0.39, green: 0.38, blue: 0.95)
        case .ocean: return Color(red: 0.10, green: 0.56, blue: 0.95)
        case .mint: return Color(red: 0.16, green: 0.76, blue: 0.62)
        case .rose: return Color(red: 0.96, green: 0.33, blue: 0.47)
        case .graphite: return Color(red: 0.45, green: 0.47, blue: 0.52)
        }
    }
    var gradient: LinearGradient {
        LinearGradient(colors: [color, color.opacity(0.65)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    static var current: AccentTheme {
        AccentTheme(rawValue: UserDefaults.standard.string(forKey: Keys.accent) ?? "") ?? .sunrise
    }
}

@MainActor
enum Haptics {
    static func tap() {
        guard AppSettings.hapticsOn else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
    static func medium() {
        guard AppSettings.hapticsOn else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }
    static func heavy() {
        guard AppSettings.hapticsOn else { return }
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
    }
    static func selection() {
        guard AppSettings.hapticsOn else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }
    static func success() {
        guard AppSettings.hapticsOn else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
    static func error() {
        guard AppSettings.hapticsOn else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }
}

enum Quotes {
    static let all: [String] = [
        "Small wins before breakfast add up to a big life.",
        "You showed up. That's the hardest part done.",
        "Today is a fresh page. Write something good on it.",
        "Momentum starts with one decision: getting up.",
        "The quiet hours of the morning belong to you.",
        "Discipline is choosing what you want most over what you want now.",
        "Be the person your future self thanks.",
        "You can't hit snooze on your goals.",
        "Make your bed, drink some water, own the day.",
        "Progress, not perfection.",
        "Energy follows action. Move first, feel ready later.",
        "Every early morning is a vote for who you want to be.",
        "The day is long, but the first five minutes set the tone.",
        "Win the morning, win the day.",
        "Consistency beats intensity.",
        "Open the curtains. Let the day in.",
        "One more sunrise, one more chance.",
        "Your bed will still be there tonight.",
        "Start before you feel ready.",
        "Tiny habits, giant results.",
    ]

    static var today: String {
        let day = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0
        return all[day % all.count]
    }

    static func greeting(for date: Date = Date()) -> String {
        let h = Calendar.current.component(.hour, from: date)
        let base: String
        switch h {
        case 4..<12: base = "Good morning"
        case 12..<17: base = "Good afternoon"
        case 17..<22: base = "Good evening"
        default: base = "Good night"
        }
        let name = AppSettings.userName.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? base : "\(base), \(name)"
    }
}

extension Int {
    /// Minutes after midnight -> "11:00 PM" in the user's locale.
    var clockString: String {
        var c = DateComponents()
        c.hour = self / 60
        c.minute = self % 60
        let d = Calendar.current.date(from: c) ?? Date()
        return d.formatted(date: .omitted, time: .shortened)
    }
}

extension TimeInterval {
    /// "7h 25m"
    var hoursMinutes: String {
        let total = Int(self / 60)
        let h = total / 60, m = total % 60
        return h > 0 ? "\(h)h \(m)m" : "\(m)m"
    }
}
