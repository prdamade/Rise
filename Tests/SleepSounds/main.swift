import Foundation
import AVFoundation

// Render with the same generator as the iOS audio node, without audio hardware.
let original = ["white", "pink", "brown", "rain", "ocean", "fan"]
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

func renderMix(rate: Int, levels: [SleepSound: Float], horn: Bool, seconds: Int) -> [Float] {
    let mixer = SleepMixer(sampleRate: Double(rate))
    mixer.configure(levels: levels, horn: horn)
    return (0..<(seconds * rate)).map { index in
        if index % 256 == 0 { mixer.beginBuffer() }
        return mixer.next()
    }
}
for rate in [44100, 48000] {
    let plain = renderMix(rate: rate, levels: [.train: 1], horn: false, seconds: 3)
    let train = renderMix(rate: rate, levels: [.train: 1], horn: true, seconds: 3)
    precondition(plain != train && plain.prefix(rate / 2) == train.prefix(rate / 2))
    let rain = renderMix(rate: rate, levels: [.rain: 1], horn: true, seconds: 3)
    precondition(rain == renderMix(rate: rate, levels: [.rain: 1], horn: false, seconds: 3))
    let pair = renderMix(rate: rate, levels: [.train: 0.5, .rain: 0.5], horn: false, seconds: 3)
    for i in pair.indices {
        precondition(abs(pair[i] - (rain[i] + plain[i]) * 0.5) < 0.0001)
    }
    let full = renderMix(rate: rate, levels: Dictionary(uniqueKeysWithValues: sounds.map { ($0, 1) }),
                         horn: true, seconds: 3)
    precondition(full.allSatisfy { $0.isFinite && abs($0) < 1 })
    let live = SleepMixer(sampleRate: Double(rate))
    live.configure(levels: [.train: 1], horn: true)
    live.beginBuffer()
    for _ in 0..<rate { _ = live.next() }
    live.configure(levels: [:], horn: true)
    live.beginBuffer()
    for _ in 0..<rate { _ = live.next() }
    precondition(live.next() == 0)
}
do {
    // The horn is the only difference between these two mixes, so what is left over shows when it sounds.
    let rate = 44100, seconds = 60
    let plain = renderMix(rate: rate, levels: [.train: 1], horn: false, seconds: seconds)
    let train = renderMix(rate: rate, levels: [.train: 1], horn: true, seconds: seconds)
    let sounding = (0..<seconds).map { s in
        (s * rate..<(s + 1) * rate).contains { abs(train[$0] - plain[$0]) > 0.01 }
    }
    let starts = (0..<seconds).filter { sounding[$0] && ($0 == 0 || !sounding[$0 - 1]) && !($0 > 1 && sounding[$0 - 2]) }
    print("Horn starts at seconds \(starts)")
    precondition(starts.count == 3 && zip(starts, starts.dropFirst()).allSatisfy { $1 - $0 == Int(SleepMixer.hornInterval) })
    precondition(sounding.filter { $0 }.count <= 24, "Leave quiet track between calls")
}
let overlap = RiseHistory(wakes: [], sleep: [], listening: [
    .init(start: middle, end: middle + 120, sound: "train"),
    .init(start: middle + 60, end: middle + 240, sound: "rain")
], missionCount: 9, now: now).recap(for: year - 1)
precondition(overlap.soundTime == 240 && overlap.favorite == "rain" && overlap.favoriteTime == 180)
print("Mix, horn, silence, level and overlapping history tests passed")

// Optional listening test artifact. Each excerpt has a short fade at the end.
if CommandLine.arguments.count > 1 {
    let url = URL(fileURLWithPath: CommandLine.arguments[1])
    let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    let file = try AVAudioFile(forWriting: url, settings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44100,
        AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false
    ])
    let excerpts = sounds.map { render($0, rate: 44100, seconds: 8) } + [
        renderMix(rate: 44100, levels: [.train: 1, .rain: 0.42, .drift: 0.36], horn: true, seconds: 12)
    ]
    for samples in excerpts {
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
