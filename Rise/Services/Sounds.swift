import Foundation
import AVFoundation
import AudioToolbox
import UIKit

struct AlarmSound: Identifiable, Hashable {
    let id: String
    let name: String
    let category: SoundCategory
    /// File name used by the system alert (bundle or Library/Sounds).
    let fileName: String
    let isCustom: Bool
}

enum SoundCategory: String, CaseIterable, Identifiable {
    case classic = "Classic"
    case gentle = "Gentle"
    case nature = "Nature"
    case electronic = "Electronic"
    case loud = "Loud"
    case custom = "My Sounds"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .classic: return "bell.fill"
        case .gentle: return "sunrise.fill"
        case .nature: return "leaf.fill"
        case .electronic: return "waveform"
        case .loud: return "exclamationmark.triangle.fill"
        case .custom: return "music.note"
        }
    }
}

enum SoundLibrary {
    static let builtIn: [AlarmSound] = [
        s("classic", "Classic Beep", .classic),
        s("digital", "Digital Watch", .classic),
        s("buzzer", "Buzzer", .classic),
        s("bell", "Twin Bell", .classic),
        s("chime", "Morning Chime", .gentle),
        s("marimba", "Marimba Rise", .gentle),
        s("sunrise", "Sunrise Pad", .gentle),
        s("harp", "Soft Harp", .gentle),
        s("birds", "Birdsong", .nature),
        s("ocean", "Ocean Waves", .nature),
        s("rain", "Rainfall", .nature),
        s("stream", "Forest Stream", .nature),
        s("pulse", "Pulse", .electronic),
        s("arcade", "Arcade", .electronic),
        s("synth", "Synth Rise", .electronic),
        s("airraid", "Harbor Call", .loud),
        s("siren", "Siren", .loud),
        s("klaxon", "Klaxon", .loud),
        s("fire", "Fire Drill", .loud),
        s("kitchen", "Kitchen Timer", .classic),
        s("rotary", "Rotary Phone", .classic),
        s("clocktower", "Clock Tower", .classic),
        s("oven", "Oven Beep", .classic),
        s("strings", "Folk Strings", .gentle),
        s("glassbowl", "Glass Bowls", .gentle),
        s("warmlight", "Warm Light", .gentle),
        s("kalimba", "Kalimba", .gentle),
        s("garden", "Garden Birds", .nature),
        s("crickets", "Night Crickets", .nature),
        s("rooster", "Rooster", .nature),
        s("windchime", "Wind Chimes", .nature),
        s("neon", "Neon", .electronic),
        s("nightdrive", "Night Drive", .electronic),
        s("glitter", "Glitter", .electronic),
        s("liftoff", "Lift Off", .electronic),
        s("evacuate", "Evacuate", .loud),
        s("trainhorn", "Train Horn", .loud),
        s("yelp", "Yelp", .loud),
        s("drumline", "Drumline", .loud),
        s("schoolbell", "School Bell", .loud),
    ]

    private static func s(_ id: String, _ name: String, _ c: SoundCategory) -> AlarmSound {
        AlarmSound(id: id, name: name, category: c, fileName: "\(id).wav", isCustom: false)
    }

