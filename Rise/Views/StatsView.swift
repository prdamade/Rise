import SwiftUI
import SwiftData
import Charts

struct StatsView: View {
    @Query(sort: \WakeRecord.scheduledAt, order: .reverse) private var allRecords: [WakeRecord]
    @Query private var sleeps: [SleepSession]
    @Query private var listening: [ListeningSession]
    @State private var range = 7

    private var history: RiseHistory {
        RiseHistory(
            wakes: allRecords.map {
                .init(scheduled: $0.scheduledAt, dismissed: $0.dismissedAt, won: $0.succeeded,
                      snoozes: $0.snoozeCount, missionSeconds: $0.missionSeconds, missions: $0.missionTypes)
            },
            sleep: sleeps.compactMap { session in
                guard let end = session.end else { return nil }
                return .init(start: session.start, end: end)
            },
            listening: listening.map { .init(start: $0.start, end: $0.end, sound: $0.sound) },
            missionCount: MissionType.allCases.count
        )
    }

    private var records: [WakeRecord] {
        guard range > 0 else { return allRecords }
        let start = Calendar.current.date(byAdding: .day, value: -range, to: Date()) ?? .distantPast
        return allRecords.filter { $0.scheduledAt >= start }
    }

    private var successes: [WakeRecord] { records.filter(\.succeeded) }

    private var currentStreak: Int {
        var n = 0
        for r in allRecords { if r.succeeded { n += 1 } else { break } }
        return n
    }

    private var longestStreak: Int {
        var best = 0, run = 0
        for r in allRecords.reversed() {
            if r.succeeded { run += 1; best = max(best, run) } else { run = 0 }
        }
        return best
    }

    private var successRate: String {
        guard !records.isEmpty else { return "–" }
        return "\(Int(Double(successes.count) / Double(records.count) * 100))%"
    }

    /// Average time the alarm was turned off, as minutes after midnight.
    private var avgWake: String {
        let mins = successes.compactMap { $0.dismissedAt }.map { d -> Double in
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            return Double((c.hour ?? 0) * 60 + (c.minute ?? 0))
        }
        guard !mins.isEmpty else { return "–" }
        return Int(mins.reduce(0, +) / Double(mins.count)).clockString
    }

    private var avgMission: String {
        let s = successes.map(\.missionSeconds).filter { $0 > 0 }
        guard !s.isEmpty else { return "–" }
        return "\(Int(s.reduce(0, +) / Double(s.count)))s"
    }

    private var weeklyConsistency: String { consistency(days: 7) }
    private var monthlyConsistency: String { consistency(days: 30) }

    private func consistency(days: Int) -> String {
        let start = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? .distantPast
        let r = allRecords.filter { $0.scheduledAt >= start }
        guard !r.isEmpty else { return "–" }
        return "\(Int(Double(r.filter(\.succeeded).count) / Double(r.count) * 100))%"
    }

    var body: some View {
        let snapshot = history
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    WrappedLink(history: snapshot)
                    Picker("Range", selection: $range) {
                        Text("Week").tag(7)
                        Text("Month").tag(30)
                        Text("All").tag(0)
                    }
                    .pickerStyle(.segmented)

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        StatTile(title: "Current streak", value: "\(currentStreak)", icon: "flame.fill", tint: .orange)
                        StatTile(title: "Longest streak", value: "\(longestStreak)", icon: "trophy.fill", tint: .yellow)
                        StatTile(title: "Woke up", value: "\(successes.count)", icon: "sun.max.fill", tint: .accentColor)
                        StatTile(title: "Missed", value: "\(records.count - successes.count)", icon: "moon.zzz.fill", tint: .gray)
                        StatTile(title: "Success rate", value: successRate, icon: "checkmark.circle.fill", tint: .green)
                        StatTile(title: "Avg. wake-up", value: avgWake, icon: "alarm.fill", tint: .blue)
                        StatTile(title: "Weekly consistency", value: weeklyConsistency, icon: "calendar", tint: .teal)
                        StatTile(title: "Monthly consistency", value: monthlyConsistency, icon: "calendar.badge.clock", tint: .indigo)
                        StatTile(title: "Avg. mission time", value: avgMission, icon: "timer", tint: .pink)
                        StatTile(title: "Sleep consistency",
                                 value: SleepMath.consistency(sleeps.filter { $0.end != nil && $0.start > Date().addingTimeInterval(-30 * 86400) }).map { "\($0)%" } ?? "–",
                                 icon: "bed.double.fill", tint: .purple)
                    }

