import Foundation
import AVFoundation
import SwiftData

/// Generates sleep sounds live (no audio files needed) and runs a sleep timer.
@MainActor
final class NoiseEngine: ObservableObject {
    static let shared = NoiseEngine()

    enum Kind: String, CaseIterable, Identifiable {
        case white, pink, brown, rain, ocean, fan
        var id: String { rawValue }
        var title: String {
            switch self {
            case .white: return "White Noise"
            case .pink: return "Pink Noise"
            case .brown: return "Brown Noise"
            case .rain: return "Rain"
            case .ocean: return "Ocean"
            case .fan: return "Fan"
            }
        }
        var icon: String {
            switch self {
            case .white: return "waveform"
            case .pink: return "waveform.path"
            case .brown: return "water.waves"
            case .rain: return "cloud.rain.fill"
            case .ocean: return "beach.umbrella.fill"
            case .fan: return "fan.fill"
            }
        }
    }

    @Published private(set) var playing: Kind?
    @Published private(set) var timerEnd: Date?
    @Published var volume: Float = 0.6 {
        didSet { engine.mainMixerNode.outputVolume = volume }
    }

    private let engine = AVAudioEngine()
    private var node: AVAudioSourceNode?
    private let generator = NoiseGenerator()
    private var stopTask: Task<Void, Never>?

    private var session: ListeningSession?
    private var checkpointTask: Task<Void, Never>?
    private var interruptionObserver: NSObjectProtocol?

    private init() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let value = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  value == AVAudioSession.InterruptionType.began.rawValue else { return }
            Task { @MainActor in self?.stop() }
        }
    }

    // Persist elapsed time only. A force quit can lose at most the last checkpoint
    // interval during normal playback and never adds time until the next launch.
    func checkpoint(at now: Date = Date()) {
        guard let session else { return }
        let end = min(now, timerEnd ?? now)
        guard end > session.end else { return }
        session.end = end
        try? Persistence.context.save()
    }

    private func beginListening(_ kind: Kind, at now: Date) {
        let entry = ListeningSession(sound: kind.rawValue, start: now, end: now)
        Persistence.context.insert(entry)
        session = entry
        checkpointTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                guard let self else { return }
                guard self.engine.isRunning else { self.stop(); return }
                self.checkpoint()
            }
        }
    }

    func play(_ kind: Kind, minutes: Int?) {
        if playing != nil { stop() }
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? s.setActive(true)

        generator.kind = kind.rawValue
        if node == nil {
            let sr = engine.outputNode.outputFormat(forBus: 0).sampleRate
            let rate = sr > 0 ? sr : 44_100
            generator.sampleRate = rate
            let n = NoiseEngine.makeNode(generator)
            let fmt = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)
            engine.attach(n)
            engine.connect(n, to: engine.mainMixerNode, format: fmt)
            node = n
        }
        engine.mainMixerNode.outputVolume = volume
        do { try engine.start() } catch { return }
        guard engine.isRunning else { return }
        playing = kind
        beginListening(kind, at: Date())
        setTimer(minutes)
    }

    func setTimer(_ minutes: Int?) {
        stopTask?.cancel()
        engine.mainMixerNode.outputVolume = volume
        guard let m = minutes, m > 0 else { timerEnd = nil; return }
        let end = Date().addingTimeInterval(Double(m) * 60)
        timerEnd = end
        stopTask = Task { [weak self] in
            let wait = max(0, end.timeIntervalSinceNow - 20)
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            // 20 second fade-out.
            let startVol = self.volume
            for i in 0..<40 {
                guard !Task.isCancelled else { return }
                self.engine.mainMixerNode.outputVolume = startVol * Float(40 - i) / 40
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
            guard !Task.isCancelled else { return }
            self.stop()
        }
    }

    func stop() {
        checkpoint()
        checkpointTask?.cancel()
        checkpointTask = nil
        session = nil
        stopTask?.cancel()
        stopTask = nil
        engine.stop()
        engine.mainMixerNode.outputVolume = volume
        playing = nil
        timerEnd = nil
    }

    /// Built outside the main actor: the render block runs on the real-time audio thread.
    nonisolated private static func makeNode(_ gen: NoiseGenerator) -> AVAudioSourceNode {
        AVAudioSourceNode { _, _, frameCount, audioBufferList -> OSStatus in
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            for frame in 0..<Int(frameCount) {
                let v = gen.next()
                for buffer in abl {
                    let p = UnsafeMutableBufferPointer<Float>(buffer)
                    if frame < p.count { p[frame] = v }
                }
            }
            return noErr
        }
    }
}

/// Noise synthesis. Only touched from the audio thread after setup.
final class NoiseGenerator: @unchecked Sendable {
    var kind: String = "white"
    var sampleRate: Double = 44_100

    private var b0: Float = 0, b1: Float = 0, b2: Float = 0, b3: Float = 0, b4: Float = 0, b5: Float = 0, b6: Float = 0
    private var brown: Float = 0
    private var t: Double = 0
    private var drop: Float = 0
    private var lp: Float = 0
    private var seed: UInt32 = 22_222

    private func white() -> Float {
        // xorshift: fast and allocation-free for the audio thread
        seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
        return Float(seed) / Float(UInt32.max) * 2 - 1
    }

    private func pink(_ w: Float) -> Float {
        b0 = 0.99886 * b0 + w * 0.0555179
        b1 = 0.99332 * b1 + w * 0.0750759
        b2 = 0.96900 * b2 + w * 0.1538520
        b3 = 0.86650 * b3 + w * 0.3104856
        b4 = 0.55000 * b4 + w * 0.5329522
        b5 = -0.7616 * b5 - w * 0.0168980
        let out = b0 + b1 + b2 + b3 + b4 + b5 + b6 + w * 0.5362
        b6 = w * 0.115926
        return out * 0.11
    }

    private func brownStep(_ w: Float) -> Float {
        brown = (brown + 0.02 * w) / 1.02
        return brown * 3.5
    }

    func next() -> Float {
        let w = white()
        t += 1 / sampleRate
        switch kind {
        case "pink":
            return pink(w) * 0.8
        case "brown":
            return brownStep(w) * 0.8
        case "rain":
            // Pink bed plus random droplets.
            if white() > 0.9993 { drop = 0.6 + 0.4 * abs(white()) }
            drop *= 0.992
            lp += 0.35 * (w - lp)
            return pink(w) * 0.55 + (w - lp) * drop * 0.5
        case "ocean":
            // Brown noise swelling on a ~9 second wave.
            let swell = Float(0.5 + 0.5 * sin(2 * Double.pi * t / 9.0))
            let env = 0.25 + 0.75 * swell * swell
            return (brownStep(w) * 0.7 + pink(w) * 0.25) * env
        case "fan":
            lp += 0.08 * (w - lp)
            let hum = Float(sin(2 * Double.pi * 60 * t)) * 0.02
            return lp * 1.6 + hum
        default:
            return w * 0.35
        }
    }
}
