import SwiftUI
import CoreMotion

// MARK: - Shake

@MainActor
final class ShakeCounter: ObservableObject {
    @Published var count = 0
    @Published var available = true
    private let manager = CMMotionManager()
    private var lastShake = Date.distantPast
    private var armed = true

    func start(threshold: Double) {
        guard manager.isDeviceMotionAvailable else { available = false; return }
        manager.deviceMotionUpdateInterval = 1.0 / 60
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let a = motion?.userAcceleration else { return }
            let mag = sqrt(a.x * a.x + a.y * a.y + a.z * a.z)
            // Count each strong jolt once: arm again after the phone settles.
            if mag < threshold * 0.45 { self.armed = true }
            if self.armed, mag > threshold, Date().timeIntervalSince(self.lastShake) > 0.18 {
                self.armed = false
                self.lastShake = Date()
                self.count += 1
            }
        }
    }

    func stop() { manager.stopDeviceMotionUpdates() }
}

struct ShakeMissionView: View {
    let config: MissionConfig
    let activity: () -> Void
    let complete: () -> Void
    @StateObject private var counter = ShakeCounter()
    @State private var finished = false

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            ProgressRing(progress: Double(counter.count) / Double(config.count),
                         remaining: max(0, config.count - counter.count),
                         caption: "shakes left")
            Text(counter.available ? "Shake your phone hard" : "Motion sensors aren't available on this device.")
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
            Spacer()
        }
        .onAppear { counter.start(threshold: 1.1) }
        .onDisappear { counter.stop() }
        .onChange(of: counter.count) { _, c in
            activity()
            Haptics.tap()
            if c >= config.count && !finished {
                finished = true
                counter.stop()
                complete()
            }
        }
    }
}

// MARK: - Steps

@MainActor
final class StepCounter: ObservableObject {
    @Published var steps = 0
    @Published var problem: String?
    private let pedometer = CMPedometer()

    func start() {
        guard CMPedometer.isStepCountingAvailable() else {
            problem = "Step counting isn't available on this device."
            return
        }
        pedometer.startUpdates(from: Date()) { [weak self] data, error in
            let n = data?.numberOfSteps.intValue
            let err = error
            Task { @MainActor in
                guard let self else { return }
                if let n { self.steps = n }
                if err != nil, n == nil {
                    self.problem = "Motion & Fitness access is off. Turn it on in Settings › Privacy › Motion & Fitness."
                }
            }
        }
    }

    func stop() { pedometer.stopUpdates() }
}

struct StepMissionView: View {
    let config: MissionConfig
    let activity: () -> Void
    let complete: () -> Void
    @StateObject private var counter = StepCounter()
    @State private var finished = false

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            ProgressRing(progress: Double(counter.steps) / Double(config.count),
                         remaining: max(0, config.count - counter.steps),
                         caption: "steps left")
            Text(counter.problem ?? "Get up and walk around")
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
                .padding(.horizontal)
            Text("Steps update every few seconds.")
                .font(.footnote).foregroundStyle(.secondary)
            Spacer()
        }
        .onAppear { counter.start() }
        .onDisappear { counter.stop() }
        .onChange(of: counter.steps) { _, s in
            activity()
            if s >= config.count && !finished {
                finished = true
                counter.stop()
                complete()
            }
        }
    }
}

// MARK: - Squats

/// Counts squats from vertical acceleration while the phone is held at the chest.
/// A squat shows up as a downward push followed by an upward push.
@MainActor
final class SquatCounter: ObservableObject {
    @Published var reps = 0
    @Published var available = true
    private let manager = CMMotionManager()
    private var smoothed = 0.0
    private var lastExtreme = 0   // 1 = was pushing down, -1 = was pushing up
    private var lastRep = Date.distantPast

    func start(threshold: Double) {
        guard manager.isDeviceMotionAvailable else { available = false; return }
        manager.deviceMotionUpdateInterval = 1.0 / 50
        manager.startDeviceMotionUpdates(to: .main) { [weak self] m, _ in
            guard let self, let m else { return }
            let g = m.gravity, a = m.userAcceleration
            // Acceleration along gravity: positive = moving down faster.
            let vertical = a.x * g.x + a.y * g.y + a.z * g.z
            self.smoothed += 0.2 * (vertical - self.smoothed)
            if self.smoothed > threshold {
                self.lastExtreme = 1
            } else if self.smoothed < -threshold {
                if self.lastExtreme == 1, Date().timeIntervalSince(self.lastRep) > 0.9 {
                    self.reps += 1
                    self.lastRep = Date()
                }
                self.lastExtreme = -1
            }
        }
    }

    func stop() { manager.stopDeviceMotionUpdates() }
}

struct SquatMissionView: View {
    let config: MissionConfig
    let activity: () -> Void
    let complete: () -> Void
    @StateObject private var counter = SquatCounter()
    @State private var finished = false

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            ProgressRing(progress: Double(counter.reps) / Double(config.count),
                         remaining: max(0, config.count - counter.reps),
                         caption: "squats left")
            Text(counter.available ? "Hold your phone against your chest and squat" : "Motion sensors aren't available.")
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
                .padding(.horizontal)
            Text("Go all the way down and back up at a steady pace.")
                .font(.footnote).foregroundStyle(.secondary)
            Spacer()
        }
        .onAppear { counter.start(threshold: [0.10, 0.13, 0.16, 0.19][config.difficulty.rawValue]) }
        .onDisappear { counter.stop() }
        .onChange(of: counter.reps) { _, r in
            activity()
            Haptics.medium()
            if r >= config.count && !finished {
                finished = true
                counter.stop()
                complete()
            }
        }
    }
}
