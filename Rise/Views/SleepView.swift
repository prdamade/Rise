import SwiftUI
import SwiftData
import Charts

struct SleepView: View {
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var noise: NoiseEngine
    @Environment(\.dynamicTypeSize) private var typeSize
    @Query(sort: \SleepSession.start, order: .reverse) private var sessions: [SleepSession]
    @AppStorage(Keys.sleepGoalHours) private var goal: Double = 8
    @AppStorage(Keys.bedtimeMinutes) private var bedtime = 23 * 60
    @AppStorage(Keys.wakeMinutes) private var wake = 7 * 60

    @State private var range = 7
    @State private var timerMinutes = 30
    @AppStorage(Keys.recordSnoring) private var recordSnoring = false
    @ObservedObject private var recorder = NightRecorder.shared
    @Query private var reports: [NightReport]
    @Query private var wakes: [WakeRecord]

    private var open: SleepSession? { sessions.first { $0.end == nil } }
    private var finished: [SleepSession] { sessions.filter { $0.end != nil } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    tonightCard
                    lastNightCard
                    soundsCard
                    reportCard
                    NavigationLink {
                        SleepHistoryView()
                    } label: {
                        Card {
                            HStack {
                                Label("Sleep history", systemImage: "list.bullet.rectangle")
                                Spacer()
                                Text("\(finished.count) nights").foregroundStyle(.secondary)
                                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                .padding()
            }
            .background(SkyBackground())
            .navigationTitle("Sleep")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { SleepScheduleView() } label: { Image(systemName: "slider.horizontal.3") }
                        .accessibilityLabel("Sleep schedule")
                }
            }
        }
    }

    // MARK: Tonight

    private var tonightCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Tonight").font(.headline)
                        Text("Bed \(bedtime.clockString) · Wake \(wake.clockString) · Goal \(goal.formatted(.number.precision(.fractionLength(0...1))))h")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                if let o = open {
                    TimelineView(.periodic(from: .now, by: 30)) { _ in
                        HStack(alignment: .firstTextBaseline) {
                            Text(o.duration.hoursMinutes)
                                .font(.system(size: 44, weight: .bold, design: .rounded))
                            Text("tracking since \(o.start.formatted(date: .omitted, time: .shortened))")
                                .foregroundStyle(.secondary)
                        }
                    }
                    Button {
                        recorder.stop(reason: "")
                        o.end = Date()
                        try? context.save()
                        Task { await SnoreAnalyzer.shared.run() }
                        HealthService.shared.save(session: o)
                        Haptics.success()
                        refreshSchedule()
                    } label: {
                        Label("I'm awake", systemImage: "sun.max.fill")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                    }
                    .buttonStyle(.filled)
                    if recorder.isListening {
                        Label("Listening for snoring · \(recorder.clipCount) sound\(recorder.clipCount == 1 ? "" : "s") so far", systemImage: "mic.fill")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Button("Stop listening") { recorder.stop(reason: "You stopped listening") }.font(.footnote)
                    }
                    Button("Cancel tracking", role: .destructive) {
                        recorder.stop(reason: "")
                        NightClips.deleteNight(sessionID: o.id)
                        context.delete(o)
                        try? context.save()
                        refreshSchedule()
                    }
                    .font(.footnote)
                } else {
                    Button {
                        let night = SleepSession(start: Date())
                        context.insert(night)
                        try? context.save()
                        if recordSnoring { Task { await recorder.start(session: night) } }
                        Haptics.medium()
                        refreshSchedule()   // enables smart wake rings
                    } label: {
                        Label("Start sleeping", systemImage: "moon.zzz.fill")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                    }
                    .buttonStyle(.filled)
                    Toggle("Listen for snoring", isOn: $recordSnoring)
                    Text(recordSnoring
                         ? "Keep your iPhone near the bed and on the charger. Louder moments are saved as short clips, and only snoring is kept. If someone shares your room, let them know."
                         : "Tracks how long you sleep and powers smart wake-up. Dismissing your alarm ends tracking automatically.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let message = recorder.message {
                    Text(message).font(.footnote).foregroundStyle(Color.warningText)
                }
            }
        }
    }

    @ViewBuilder
    private var lastNightCard: some View {
        if open == nil, let last = finished.first(where: { $0.source != "health" }), let end = last.end, end > Date().addingTimeInterval(-86_400) {
            let night = NightSummary(last, sessions: sessions, reports: reports, wakes: wakes)
            NavigationLink { NightDetailView(session: last) } label: {
                Card {
                    HStack(spacing: 16) {
                        ScoreRing(score: night.score?.total, tint: AccentTheme.current.color, size: 72)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Last night").font(.headline)
                            Text(last.duration.hoursMinutes).foregroundStyle(.secondary)
                            if let snoring = night.snoring { Text("Snoring: \(snoring)").font(.footnote).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Sounds

    private var soundsCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Sleep sounds").font(.headline)
                    Spacer()
                    if let end = noise.timerEnd {
                        Text("Stops \(end.formatted(date: .omitted, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text("Tap sounds to layer them. Tap again to remove one.")
                    .font(.footnote).foregroundStyle(.secondary)
                if let error = noise.playbackError {
                    Text(error).font(.footnote).foregroundStyle(.secondary)
                }
                let columns = typeSize.isAccessibilitySize ? 1 : (typeSize >= .xxLarge ? 2 : 3)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns), spacing: 10) {
                    ForEach(SleepSound.allCases) { k in
                        let on = noise.levels[k] != nil
                        Button {
                            Haptics.tap()
                            noise.toggle(k, minutes: timerMinutes == 0 ? nil : timerMinutes)
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: on ? "checkmark.circle.fill" : k.icon).font(.title3)
                                Text(k.title).font(.caption.weight(.medium))
                                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.9)
                            }
                            .frame(maxWidth: .infinity, minHeight: 72)
                            .background(on ? AnyShapeStyle(AccentTheme.current.gradient) : AnyShapeStyle(Color.secondary.opacity(0.12)),
                                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .foregroundStyle(on ? .white : .primary)
                        }
                        .buttonStyle(PressableStyle())
                        .accessibilityAddTraits(on ? .isSelected : [])
                        .accessibilityLabel(on ? "Stop \(k.title)" : "Play \(k.title)")
                    }
                }
                Picker("Sleep timer", selection: $timerMinutes) {
                    Text("No timer").tag(0)
                    ForEach([15, 30, 45, 60, 90, 120], id: \.self) { Text("\($0) min").tag($0) }
                }
                .onChange(of: timerMinutes) { _, m in
                    if !noise.levels.isEmpty { noise.setTimer(m == 0 ? nil : m) }
                }
                if !noise.levels.isEmpty {
                    Divider()
                    HStack {
                        Text("Your mix").font(.headline)
                        Spacer()
                        Button("Stop all") { noise.stop() }.buttonStyle(.bordered)
                    }
                    ForEach(SleepSound.allCases.filter { noise.levels[$0] != nil }) { sound in
                        HStack {
                            Image(systemName: sound.icon).frame(width: 22)
                            Text(sound.title).font(.subheadline).frame(minWidth: 78, alignment: .leading)
                            Slider(value: Binding(get: { noise.levels[sound] ?? 1 },
                                                  set: { noise.setLevel($0, for: sound) }), in: 0.01...1)
                                .accessibilityLabel("\(sound.title) level")
                            Button { noise.toggle(sound, minutes: nil) } label: {
                                Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.secondary)
                            }.accessibilityLabel("Remove \(sound.title)")
                        }
                        if sound == .train {
                            Toggle(isOn: $noise.trainHorn) {
                                Text("Distant train horn")
                                Text("Two soft calls about every \(Int(SleepMixer.hornInterval)) seconds.").font(.caption)
                            }
                        }
                    }
                    Divider()
                    Text("Master volume").font(.subheadline.bold())
                    HStack {
                        Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                        Slider(value: $noise.volume, in: 0...1).accessibilityLabel("Sleep sound volume")
                        Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: Report

    private struct Night: Identifiable {
        let id: Date
        let hours: Double
    }

    private var nights: [Night] {
        let cal = Calendar.current
        let start = cal.date(byAdding: .day, value: -(range - 1), to: cal.startOfDay(for: Date()))!
        var byDay: [Date: Double] = [:]
        for s in finished {
            // Credit a night to the day you woke up.
            guard let end = s.end, end >= start else { continue }
            byDay[cal.startOfDay(for: end), default: 0] += s.duration / 3600
        }
        return (0..<range).compactMap { i in
            let d = cal.date(byAdding: .day, value: i, to: start)!
            return Night(id: d, hours: byDay[d] ?? 0)
        }
    }

    private var reportCard: some View {
        let tracked = nights.filter { $0.hours > 0 }
        let avg = tracked.isEmpty ? 0 : tracked.map(\.hours).reduce(0, +) / Double(tracked.count)
        let metGoal = tracked.filter { $0.hours >= goal * 0.95 }.count
        let consistency = SleepMath.consistency(finished.filter { $0.start > Date().addingTimeInterval(-Double(range) * 86400) })
        return Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Report").font(.headline)
                    Spacer()
                    Picker("Range", selection: $range) {
                        Text("Week").tag(7)
                        Text("Month").tag(30)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 160)
                }
                if tracked.isEmpty {
                    ContentUnavailableView("No sleep tracked yet", systemImage: "moon.zzz",
                                           description: Text("Tap “Start sleeping” at bedtime, or import from Apple Health in the schedule settings."))
                } else {
                    Chart {
                        ForEach(nights) { n in
                            BarMark(x: .value("Day", n.id, unit: .day), y: .value("Hours", n.hours))
                                .foregroundStyle(n.hours >= goal * 0.95 ? Color.accentColor : Color.accentColor.opacity(0.45))
                                .cornerRadius(5)
                        }
                        RuleMark(y: .value("Goal", goal))
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                            .foregroundStyle(.secondary)
                            .annotation(position: .top, alignment: .leading) {
                                Text("Goal").font(.caption2).foregroundStyle(.secondary)
                            }
                    }
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .day, count: range > 7 ? 5 : 1)) { _ in
                            AxisValueLabel(format: range > 7 ? Date.FormatStyle.dateTime.day() : Date.FormatStyle.dateTime.weekday(.narrow))
                        }
                    }
                    .frame(height: 180)
                    HStack(spacing: 10) {
                        StatTile(title: "Average", value: TimeInterval(avg * 3600).hoursMinutes, icon: "clock.fill", tint: .indigo)
                        StatTile(title: "Goal met", value: "\(metGoal)/\(tracked.count)", icon: "target", tint: .green)
                        StatTile(title: "Consistency", value: consistency.map { "\($0)%" } ?? "–", icon: "chart.line.flattrend.xyaxis", tint: .orange)
                    }
                }
            }
        }
    }
}

