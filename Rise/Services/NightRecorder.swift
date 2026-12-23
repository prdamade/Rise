import Foundation
import AVFoundation
import SoundAnalysis
import SwiftData
import UIKit

/// Shared audio session choices, so sleep sounds, listening and previews do not switch each other off.
@MainActor
enum SleepAudioSession {
    static func activate(options: AVAudioSession.CategoryOptions) throws {
        let s = AVAudioSession.sharedInstance()
        if NightRecorder.shared.isListening {
            try s.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP])
            try? s.setAllowHapticsAndSystemSoundsDuringRecording(true)
        } else {
            try s.setCategory(.playback, mode: .default, options: options)
        }
        try s.setActive(true)
    }
}

/// Listens at night and saves a short clip when the room gets louder than usual. Nothing leaves the iPhone.
/// Clips are sorted in the morning, and anything that is not snoring is deleted.
@MainActor
final class NightRecorder: ObservableObject {
    static let shared = NightRecorder()

    @Published private(set) var isListening = false
    @Published private(set) var clipCount = 0
    @Published var message: String?

    private let engine = AVAudioEngine()
    private var writer: ClipWriter?
    private var report: NightReport?
    private var watch: Timer?
    private var observers: [NSObjectProtocol] = []

    static let maxClips = 80
    static let maxHours = 12.0
    static let lowBattery: Float = 0.10

    private init() {
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { note in
                let ended = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.ended.rawValue
                if ended { Task { @MainActor in NightRecorder.shared.resume() } }
            },
            center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { _ in
                Task { @MainActor in NightRecorder.shared.resume() }
            },
        ]
    }

    func start(session: SleepSession) async {
        guard !isListening else { return }
        message = nil
        guard await AVAudioApplication.requestRecordPermission() else {
            message = "Microphone access is off, so tonight is timed only. You can allow it in iOS Settings."
            return
        }
        let free = (try? URL.homeDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage) ?? 0
        guard free > 300_000_000 else {
            message = "Not enough free space to listen tonight. Your sleep is still timed."
            return
        }
        // The alarm or "I'm awake" may have ended the night while the permission question was open.
        guard session.end == nil, AppRouter.shared.ringing == nil else { return }
        isListening = true
        let night = NightReport(sessionID: session.id, start: Date())
        do {
            try listen(reportID: night.id)
        } catch {
            teardown()
            message = "Couldn't start listening. Your sleep is still timed."
            return
        }
        Persistence.context.insert(night)
        try? Persistence.context.save()
        report = night
        clipCount = 0
        UIDevice.current.isBatteryMonitoringEnabled = true
        watch = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            Task { @MainActor in NightRecorder.shared.checkUp() }
        }
    }

    private func listen(reportID: UUID) throws {
        try SleepAudioSession.activate(options: [.mixWithOthers])
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw CocoaError(.fileReadUnknown) }
        let clips = ClipWriter(format: format) { clip in
            Task { @MainActor in NightRecorder.shared.save(clip, reportID: reportID) }
        }
        writer = clips
        Self.installTap(on: input, format: format, writer: clips)
        engine.prepare()
        try engine.start()
    }

    /// Built outside the main actor: the block runs on an audio thread.
    nonisolated private static func installTap(on input: AVAudioInputNode, format: AVAudioFormat, writer: ClipWriter) {
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in writer.feed(buffer) }
    }

    /// A call, Siri or another app paused the microphone, or the audio route changed.
    private func resume() {
        guard isListening, !engine.isRunning, let report else { return }
        engine.inputNode.removeTap(onBus: 0)
        writer?.finish()
        do { try listen(reportID: report.id) } catch { report.stopReason = "Another app used the microphone" }
    }

    private func checkUp() {
        guard isListening, let report else { return }
        if !engine.isRunning { resume() }
        if engine.isRunning {
            report.end = Date()
            report.stopReason = ""
            try? Persistence.context.save()
        }
        let device = UIDevice.current
        if device.batteryState == .unplugged, device.batteryLevel >= 0, device.batteryLevel <= Self.lowBattery {
            stop(reason: "Stopped to save battery for your alarm")
        } else if Date().timeIntervalSince(report.start) > Self.maxHours * 3600 {
            stop(reason: "Stopped after \(Int(Self.maxHours)) hours")
        }
    }

    private func save(_ clip: ClipWriter.Clip, reportID: UUID) {
        guard clip.seconds >= 1, clipCount < Self.maxClips else {
            try? FileManager.default.removeItem(at: clip.url)
            return
        }
        clipCount += 1
        Persistence.context.insert(SnoreClip(reportID: reportID, start: clip.start, seconds: clip.seconds, peak: clip.peak,
                                             fileName: clip.url.lastPathComponent))
        if let report, report.id == reportID { report.loudSeconds += clip.seconds }
        try? Persistence.context.save()
    }

    /// Safe to call when nothing is recording.
    func stop(reason: String) {
        guard isListening else { return }
        let night = report
        let wasRunning = engine.isRunning
        teardown()
        if let night {
            if wasRunning { night.end = Date() }
            if !reason.isEmpty { night.stopReason = reason }
            try? Persistence.context.save()
        }
    }

    private func teardown() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        writer?.finish()
        writer = nil
        report = nil
        watch?.invalidate()
        watch = nil
        isListening = false
        UIDevice.current.isBatteryMonitoringEnabled = false
    }
}

