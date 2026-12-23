import SwiftUI
import UIKit

/// Runs one or more missions in order, with an idle timeout and an escape hatch.
struct MissionHost: View {
    let missions: [MissionConfig]
    var onActivity: () -> Void = {}
    var onIdle: () -> Void = {}
    let onFinished: () -> Void

    @State private var index = 0
    @State private var startedCurrent = Date()
    @State private var lastActivity = Date()
    @State private var backupMission: MissionConfig?
    @State private var showEscape = false
    @AppStorage(Keys.largeMissionText) private var largeText = false

    private let idleLimit: TimeInterval = 45
    private let escapeAfter: TimeInterval = 120

    private var current: MissionConfig? {
        if let b = backupMission { return b }
        return missions.indices.contains(index) ? missions[index] : nil
    }

    var body: some View {
        VStack(spacing: 16) {
            header
            if let m = current {
                MissionView(config: m, activity: markActivity, complete: next)
                    .id(m.id)
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                            removal: .move(edge: .leading).combined(with: .opacity)))
                    .dynamicTypeSize(largeText ? .xxLarge : .large)
            }
            if showEscape && AppSettings.missionEscape && backupMission == nil {
                Button {
                    backupMission = MissionConfig(type: .math, difficulty: .hard)
                    backupMission?.count = 5
                    showEscape = false
                } label: {
                    Label("Mission not working? Switch to 5 hard math problems", systemImage: "arrow.triangle.swap")
                        .font(.footnote.weight(.medium))
                }
                .buttonStyle(.bordered)
                .padding(.bottom, 4)
            }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture().onEnded { markActivity() })
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { now in
            if now.timeIntervalSince(lastActivity) > idleLimit { onIdle() }
            if now.timeIntervalSince(startedCurrent) > escapeAfter, current?.type != .math { showEscape = true }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: index)
    }

    private var header: some View {
        HStack {
            if let m = current {
                Label(m.type.title, systemImage: m.type.icon)
                    .font(.headline)
            }
            Spacer()
            if missions.count > 1 {
                HStack(spacing: 6) {
                    ForEach(missions.indices, id: \.self) { i in
                        Capsule()
                            .fill(i < index ? Color.accentColor : (i == index ? Color.accentColor.opacity(0.6) : Color.secondary.opacity(0.25)))
                            .frame(width: i == index ? 22 : 10, height: 6)
                    }
                }
                .accessibilityLabel("Mission \(index + 1) of \(missions.count)")
            }
        }
        .padding(.horizontal)
    }

    private func markActivity() {
        lastActivity = Date()
        onActivity()
    }

    private func next() {
        Haptics.success()
        markActivity()
        backupMission = nil
        showEscape = false
        if index + 1 < missions.count {
            index += 1
            startedCurrent = Date()
        } else {
            onFinished()
        }
    }
}

/// Picks the right view for a mission type.
struct MissionView: View {
    let config: MissionConfig
    let activity: () -> Void
    let complete: () -> Void

    var body: some View {
        switch config.type {
        case .math: MathMissionView(config: config, activity: activity, complete: complete)
        case .shake: ShakeMissionView(config: config, activity: activity, complete: complete)
        case .typing: TypingMissionView(config: config, activity: activity, complete: complete)
        case .memory: MemoryMissionView(config: config, activity: activity, complete: complete)
        case .steps: StepMissionView(config: config, activity: activity, complete: complete)
        case .squats: SquatMissionView(config: config, activity: activity, complete: complete)
        case .puzzle: PuzzleMissionView(config: config, activity: activity, complete: complete)
        case .oddTile: OddTileMissionView(config: config, activity: activity, complete: complete)
        case .barcode: BarcodeMissionView(config: config, activity: activity, complete: complete)
        case .photo: PhotoMissionView(config: config, activity: activity, complete: complete)
        }
    }
}

/// Big circular progress used by the sensor missions.
struct ProgressRing: View {
    var progress: Double
    var remaining: Int
    var caption: String

    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.15), lineWidth: 18)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, progress)))
                .stroke(AngularGradient(colors: [.accentColor.opacity(0.6), .accentColor], center: .center),
                        style: StrokeStyle(lineWidth: 18, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.35), value: progress)
            VStack(spacing: 4) {
                Text("\(remaining)")
                    .font(.system(size: 72, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
                    .animation(.snappy, value: remaining)
                Text(caption)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 240, height: 240)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(remaining) \(caption)")
    }
}

/// Stored reference photos for the Photo mission.
enum MissionPhotos {
    static var dir: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        var d = docs.appendingPathComponent("MissionPhotos", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? d.setResourceValues(values)
        return d
    }

    static func save(_ image: UIImage) -> String? {
        let id = UUID().uuidString
        guard let data = image.jpegData(compressionQuality: 0.85) else { return nil }
        do {
            try data.write(to: dir.appendingPathComponent("\(id).jpg"), options: [.atomic, .completeFileProtection])
            return id
        } catch { return nil }
    }

    static func load(_ id: String) -> UIImage? {
        guard UUID(uuidString: id) != nil else { return nil }
        return UIImage(contentsOfFile: dir.appendingPathComponent("\(id).jpg").path)
    }

    static func deleteAll() throws {
        try FileManager.default.removeItem(at: dir)
    }
}
