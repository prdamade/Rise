import SwiftUI
import SwiftData
import AVFoundation

/// Gathers one night's numbers from the saved records.
@MainActor
struct NightSummary {
    let session: SleepSession
    let report: NightReport?
    let score: SleepScore?

    init(_ session: SleepSession, sessions: [SleepSession], reports: [NightReport], wakes: [WakeRecord]) {
        self.session = session
        report = reports.first { $0.sessionID == session.id }
        // Health imports can split one night into many pieces, so they get no score.
        guard let end = session.end, session.source != "health" else { score = nil; return }
        let earlier = sessions.filter { $0.id != session.id && $0.end != nil && $0.source != "health" && $0.start < session.start }
            .sorted { $0.start > $1.start }.prefix(14).map(\.start)
        let wake = wakes.first { $0.succeeded && abs(($0.dismissedAt ?? .distantPast).timeIntervalSince(end)) < 1800 }
        score = SleepScore.make(hours: session.duration / 3600, goal: AppSettings.sleepGoalHours, start: session.start,
                                recentStarts: Array(earlier), snoreShare: report?.snoreShare, snoozes: wake?.snoozeCount)
    }

    var snoring: String? {
        guard let report else { return nil }
        guard report.analyzed else { return "Sorting…" }
        guard report.recorded > 1800 else { return "Too short to tell" }
        let minutes = Int((report.snoreSeconds / 60).rounded())
        return minutes == 0 ? (report.snoreSeconds > 0 ? "Under a minute" : "None heard") : "\(minutes) min"
    }
}

/// Compact result shown right after waking.
struct MorningSleepCard: View {
    let session: SleepSession
    @Query private var sessions: [SleepSession]
    @Query private var reports: [NightReport]
    @Query private var wakes: [WakeRecord]
    @ObservedObject private var analyzer = SnoreAnalyzer.shared

    var body: some View {
        let night = NightSummary(session, sessions: sessions, reports: reports, wakes: wakes)
        HStack(spacing: 16) {
            ScoreRing(score: night.score?.total, tint: .white, size: 84)
            VStack(alignment: .leading, spacing: 4) {
                Text("Your night").font(.headline)
                Text(session.duration.hoursMinutes + " in bed")
                if let snoring = night.snoring { Text("Snoring: \(snoring)") }
                Text("An estimate from your times").font(.caption).foregroundStyle(.white.opacity(0.75))
            }
            .font(.subheadline)
            Spacer(minLength: 0)
        }
        .padding()
        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
        .task { await SnoreAnalyzer.shared.run() }
    }
}

struct NightDetailView: View {
    let session: SleepSession
    @Environment(\.modelContext) private var context
    @Query private var sessions: [SleepSession]
    @Query private var reports: [NightReport]
    @Query private var wakes: [WakeRecord]
    @Query(sort: \SnoreClip.start) private var allClips: [SnoreClip]
    @ObservedObject private var analyzer = SnoreAnalyzer.shared
    @StateObject private var player = ClipPlayer()

    var body: some View {
        let night = NightSummary(session, sessions: sessions, reports: reports, wakes: wakes)
        let clips = allClips.filter { $0.reportID == night.report?.id }
        List {
            Section {
                HStack(spacing: 18) {
                    ScoreRing(score: night.score?.total, tint: AccentTheme.current.color)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(session.duration.hoursMinutes).font(.title2.bold())
                        Text("\(session.start.formatted(date: .omitted, time: .shortened)) to \(session.end?.formatted(date: .omitted, time: .shortened) ?? "now")")
                            .foregroundStyle(.secondary)
                        if let snoring = night.snoring { Text("Snoring: \(snoring)").foregroundStyle(.secondary) }
                    }
                }
                .padding(.vertical, 6)
            } footer: {
                Text("The score is a personal estimate from your times and any snoring. Wake does not measure sleep stages or give medical advice.")
            }
            if let score = night.score {
                Section("What made the score") {
                    ForEach(score.parts) { part in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(part.title)
                                Spacer()
                                Text("\(part.points)/\(part.of)").foregroundStyle(.secondary).monospacedDigit()
                            }
                            ProgressView(value: Double(part.points), total: Double(part.of))
                            Text(part.detail).font(.footnote).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            if let report = night.report {
                Section {
                    if !report.analyzed {
                        HStack { ProgressView(); Text("Sorting last night's sounds").foregroundStyle(.secondary) }
                    } else if clips.isEmpty {
                        Text("No snoring clips from this night.").foregroundStyle(.secondary)
                    } else {
                        ForEach(clips) { clip in row(clip) }
                            .onDelete { rows in
                                player.stop()
                                for i in rows { NightClips.delete(clips[i]) }
                                try? context.save()
                            }
                    }
                } header: { Text("Snoring") } footer: {
                    Text((report.stopReason.isEmpty ? "" : report.stopReason + ". ") + "Clips stay on this iPhone and are deleted after \(AppSettings.clipDays) days unless you star them.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(SkyBackground())
        .navigationTitle(session.start.formatted(.dateTime.weekday(.wide).month().day()))
        .navigationBarTitleDisplayMode(.inline)
        .task { await SnoreAnalyzer.shared.run() }
        .onDisappear { player.stop() }
    }

    private func row(_ clip: SnoreClip) -> some View {
        HStack(spacing: 12) {
            Button { player.toggle(clip) } label: {
                Image(systemName: player.playing == clip.id ? "stop.circle.fill" : "play.circle.fill")
                    .font(.title2).frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .foregroundStyle(AccentTheme.current.color)
            .accessibilityLabel(player.playing == clip.id ? "Stop clip" : "Play clip")
            VStack(alignment: .leading, spacing: 2) {
                Text(clip.start.formatted(date: .omitted, time: .shortened))
                Text("\(Int(clip.seconds.rounded())) seconds").font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                clip.kept.toggle()
                try? context.save()
                Haptics.selection()
            } label: {
                Image(systemName: clip.kept ? "star.fill" : "star").frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .foregroundStyle(clip.kept ? Color.warningText : Color.secondary)
            .accessibilityLabel(clip.kept ? "Stop keeping this clip" : "Keep this clip")
        }
    }
}

@MainActor
final class ClipPlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var playing: UUID?
    private var player: AVAudioPlayer?

    func toggle(_ clip: SnoreClip) {
        let same = playing == clip.id
        stop()
        guard !same else { return }
        try? SleepAudioSession.activate(options: [.duckOthers])
        guard let p = try? AVAudioPlayer(contentsOf: NightClips.url(clip)) else { return }
        p.delegate = self
        player = p
        playing = clip.id
        p.play()
    }

    func stop() {
        player?.stop()
        player = nil
        playing = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.stop() }
    }
}
