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
    static let showWeather = "weatherConsentV2"
    static let writeHealth = "writeSleepToHealth"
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
    static let missionVolume = "missionVolume"      // 0...1 share of the alarm volume
    static let editLock = "editLockMinutes"         // 0 = off
    static let recordSnoring = "recordSnoring"
    static let clipDays = "clipDays"
    static let customOrder = "customOrder"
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
    static var missionVolume: Double { d.object(forKey: Keys.missionVolume) as? Double ?? 0.25 }
    static var editLock: Int { d.integer(forKey: Keys.editLock) }
    static var recordSnoring: Bool { d.bool(forKey: Keys.recordSnoring) }
    static var clipDays: Int { d.object(forKey: Keys.clipDays) as? Int ?? 7 }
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
    private var hex: (light: UInt32, dark: UInt32) {
        switch self {
        case .sunrise: return (0xB54F00, 0xFF8C33)
        case .indigo: return (0x5A57F1, 0x8B89F5)
        case .ocean: return (0x0B6FC4, 0x2F99F3)
        case .mint: return (0x1A7A64, 0x29C29E)
        case .rose: return (0xD90D3A, 0xF66383)
        case .graphite: return (0x686D78, 0x90959F)
        }
    }
    /// Text, icons and tints on a card or page.
    var color: Color { .adaptive(light: hex.light, dark: hex.dark) }
    /// Behind white text or icons. The same in light and dark.
    var fill: Color { Color(hex: hex.light) }
    var gradient: LinearGradient {
        LinearGradient(colors: [fill, fill.mix(black: 0.18)], startPoint: .topLeading, endPoint: .bottomTrailing)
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
        "What would make the next ten minutes feel good?",
        "Pick a song for the way you want this morning to sound.",
        "Give yourself a moment to notice the light outside.",
        "Leave a little room for something unexpected today.",
        "Think of one thing you can finish before your first break.",
        "What would you like to remember about today?",
        "Who would enjoy a good morning message from you?",
        "Take a little of this quiet with you.",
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