    /// iOS plays custom alert sounds from Library/Sounds.
    static var customDirectory: URL {
        let lib = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        let dir = lib.appendingPathComponent("Sounds", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var custom: [AlarmSound] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: customDirectory.path)) ?? []
        return files.filter { !$0.hasPrefix(SystemSounds.prefix) }.sorted().map {
            AlarmSound(id: "custom:\($0)", name: ($0 as NSString).deletingPathExtension,
                       category: .custom, fileName: $0, isCustom: true)
        }
    }

    static var all: [AlarmSound] { builtIn + custom }

    static func sound(_ id: String) -> AlarmSound {
        all.first { $0.id == id } ?? builtIn[0]
    }

    /// Display name, including "Surprise me".
    static func name(_ id: String) -> String { id == SoundChoice.random ? "Surprise me" : sound(id).name }

    static func url(for id: String) -> URL? {
        let snd = sound(id)
        if snd.isCustom { return customDirectory.appendingPathComponent(snd.fileName) }
        return Bundle.main.url(forResource: snd.id, withExtension: "wav")
    }

    /// Copies an imported audio file into Library/Sounds. Returns the new sound ID.
    static func importSound(from url: URL) throws -> String {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let dest = customDirectory.appendingPathComponent(url.lastPathComponent)
        if FileManager.default.fileExists(atPath: dest.path) { try FileManager.default.removeItem(at: dest) }
        try FileManager.default.copyItem(at: url, to: dest)
        return "custom:\(url.lastPathComponent)"
    }

    static func deleteCustom(_ id: String) {
        let snd = sound(id)
        guard snd.isCustom else { return }
        SystemSounds.removePrepared(for: snd)
        try? FileManager.default.removeItem(at: customDirectory.appendingPathComponent(snd.fileName))
    }

    /// Duration in seconds, used to warn that system alerts only play the first 30s.
    static func duration(of id: String) -> Double {
        guard let u = url(for: id), let p = try? AVAudioPlayer(contentsOf: u) else { return 0 }
        return p.duration
    }
}

/// Plays the alarm inside the app: looping, gradual volume, vibration.
@MainActor
final class AlarmAudio: ObservableObject {
    static let shared = AlarmAudio()

    @Published private(set) var isPlaying = false
    @Published private(set) var previewingID: String?

    private var player: AVAudioPlayer?
    private var previewPlayer: AVAudioPlayer?
    private var rampTimer: Timer?
    private var vibeTimer: Timer?
    private var targetVolume: Float = 1
    private var ducked = false

    private func activateSession() {
        // .playback ignores the ring/silent switch. While listening for snoring, the shared setup keeps the microphone on.
        try? SleepAudioSession.activate(options: [.duckOthers])
    }

    func start(soundID: String, volume: Double, gradualSeconds: Int?, vibrate: Bool, loud: Bool = false) {
        stop()
        activateSession()
        targetVolume = Float(max(0.05, min(1, volume)))
        if let u = SystemSounds.playbackURL(for: soundID, loud: loud), let p = try? AVAudioPlayer(contentsOf: u) {
            player = p
        } else if let u = SoundLibrary.url(for: "classic"), let p = try? AVAudioPlayer(contentsOf: u) {
            player = p
        }
        guard let p = player else { return }
        p.numberOfLoops = -1
        let ramp = Double(gradualSeconds ?? 0)
        p.volume = ramp > 0 ? 0.05 : targetVolume
        p.play()
        isPlaying = true

        if ramp > 0 {
            let start = Date()
            rampTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] t in
                Task { @MainActor in
                    guard let self, let p = self.player else { t.invalidate(); return }
                    if self.ducked { return }
                    let f = min(1, Date().timeIntervalSince(start) / ramp)
                    p.volume = Float(0.05 + (Double(self.targetVolume) - 0.05) * f)
                    if f >= 1 { t.invalidate() }
                }
            }
        }
        if vibrate {
            vibeTimer = Timer.scheduledTimer(withTimeInterval: 1.6, repeats: true) { _ in
                AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
            }
            AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
        }
    }

    /// Use the volume chosen in Settings while a mission is in progress.
    func duck(_ on: Bool) {
        ducked = on
        player?.setVolume(on ? targetVolume * Float(AppSettings.missionVolume) : targetVolume, fadeDuration: 0.4)
    }

    func stop() {
        rampTimer?.invalidate(); rampTimer = nil
        vibeTimer?.invalidate(); vibeTimer = nil
        player?.stop()
        player = nil
        ducked = false
        isPlaying = false
    }

    func preview(_ id: String) {
        if previewingID == id { stopPreview(); return }
        stopPreview()
        activateSession()
        guard let u = SoundLibrary.url(for: id), let p = try? AVAudioPlayer(contentsOf: u) else { return }
        p.volume = 0.35
        p.play()
        previewPlayer = p
        previewingID = id
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            if self?.previewingID == id { self?.stopPreview() }
        }
    }

    func stopPreview() {
        previewPlayer?.stop()
        previewPlayer = nil
        previewingID = nil
    }
}