/// Runs on the audio thread: measures loudness, keeps the last second in memory, and writes a clip while the gate is open.
final class ClipWriter: @unchecked Sendable {
    struct Clip { let url: URL; let start: Date; let seconds: Double; let peak: Double }

    private let format: AVAudioFormat
    private let onClip: (Clip) -> Void
    private let lock = NSLock()
    private var gate = SoundGate()
    private var lead: [AVAudioPCMBuffer] = []
    private var leadSeconds = 0.0
    private var file: AVAudioFile?
    private var url: URL?
    private var began = Date()
    private var seconds = 0.0
    private var peak = -90.0
    private var closed = false

    init(format: AVAudioFormat, onClip: @escaping (Clip) -> Void) {
        self.format = format
        self.onClip = onClip
    }

    func feed(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        guard !closed, buffer.frameLength > 0, let data = buffer.floatChannelData else { return }
        let n = Int(buffer.frameLength)
        var sum: Float = 0
        for i in 0..<n { sum += data[0][i] * data[0][i] }
        let level = 10 * log10(max(1e-9, Double(sum) / Double(n)))
        let length = Double(n) / format.sampleRate

        switch gate.feed(level: level, seconds: length) {
        case .open:
            open()
            write(buffer, length, level)
        case .none:
            if gate.isOpen { write(buffer, length, level) } else { remember(buffer, length) }
        case .close:
            write(buffer, length, level)
            closeFile()
        }
    }

    func finish() {
        lock.lock()
        defer { lock.unlock() }
        closed = true
        closeFile()
        lead.removeAll()
    }

    private func remember(_ buffer: AVAudioPCMBuffer, _ length: Double) {
        guard let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength),
              let from = buffer.floatChannelData, let to = copy.floatChannelData else { return }
        copy.frameLength = buffer.frameLength
        for c in 0..<Int(buffer.format.channelCount) { to[c].update(from: from[c], count: Int(buffer.frameLength)) }
        lead.append(copy)
        leadSeconds += length
        while leadSeconds > 1.2, let first = lead.first {
            leadSeconds -= Double(first.frameLength) / format.sampleRate
            lead.removeFirst()
        }
    }

    private func open() {
        let target = NightClips.folder.appendingPathComponent("\(UUID().uuidString).m4a")
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: format.sampleRate,
                                       AVNumberOfChannelsKey: format.channelCount,
                                       AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue]
        file = try? AVAudioFile(forWriting: target, settings: settings, commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        url = file == nil ? nil : target
        began = Date().addingTimeInterval(-leadSeconds)
        seconds = 0
        peak = -90
        for b in lead { try? file?.write(from: b); seconds += Double(b.frameLength) / format.sampleRate }
        lead.removeAll()
        leadSeconds = 0
    }

    private func write(_ buffer: AVAudioPCMBuffer, _ length: Double, _ level: Double) {
        try? file?.write(from: buffer)
        seconds += length
        peak = max(peak, level)
    }

    private func closeFile() {
        file = nil   // finishes the m4a
        if let url { onClip(Clip(url: url, start: began, seconds: seconds, peak: peak)) }
        url = nil
    }
}

