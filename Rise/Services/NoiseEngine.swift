import Foundation
import AVFoundation
import SwiftData

/// Generates sleep sounds live (no audio files needed) and runs a sleep timer.
@MainActor
final class NoiseEngine: ObservableObject {
    static let shared = NoiseEngine()

    @Published private(set) var playing: SleepSound?
    @Published private(set) var timerEnd: Date?
    @Published var volume: Float = 0.6 {
        didSet { engine.mainMixerNode.outputVolume = volume }
    }

    private let engine = AVAudioEngine()
    private var node: AVAudioSourceNode?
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

    private func beginListening(_ kind: SleepSound, at now: Date) {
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

    func play(_ kind: SleepSound, minutes: Int?) {
        if playing != nil { stop() }
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? s.setActive(true)

        // A fresh source isolates filter state and envelopes when switching sounds.
        let sr = engine.outputNode.outputFormat(forBus: 0).sampleRate
        let rate = sr > 0 ? sr : 44_100
        let n = NoiseEngine.makeNode(NoiseGenerator(kind, sampleRate: rate))
        let fmt = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)
        engine.attach(n)
        engine.connect(n, to: engine.mainMixerNode, format: fmt)
        node = n
        engine.mainMixerNode.outputVolume = volume
        do { try engine.start() } catch { stop(); return }
        guard engine.isRunning else { stop(); return }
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
        if let node { engine.detach(node) }
        node = nil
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
