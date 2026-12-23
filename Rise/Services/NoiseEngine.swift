import Foundation
import AVFoundation
import SwiftData

/// Generates sleep sounds live (no audio files needed) and runs a sleep timer.
@MainActor
final class NoiseEngine: ObservableObject {
    static let shared = NoiseEngine()

    @Published private(set) var levels: [SleepSound: Float] = [:]
    @Published private(set) var playbackError: String?
    @Published var trainHorn = UserDefaults.standard.bool(forKey: Keys.trainHorn) {
        didSet {
            UserDefaults.standard.set(trainHorn, forKey: Keys.trainHorn)
            updateMix()
        }
    }
    private var fade: Float = 1
    private var mixer: SleepMixer?
    @Published private(set) var timerEnd: Date?
    @Published var volume: Float = 0.6 {
        didSet { engine.mainMixerNode.outputVolume = volume * fade }
    }

    private let engine = AVAudioEngine()
    private var node: AVAudioSourceNode?
    private var stopTask: Task<Void, Never>?

    private var sessions: [SleepSound: ListeningSession] = [:]
    private var checkpointTask: Task<Void, Never>?
    private var interruptionObserver: NSObjectProtocol?
    private var routeObserver: NSObjectProtocol?

    private init() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let value = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  value == AVAudioSession.InterruptionType.began.rawValue else { return }
            Task { @MainActor in self?.stop() }
        }
        // Starting to listen for snoring changes the audio setup and pauses this engine. Pick the sound up again.
        routeObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.levels.isEmpty, !self.engine.isRunning else { return }
                try? self.engine.start()
            }
        }
    }

    // Persist elapsed time only. A force quit can lose at most the last checkpoint
    // interval during normal playback and never adds time until the next launch.
    func checkpoint(at now: Date = Date()) {
        let end = min(now, timerEnd ?? now)
        guard !sessions.isEmpty else { return }
        for row in sessions.values where end > row.end { row.end = end }
        try? Persistence.context.save()
    }

    private func monitor() {
        checkpointTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                guard let self else { return }
                guard self.engine.isRunning else { self.stop(); return }
                self.checkpoint()
            }
        }
    }

    private func updateMix() {
        mixer?.configure(levels: levels, horn: trainHorn)
    }

    func setLevel(_ level: Float, for sound: SleepSound) {
        guard levels[sound] != nil else { return }
        levels[sound] = min(1, max(0.01, level))
        updateMix()
    }

    func toggle(_ kind: SleepSound, minutes: Int?) {
        let now = Date()
        if levels[kind] != nil {
            checkpoint(at: now)
            sessions[kind] = nil
            levels[kind] = nil
            if levels.isEmpty { stop() } else { updateMix() }
            return
        }
        playbackError = nil
        if levels.isEmpty {
            do {
                try SleepAudioSession.activate(options: [.mixWithOthers])
                let sr = engine.outputNode.outputFormat(forBus: 0).sampleRate
                let rate = sr > 0 ? sr : 44_100
                let source = SleepMixer(sampleRate: rate)
                let n = Self.makeNode(source)
                let fmt = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)
                mixer = source
                node = n
                engine.attach(n)
                engine.connect(n, to: engine.mainMixerNode, format: fmt)
                engine.mainMixerNode.outputVolume = volume
                try engine.start()
                guard engine.isRunning else { throw CocoaError(.fileReadUnknown) }
            } catch {
                stop()
                playbackError = "Couldn’t start audio. Check your audio output and try again."
                return
            }
            monitor()
            setTimer(minutes)
        }
        let start = Date()
        let entry = ListeningSession(sound: kind.rawValue, start: start, end: start)
        Persistence.context.insert(entry)
        sessions[kind] = entry
        levels[kind] = 1
        updateMix()
    }

    func setTimer(_ minutes: Int?) {
        stopTask?.cancel()
        fade = 1
        engine.mainMixerNode.outputVolume = volume
        guard let m = minutes, m > 0 else { timerEnd = nil; return }
        let end = Date().addingTimeInterval(Double(m) * 60)
        timerEnd = end
        stopTask = Task { [weak self] in
            let wait = max(0, end.timeIntervalSinceNow - 20)
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            // 20 second fade-out.
            for i in 0..<40 {
                guard !Task.isCancelled else { return }
                self.fade = Float(40 - i) / 40
                self.engine.mainMixerNode.outputVolume = self.volume * self.fade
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
        sessions.removeAll()
        stopTask?.cancel()
        stopTask = nil
        engine.stop()
        if let node { engine.detach(node) }
        node = nil
        engine.mainMixerNode.outputVolume = volume
        mixer = nil
        levels.removeAll()
        fade = 1
        timerEnd = nil
    }

    /// Built outside the main actor: the render block runs on the real-time audio thread.
    nonisolated private static func makeNode(_ gen: SleepMixer) -> AVAudioSourceNode {
        AVAudioSourceNode { _, _, frameCount, audioBufferList -> OSStatus in
            gen.beginBuffer()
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