enum SleepMath {
    /// 100 = same bedtime every night. Drops as bedtimes spread out.
    static func consistency(_ sessions: [SleepSession]) -> Int? {
        guard sessions.count >= 2 else { return nil }
        let cal = Calendar.current
        // Minutes measured from noon so 11 PM and 1 AM are close together.
        let mins: [Double] = sessions.map {
            let c = cal.dateComponents([.hour, .minute], from: $0.start)
            var m = Double((c.hour ?? 0) * 60 + (c.minute ?? 0)) - 12 * 60
            if m < 0 { m += 24 * 60 }
            return m
        }
        let mean = mins.reduce(0, +) / Double(mins.count)
        let sd = sqrt(mins.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(mins.count))
        return max(0, min(100, Int(100 - sd * 0.9)))
    }
}

struct SleepHistoryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SleepSession.start, order: .reverse) private var sessions: [SleepSession]
    @State private var adding = false

    var body: some View {
        List {
            if sessions.isEmpty {
                ContentUnavailableView("No sleep logged", systemImage: "bed.double")
            }
            ForEach(sessions) { s in
                NavigationLink { NightDetailView(session: s) } label: { HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.start.formatted(.dateTime.weekday(.wide).month().day())).font(.headline)
                        Text("\(s.start.formatted(date: .omitted, time: .shortened)) – \(s.end?.formatted(date: .omitted, time: .shortened) ?? "now")")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(s.duration.hoursMinutes).font(.headline).monospacedDigit()
                        if s.source == "health" {
                            Label("Health", systemImage: "heart.fill").font(.caption2).foregroundStyle(.pink)
                        }
                    }
                } }
                .disabled(s.end == nil)
            }
            .onDelete { idx in
                for i in idx {
                    if sessions[i].end == nil { NightRecorder.shared.stop(reason: "") }
                    NightClips.deleteNight(sessionID: sessions[i].id)
                    context.delete(sessions[i])
                }
                try? context.save()
            }
        }
        .scrollContentBackground(.hidden)
        .background(SkyBackground())
        .navigationTitle("Sleep History")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("Add sleep")
            }
        }
        .sheet(isPresented: $adding) { AddSleepSheet() }
    }
}

