import Foundation
import AVFoundation

// Render with the same generator as the iOS audio node, without audio hardware.
let original = ["white", "pink", "brown", "rain", "ocean", "fan"]
let additions: [SleepSound] = [.creek, .wind, .storm, .crickets, .fireplace, .train, .chimes, .keys, .drift]
let sounds = SleepSound.allCases
precondition(original.allSatisfy { SleepSound(rawValue: $0) != nil })
precondition(Set(sounds.map(\.title)).count == sounds.count)
precondition(sounds.allSatisfy { !$0.icon.isEmpty && !$0.title.isEmpty })

func render(_ sound: SleepSound, rate: Int, seconds: Int) -> [Float] {
    let generator = NoiseGenerator(sound, sampleRate: Double(rate))
    let samples = (0..<(rate * seconds)).map { _ in generator.next() }
    var energy = 0.0
    var peak: Float = 0
    var limited = 0
    for sample in samples {
        precondition(sample.isFinite && abs(sample) < 1, sound.title)
        peak = max(peak, abs(sample))
        if abs(sample) >= 0.98 { limited += 1 }
        energy += Double(sample * sample)
    }
    let rms = sqrt(energy / Double(samples.count))
    precondition(rms > 0.005 && rms < 0.3, "Unexpected level for \(sound.title)")
    precondition(limited < samples.count / 1000, "Frequent limiting for \(sound.title)")
    print("\(sound.title) @ \(rate) Hz: RMS \(rms), peak \(peak), limited \(limited)")
    return samples
}

let now = Date()
let year = Calendar.current.component(.year, from: now)
let middle = Calendar.current.date(from: DateComponents(year: year - 1, month: 6, day: 1))!
for sound in sounds {
    let history = RiseHistory(wakes: [], sleep: [], listening: [
        .init(start: middle, end: middle + 75, sound: sound.rawValue)
    ], missionCount: 9, now: now)
    let recap = history.recap(for: year - 1)
    precondition(recap.soundTime == 75 && recap.favorite.flatMap(SleepSound.init(rawValue:)) == sound)
}

for rate in [44100, 48000] {
    var distinct = Set<[Float]>()
    for sound in sounds {
        let samples = render(sound, rate: rate, seconds: 12)
        precondition(distinct.insert(Array(samples.prefix(4096))).inserted, "Duplicate sound \(sound.title)")
    }
}
print("Checked \(sounds.count) sleep sounds at both sample rates")

// Optional listening test artifact. Each excerpt has a short fade at the end.
if CommandLine.arguments.count > 1 {
    let url = URL(fileURLWithPath: CommandLine.arguments[1])
    let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    let file = try AVAudioFile(forWriting: url, settings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44100,
        AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false
    ])
    for sound in additions {
        let samples = render(sound, rate: 44100, seconds: 8)
        let count = AVAudioFrameCount(samples.count)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count)!
        buffer.frameLength = count
        let channel = buffer.floatChannelData![0]
        for i in samples.indices {
            let fade = min(1, Float(samples.count - i - 1) / 22050)
            channel[i] = samples[i] * fade
        }
        try file.write(from: buffer)
    }
}