                    wakeChart
                    moodChart
                    missionChart
                    achievements(snapshot.badges)

                    NavigationLink { AlarmHistoryView() } label: {
                        Card {
                            HStack {
                                Label("Alarm history", systemImage: "clock.arrow.circlepath")
                                Spacer()
                                Text("\(allRecords.count)").foregroundStyle(.secondary)
                                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                .padding()
            }
            .background(SkyBackground())
            .onAppear { NoiseEngine.shared.checkpoint() }
            .navigationTitle("Stats")
        }
    }

    // MARK: Charts

    private struct WakePoint: Identifiable {
        let id = UUID()
        let day: Date
        let minutes: Double
        let succeeded: Bool
    }

    private var wakePoints: [WakePoint] {
        records.map { r in
            let d = r.dismissedAt ?? r.scheduledAt
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            return WakePoint(day: Calendar.current.startOfDay(for: r.scheduledAt),
                             minutes: Double((c.hour ?? 0) * 60 + (c.minute ?? 0)),
                             succeeded: r.succeeded)
        }
    }

    private var wakeChart: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Text("Wake-up times").font(.headline)
                if records.isEmpty {
                    ContentUnavailableView("No wake-ups yet", systemImage: "chart.dots.scatter",
                                           description: Text("Your first finished alarm shows up here."))
                } else {
                    Chart(wakePoints) { p in
                        PointMark(x: .value("Day", p.day, unit: .day), y: .value("Time", p.minutes))
                            .foregroundStyle(p.succeeded ? Color.accentColor : Color.gray)
                            .symbolSize(90)
                    }
                    .chartYAxis {
                        AxisMarks(values: .automatic(desiredCount: 4)) { v in
                            AxisGridLine()
                            AxisValueLabel {
                                if let m = v.as(Double.self) { Text(Int(m).clockString).font(.caption2) }
                            }
                        }
                    }
                    .chartYScale(domain: .automatic(includesZero: false, reversed: true))
                    .frame(height: 200)
                    HStack(spacing: 14) {
                        Label("Woke up", systemImage: "circle.fill").foregroundStyle(Color.accentColor)
                        Label("Missed", systemImage: "circle.fill").foregroundStyle(.gray)
                    }
                    .font(.caption)
                }
            }
        }
    }

    @ViewBuilder
    private var moodChart: some View {
        let moods = records.filter { $0.mood > 0 }
        if !moods.isEmpty {
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Morning mood").font(.headline)
                    Chart(moods) { r in
                        PointMark(x: .value("Day", r.scheduledAt, unit: .day), y: .value("Mood", r.mood))
                            .symbolSize(80)
                    }
                    .chartYScale(domain: 0.5...5.5)
                    .chartYAxis {
                        AxisMarks(values: [1, 2, 3, 4, 5]) { v in
                            AxisGridLine()
                            AxisValueLabel { if let m = v.as(Int.self), let mood = Mood(rawValue: m) { Text(mood.title).font(.caption2) } }
                        }
                    }
                    .frame(height: 170)
                }
            }
        }
    }

    private struct MissionStat: Identifiable {
        let id: String
        let title: String
        let avg: Double
    }

    private var missionStats: [MissionStat] {
        var totals: [String: (Double, Int)] = [:]
        for r in successes where r.missionSeconds > 0 && !r.missionTypes.isEmpty {
            // Split the time across the missions in that alarm.
            let share = r.missionSeconds / Double(r.missionTypes.count)
            for t in r.missionTypes {
                let cur = totals[t] ?? (0, 0)
                totals[t] = (cur.0 + share, cur.1 + 1)
            }
        }
        return totals.compactMap { k, v in
            guard let type = MissionType(rawValue: k) else { return nil }
            return MissionStat(id: k, title: type.title, avg: v.0 / Double(v.1))
        }
        .sorted { $0.avg > $1.avg }
    }

    @ViewBuilder
    private var missionChart: some View {
        if !missionStats.isEmpty {
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Average mission time").font(.headline)
                    Chart(missionStats) { s in
                        BarMark(x: .value("Seconds", s.avg), y: .value("Mission", s.title))
                            .foregroundStyle(AccentTheme.current.gradient)
                            .cornerRadius(5)
                            .annotation(position: .trailing) {
                                Text("\(Int(s.avg))s").font(.caption2).foregroundStyle(.secondary)
                            }
                    }
                    .frame(height: CGFloat(max(1, missionStats.count)) * 38)
                }
            }
        }
    }

    // MARK: Achievements

    private func achievements(_ badges: [RiseHistory.Badge]) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Achievements").font(.headline)
                    Spacer()
                    Text("\(badges.filter(\.unlocked).count)/\(badges.count)").foregroundStyle(.secondary)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 14) {
                    ForEach(badges) { b in
                        VStack(spacing: 6) {
                            Image(systemName: b.icon)
                                .font(.title2)
                                .foregroundStyle(b.unlocked ? AnyShapeStyle(AccentTheme.current.gradient) : AnyShapeStyle(Color.secondary.opacity(0.4)))
                                .frame(width: 56, height: 56)
                                .background(Circle().fill(b.unlocked ? AccentTheme.current.color.opacity(0.15) : Color.secondary.opacity(0.08)))
                            Text(b.title).font(.caption.weight(.semibold)).multilineTextAlignment(.center)
                            Text(b.detail).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        }
                        .opacity(b.unlocked ? 1 : 0.6)
                        .accessibilityElement(children: .combine)
                        .accessibilityValue(b.unlocked ? "Unlocked" : "Locked")
                    }
                }
            }
        }
    }
}