struct AddSleepSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var start = Calendar.current.date(byAdding: .hour, value: -8, to: Date()) ?? Date()
    @State private var end = Date()

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Went to sleep", selection: $start)
                DatePicker("Woke up", selection: $end, in: start...)
                LabeledContent("Duration", value: end.timeIntervalSince(start).hoursMinutes)
            }
            .scrollContentBackground(.hidden)
            .background(SkyBackground())
            .navigationTitle("Add Sleep")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        context.insert(SleepSession(start: start, end: end))
                        try? context.save()
                        dismiss()
                    }
                    .disabled(end <= start)
                }
            }
        }
    }
}

struct SleepScheduleView: View {
    @Environment(\.modelContext) private var context
    @AppStorage(Keys.bedtimeMinutes) private var bedtime = 23 * 60
    @AppStorage(Keys.wakeMinutes) private var wake = 7 * 60
    @AppStorage(Keys.sleepGoalHours) private var goal: Double = 8
    @AppStorage(Keys.bedtimeReminder) private var reminder = false
    @AppStorage(Keys.windDownMinutes) private var windDown = 30
    @AppStorage(Keys.autoLogSleep) private var autoLog = true
    @AppStorage(Keys.writeHealth) private var writeHealth = false
    @State private var authorizing = false
    @ObservedObject private var health = HealthService.shared
    @State private var importing = false
    @State private var createdAlarm = false