/// Files and records for recorded nights.
enum NightClips {
    static var folder: URL {
        var dir = URL.applicationSupportDirectory.appendingPathComponent("NightClips", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        return dir
    }

    static func url(_ clip: SnoreClip) -> URL { folder.appendingPathComponent(clip.fileName) }

    @MainActor
    static func delete(_ clip: SnoreClip) {
        try? FileManager.default.removeItem(at: url(clip))
        Persistence.context.delete(clip)
    }

    @MainActor
    static func deleteNight(sessionID: UUID) {
        let ctx = Persistence.context
        for report in ((try? ctx.fetch(FetchDescriptor<NightReport>())) ?? []) where report.sessionID == sessionID {
            for clip in ((try? ctx.fetch(FetchDescriptor<SnoreClip>())) ?? []) where clip.reportID == report.id { delete(clip) }
            ctx.delete(report)
        }
        try? ctx.save()
    }

    @MainActor
    static func deleteEverything() throws {
        NightRecorder.shared.stop(reason: "")
        try Persistence.context.delete(model: SnoreClip.self)
        try Persistence.context.delete(model: NightReport.self)
        try FileManager.default.removeItem(at: folder)
    }
}

/// Sorts last night's clips with Apple's built-in sound classifier. It runs while the app is open,
/// because the classifier is not dependable in the background.
@MainActor
final class SnoreAnalyzer: ObservableObject {
    static let shared = SnoreAnalyzer()
    @Published private(set) var working = false

    func run() async {
        guard !working, !NightRecorder.shared.isListening, !Persistence.temporary else { return }
        working = true
        defer { working = false }
        let ctx = Persistence.context
        expire()
        let reports = ((try? ctx.fetch(FetchDescriptor<NightReport>())) ?? []).filter { !$0.analyzed }
        for report in reports {
            let id = report.id
            let clips = ((try? ctx.fetch(FetchDescriptor<SnoreClip>())) ?? []).filter { $0.reportID == id }
            var snoring = 0.0
            for clip in clips {
                let url = NightClips.url(clip)
                let result = await Task.detached(priority: .utility) { SnoreClassifier.classify(url) }.value
                guard UIApplication.shared.applicationState == .active, !NightRecorder.shared.isListening else { return }
                switch result {
                case .failure:
                    // Try again next time the app opens. Clips never outlive the storage limit.
                    return
                case .success(let found):
                    if found.seconds > 0 {
                        snoring += found.seconds
                        clip.confidence = found.confidence
                    } else {
                        // Talking, traffic and everything else is not kept.
                        NightClips.delete(clip)
                    }
                }
            }
            report.snoreSeconds = snoring
            report.analyzed = true
            try? ctx.save()
        }
    }

    private func expire() {
        let ctx = Persistence.context
        let cutoff = Date().addingTimeInterval(-Double(max(1, AppSettings.clipDays)) * 86_400)
        for clip in ((try? ctx.fetch(FetchDescriptor<SnoreClip>())) ?? []) where !clip.kept && clip.start < cutoff { NightClips.delete(clip) }
        try? ctx.save()
    }
}

enum SnoreClassifier {
    struct Found { let seconds: Double; let confidence: Double }

    static func classify(_ url: URL) -> Result<Found, Error> {
        // A clip cut off by a crash cannot be opened. Treat it as nothing found, so it is removed.
        guard FileManager.default.fileExists(atPath: url.path), let analyzer = try? SNAudioFileAnalyzer(url: url) else {
            return .success(Found(seconds: 0, confidence: 0))
        }
        do {
            let request = try SNClassifySoundRequest(classifierIdentifier: .version1)
            guard let label = request.knownClassifications.first(where: { $0.lowercased().contains("snor") }) else {
                throw CocoaError(.featureUnsupported)
            }
            let observer = Observer(label: label)
            try analyzer.add(request, withObserver: observer)
            analyzer.analyze()
            if let error = observer.error { return .failure(error) }
            return .success(Found(seconds: observer.seconds, confidence: observer.best))
        } catch {
            return .failure(error)
        }
    }

    private final class Observer: NSObject, SNResultsObserving {
        let label: String
        var seconds = 0.0
        var best = 0.0
        var error: Error?
        private var covered = 0.0
        init(label: String) { self.label = label }

        func request(_ request: SNRequest, didProduce result: SNResult) {
            guard let result = result as? SNClassificationResult, let snore = result.classification(forIdentifier: label),
                  snore.confidence >= 0.5 else { return }
            best = max(best, snore.confidence)
            // Windows overlap, so count each moment once.
            let start = max(covered, result.timeRange.start.seconds), end = result.timeRange.end.seconds
            if end > start { seconds += end - start }
            covered = max(covered, end)
        }
        func request(_ request: SNRequest, didFailWithError error: Error) { self.error = error }
    }
}
