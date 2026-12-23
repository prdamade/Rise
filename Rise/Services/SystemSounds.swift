import Foundation
import AVFoundation

/// Finds or prepares the file iOS plays for a system alarm. iOS only plays wav, caf or aiff files up to 30 seconds,
/// so longer or compressed files get a trimmed copy, and "Extra loud" gets a boosted one.
enum SystemSounds {
    static let prefix = "prepared__"
    private static let maxSeconds = 29.0

    /// The sound that rings for this event. "Surprise me" changes by date.
    static func soundID(for soundID: String, alarmID: UUID, date: Date) -> String {
        guard soundID == SoundChoice.random else { return soundID }
        let favorites = SoundLibrary.all.filter { AppSettings.favoriteSounds.contains($0.id) }
        let pool = favorites.count >= 2 ? favorites : SoundLibrary.builtIn.filter { $0.category != .nature && $0.category != .gentle }
        return SoundChoice.pick(from: pool.map(\.id), alarmID: alarmID, date: date) ?? "classic"
    }

    @MainActor
    static func fileName(for alarm: Alarm, event: FireEvent) async -> String {
        if event.kind == .smart { return SoundLibrary.sound("sunrise").fileName }
        let id = soundID(for: alarm.soundID, alarmID: alarm.id, date: event.occurrence)
        let sound = SoundLibrary.sound(id), loud = alarm.extraLoud
        if !loud && !sound.isCustom { return sound.fileName }
        let prepared = await Task.detached(priority: .userInitiated) { prepare(sound, loud: loud) }.value
        return prepared ?? SoundLibrary.builtIn[0].fileName
    }

    /// The file to play inside the app.
    static func playbackURL(for id: String, loud: Bool) -> URL? {
        let sound = SoundLibrary.sound(id)
        if loud, let name = prepare(sound, loud: true) { return SoundLibrary.customDirectory.appendingPathComponent(name) }
        return SoundLibrary.url(for: sound.id)
    }

    static func prepare(_ sound: AlarmSound, loud: Bool) -> String? {
        guard let source = SoundLibrary.url(for: sound.id), let file = try? AVAudioFile(forReading: source) else { return nil }
        let rate = file.processingFormat.sampleRate
        let seconds = Double(file.length) / rate
        if !loud, seconds <= 30, ["wav", "caf", "aif", "aiff"].contains(source.pathExtension.lowercased()) { return sound.fileName }

        let size = (try? FileManager.default.attributesOfItem(atPath: source.path)[.size] as? Int) ?? 0
        let base = (sound.fileName as NSString).deletingPathExtension
        let name = "\(prefix)\(loud ? "loud" : "plain")_\(size)_\(base).wav"
        let target = SoundLibrary.customDirectory.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: target.path) { return name }

        let frames = AVAudioFrameCount(min(Double(file.length), maxSeconds * rate))
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames),
              (try? file.read(into: buffer, frameCount: frames)) != nil, let channels = buffer.floatChannelData else { return nil }
        let count = Int(buffer.frameLength), width = Int(file.processingFormat.channelCount)
        var mono = [Float](repeating: 0, count: count)
        for c in 0..<width { for i in 0..<count { mono[i] += channels[c][i] / Float(width) } }
        if loud { mono = LoudnessBoost.process(mono, sampleRate: rate) }
        if seconds > maxSeconds {
            // Fade the cut end so the loop does not click.
            let fade = min(count, Int(rate * 0.4))
            for i in 0..<fade { mono[count - 1 - i] *= Float(i) / Float(fade) }
        }
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
                                       AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false]
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false),
              let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)) else { return nil }
        out.frameLength = AVAudioFrameCount(count)
        mono.withUnsafeBufferPointer { out.floatChannelData![0].update(from: $0.baseAddress!, count: count) }
        // Write to a temporary name first, so a half-written file is never used.
        let draft = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        do {
            // The file is only complete once the writer is released.
            try autoreleasepool {
                let writer = try AVAudioFile(forWriting: draft, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
                try writer.write(from: out)
            }
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: draft, to: target)
            return name
        } catch {
            try? FileManager.default.removeItem(at: draft)
            return nil
        }
    }

    static func removePrepared(for sound: AlarmSound) {
        let base = (sound.fileName as NSString).deletingPathExtension
        let dir = SoundLibrary.customDirectory
        for file in (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        where file.hasPrefix(prefix) && file.hasSuffix("_\(base).wav") {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(file))
        }
    }
}