struct AlarmHistoryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \WakeRecord.scheduledAt, order: .reverse) private var records: [WakeRecord]

    var body: some View {
        List {
            if records.isEmpty {
                ContentUnavailableView("No history yet", systemImage: "clock")
            }
            ForEach(records) { r in
                HStack(spacing: 12) {
                    Image(systemName: r.succeeded ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(r.succeeded ? Color.successText : Color.dangerText)
                        .font(.title3)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.label).font(.headline)
                        Text(r.scheduledAt.formatted(.dateTime.weekday(.abbreviated).month().day().hour().minute()))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        if let d = r.dismissedAt {
                            Text("Off at \(d.formatted(date: .omitted, time: .shortened))").font(.caption)
                        } else {
                            Text("Missed").font(.caption).foregroundStyle(Color.dangerText)
                        }
                        if r.snoozeCount > 0 {
                            Text("\(r.snoozeCount) snooze\(r.snoozeCount == 1 ? "" : "s")").font(.caption2).foregroundStyle(.secondary)
                        }
                        if !r.wakeCheck.isEmpty {
                            Text(r.wakeCheck == "passed" ? "Wake-up check passed" : "Rang again after the check").font(.caption2).foregroundStyle(.secondary)
                        }
                        if r.missionSeconds > 0 {
                            Text("Mission \(Int(r.missionSeconds))s").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .onDelete { idx in
                for i in idx { context.delete(records[i]) }
                try? context.save()
            }
        }
        .scrollContentBackground(.hidden)
        .background(SkyBackground())
        .navigationTitle("Alarm History")
    }
}