    private func binding(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding(get: {
            var c = DateComponents(); c.hour = minutes.wrappedValue / 60; c.minute = minutes.wrappedValue % 60
            return Calendar.current.date(from: c) ?? Date()
        }, set: { d in
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            minutes.wrappedValue = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        })
    }

    var body: some View {
        Form {
            Section("Schedule") {
                DatePicker("Bedtime", selection: binding($bedtime), displayedComponents: .hourAndMinute)
                DatePicker("Wake up", selection: binding($wake), displayedComponents: .hourAndMinute)
                Stepper(value: $goal, in: 5...11, step: 0.5) {
                    LabeledContent("Sleep goal", value: "\(goal.formatted(.number.precision(.fractionLength(0...1)))) hours")
                }
                Button {
                    let a = Alarm()
                    a.hour = wake / 60; a.minute = wake % 60; a.label = "Wake up"
                    a.repeatDays = [1, 2, 3, 4, 5, 6, 7]
                    a.missions = [MissionConfig(type: .math)]
                    context.insert(a)
                    try? context.save()
                    refreshSchedule()
                    createdAlarm = true
                    Haptics.success()
                } label: { Label("Create a daily alarm at wake-up time", systemImage: "alarm") }
                .disabled(createdAlarm)
            }
            Section {
                Toggle("Bedtime reminders", isOn: $reminder)
                if reminder {
                    Picker("Wind-down reminder", selection: $windDown) {
                        Text("Off").tag(0)
                        ForEach([15, 30, 45, 60, 90], id: \.self) { Text("\($0) min before").tag($0) }
                    }
                }
            } header: { Text("Reminders") } footer: {
                Text("A gentle notification to start winding down, then one at bedtime.")
            }
            Section {
                Toggle("End sleep when alarm is dismissed", isOn: $autoLog)
            }
            Section {
                Button {
                    importing = true
                    Task { _ = await health.importSleep(); importing = false }
                } label: {
                    Label(importing ? "Importing…" : "Import last 30 days from Apple Health", systemImage: "heart.text.square.fill")
                }
                .disabled(importing || !health.isAvailable)
                Toggle("Save manually finished sleep to Health", isOn: Binding(
                    get: { writeHealth },
                    set: { enabled in
                        authorizing = true
                        Task { await health.setWriting(enabled); authorizing = false }
                    }
                )).disabled(authorizing || !health.isAvailable || importing)
                if let m = health.lastMessage { Text(m).font(.footnote).foregroundStyle(.secondary) }
            } header: { Text("Apple Health") } footer: {
                Text("Import copies sleep times into Wake. Saving writes the interval from “Start sleeping” to “I’m awake”. Cancel tracking if it is inaccurate. Alarm dismissals never write to Health. Manage permissions and delete Health records in Apple Health.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(SkyBackground())
        .navigationTitle("Sleep Schedule")
        .onChange(of: reminder) { _, _ in SleepReminders.update() }
        .onChange(of: windDown) { _, _ in SleepReminders.update() }
        .onChange(of: bedtime) { _, _ in SleepReminders.update() }
    }
}
