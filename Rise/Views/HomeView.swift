import SwiftUI
import SwiftData

struct HomeView: View {
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var engine: AlarmEngine
    @EnvironmentObject private var weather: WeatherService
    @Query(sort: [SortDescriptor(\Alarm.hour), SortDescriptor(\Alarm.minute)]) private var alarms: [Alarm]
    @Query(sort: \WakeRecord.scheduledAt, order: .reverse) private var records: [WakeRecord]

    @AppStorage(Keys.showWeather) private var showWeather = false
    @AppStorage(Keys.vacationUntil) private var vacationUntil: Double = 0
    @AppStorage(Keys.bedtimeMinutes) private var bedtime = 23 * 60
    @AppStorage(Keys.wakeMinutes) private var wake = 7 * 60
    @AppStorage(Keys.showQuotes) private var showQuotes = true

    @State private var editing: Alarm?
    @State private var creating = false
    @State private var quick = false
    @State private var lockedNotice = false
    @AppStorage(Keys.customOrder) private var customOrder = false
    @ObservedObject private var check = WakeCheckCenter.shared

    /// Quick alarms first, then by time or in your own order.
    private var ordered: [Alarm] {
        alarms.sorted { a, b in
            if a.isQuick != b.isQuick { return a.isQuick }
            if customOrder, a.sortIndex != b.sortIndex { return a.sortIndex < b.sortIndex }
            return (a.hour, a.minute, a.createdAt) < (b.hour, b.minute, b.createdAt)
        }
    }

    private var streak: Int {
        var n = 0
        for r in records { if r.succeeded { n += 1 } else { break } }
        return n
    }

    private var onVacation: Bool { vacationUntil > Date().timeIntervalSince1970 }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    header
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                if let waiting = check.waiting {
                    Section {
                        WakeCheckCard(check: waiting)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }
                if onVacation {
                    Section {
                        Label {
                            VStack(alignment: .leading) {
                                Text("Vacation mode is on").font(.headline)
                                Text("Alarms are paused until \(Date(timeIntervalSince1970: vacationUntil).formatted(date: .abbreviated, time: .omitted)).")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        } icon: { Image(systemName: "airplane").foregroundStyle(Color.accentColor) }
                        Button("Turn off vacation mode") {
                            vacationUntil = 0
                            refreshSchedule()
                        }
                    }
                }
                Section {
                    if alarms.isEmpty {
                        emptyState
                    } else {
                        ForEach(ordered) { alarm in
                            AlarmRow(alarm: alarm, next: engine.nextRing(for: alarm.id))
                                .contentShape(Rectangle())
                                .onTapGesture { edit(alarm) }
                                .moveDisabled(!customOrder || alarm.isQuick)
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) { delete(alarm) } label: { Label("Delete", systemImage: "trash") }
                                    Button { duplicate(alarm) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                                        .tint(.gray)
                                }
                                .swipeActions(edge: .leading) {
                                    if !alarm.isOneTime && alarm.isEnabled {
                                        Button { skipNext(alarm) } label: { Label("Skip next", systemImage: "forward.end.fill") }
                                            .tint(.orange)
                                    }
                                }
                                .contextMenu {
                                    Button { edit(alarm) } label: { Label("Edit", systemImage: "pencil") }
                                    Button { duplicate(alarm) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                                    if !alarm.isOneTime {
                                        Button { skipNext(alarm) } label: { Label("Skip next ring", systemImage: "forward.end.fill") }
                                    }
                                    Button(role: .destructive) { delete(alarm) } label: { Label("Delete", systemImage: "trash") }
                                }
                        }
                        .onMove(perform: customOrder ? move : nil)
                    }
                } header: {
                    if !alarms.isEmpty {
                        HStack {
                            Text("Alarms")
                            Spacer()
                            Menu {
                                Picker("Order", selection: $customOrder) {
                                    Text("By time").tag(false)
                                    Text("My order").tag(true)
                                }
                            } label: {
                                Label("Order", systemImage: "arrow.up.arrow.down").labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 32)
                            }
                            .textCase(nil)
                        }
                    }
                } footer: {
                    if customOrder && alarms.count > 1 { Text("Touch and hold an alarm, then drag it.") }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(SkyBackground())
            .navigationTitle("Wake")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { creating = true } label: { Label("Alarm", systemImage: "alarm") }
                        Button { quick = true } label: { Label("Quick alarm", systemImage: "timer") }
                    } label: {
                        Image(systemName: "plus.circle.fill").font(.title2).symbolRenderingMode(.hierarchical)
                    }
                    .accessibilityLabel("New alarm")
                }
            }
            .sheet(item: $editing) { a in AlarmEditorView(alarm: a) }
            .sheet(isPresented: $creating) { AlarmEditorView(alarm: nil) }
            .sheet(isPresented: $quick) { QuickAlarmView() }
            .alert("Locked until it rings", isPresented: $lockedNotice) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Edit lock is on, so this alarm can't be changed this close to its time.")
            }
            .onAppear { weather.refresh() }
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                VStack(alignment: .leading, spacing: 2) {
                    Text(Quotes.greeting(for: ctx.date))
                        .font(.headline).foregroundStyle(.secondary)
                    Text(ctx.date.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 64, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text(ctx.date.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                        .font(.title3.weight(.medium)).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 4)

            nextAlarmCard

            HStack(spacing: 12) {
                StatTile(title: "Wake-up streak", value: "\(streak)", icon: "flame.fill", tint: .orange)
                if showWeather, let w = weather.current {
                    StatTile(title: "\(w.summary) · H \(Int(w.high.rounded()))° L \(Int(w.low.rounded()))°",
                             value: "\(Int(w.temperature.rounded()))\(w.unit)", icon: w.symbol, tint: .blue)
                } else {
                    StatTile(title: "Sleep schedule", value: "\(bedtime.clockString)", icon: "moon.zzz.fill", tint: .indigo)
                }
            }

            if showWeather {
                if weather.current != nil {
                    Link("Weather by Open-Meteo", destination: URL(string: "https://open-meteo.com/")!).font(.caption)
                }
                Card(padding: 14) {
                    HStack {
                        Image(systemName: "bed.double.fill").foregroundStyle(.indigo)
                        Text("Bed \(bedtime.clockString) · Wake \(wake.clockString)")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Text(sleepLength).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
            if showQuotes {
                Text("“\(Quotes.today)”")
                    .font(.callout.italic())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
            }
        }
        .padding(.vertical, 8)
    }

    private var sleepLength: String {
        var m = wake - bedtime
        if m <= 0 { m += 24 * 60 }
        return TimeInterval(m * 60).hoursMinutes
    }

    private var nextAlarmCard: some View {
        Card {
            if let e = engine.nextEvent, let a = alarms.first(where: { $0.id == e.alarmID }) {
                TimelineView(.periodic(from: .now, by: 30)) { _ in
                    HStack(spacing: 14) {
                        Image(systemName: "alarm.fill")
                            .font(.title2).foregroundStyle(.white)
                            .frame(width: 52, height: 52)
                            .background(AccentTheme.current.gradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Next alarm \(e.date.countdownString)")
                                .font(.headline)
                            Text("\(e.date.formatted(.dateTime.weekday(.abbreviated).hour().minute())) · \(a.displayLabel)\(e.kind == .snooze ? " (snoozed)" : "")")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
                .accessibilityElement(children: .combine)
            } else {
                HStack(spacing: 14) {
                    Image(systemName: "moon.stars.fill")
                        .font(.title2).foregroundStyle(.secondary)
                        .frame(width: 52, height: 52)
                        .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(onVacation ? "Alarms paused" : "No alarms on").font(.headline)
                        Text("Tap + to set one.").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "alarm").font(.system(size: 44)).foregroundStyle(.secondary)
            Text("No alarms yet").font(.headline)
            Text("Create one and add a wake-up mission so you can't snooze through it.")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Create Alarm") { creating = true }
                .buttonStyle(.filled)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }

    // MARK: Actions

    private func locked(_ a: Alarm) -> Bool {
        guard engine.isLocked(a) else { return false }
        Haptics.error()
        lockedNotice = true
        return true
    }

    private func edit(_ a: Alarm) {
        // Quick alarms can only be turned off or deleted.
        guard !a.isQuick, !locked(a) else { return }
        editing = a
    }

    private func move(_ from: IndexSet, _ to: Int) {
        var list = ordered
        list.move(fromOffsets: from, toOffset: to)
        for (i, a) in list.enumerated() { a.sortIndex = i }
        try? context.save()
    }

    private func delete(_ a: Alarm) {
        guard !locked(a) else { return }
        Haptics.medium()
        engine.forget(a.id)
        context.delete(a)
        try? context.save()
        refreshSchedule()
    }

    private func duplicate(_ a: Alarm) {
        let c = Alarm()
        c.hour = a.hour; c.minute = a.minute; c.label = a.label; c.repeatDays = a.repeatDays
        c.soundID = a.soundID; c.volume = a.volume; c.gradualVolume = a.gradualVolume
        c.gradualSeconds = a.gradualSeconds; c.vibrate = a.vibrate; c.snoozeEnabled = a.snoozeEnabled
        c.snoozeMinutes = a.snoozeMinutes; c.snoozeLimit = a.snoozeLimit; c.missions = a.missions
        c.wakeCheckMinutes = a.wakeCheckMinutes; c.autoStopMinutes = a.autoStopMinutes; c.extraLoud = a.extraLoud
        c.sortIndex = a.sortIndex
        c.smartWakeEnabled = a.smartWakeEnabled; c.smartWindowMinutes = a.smartWindowMinutes
        c.isEnabled = false
        context.insert(c)
        try? context.save()
        Haptics.success()
    }

    private func skipNext(_ a: Alarm) {
        guard !locked(a) else { return }
        if let next = a.nextOccurrences(after: Date(), count: 1).first {
            a.skipUntil = next
            try? context.save()
            refreshSchedule()
            Haptics.success()
        }
    }
}

struct AlarmRow: View {
    @Bindable var alarm: Alarm
    let next: FireEvent?
    @State private var lockedNotice = false

    private var timeParts: (String, String) {
        var c = DateComponents(); c.hour = alarm.hour; c.minute = alarm.minute
        let d = Calendar.current.date(from: c) ?? Date()
        let f = DateFormatter()
        f.locale = .current
        f.setLocalizedDateFormatFromTemplate("jmm")
        let full = f.string(from: d)
        // Split "7:00 AM" into the time and the day period so they can be styled separately.
        let pm = f.pmSymbol ?? "PM", am = f.amSymbol ?? "AM"
        for sym in [am, pm] where full.contains(sym) {
            return (full.replacingOccurrences(of: sym, with: "").trimmingCharacters(in: .whitespaces), sym)
        }
        return (full, "")
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(timeParts.0)
                        .font(.system(size: 44, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text(timeParts.1).font(.title3.weight(.semibold))
                }
                Text([alarm.displayLabel, alarm.isQuick ? "Once" : alarm.repeatDays.repeatSummary].joined(separator: " · "))
                    .font(.subheadline.weight(.medium))
                HStack(spacing: 8) {
                    Label(SoundLibrary.name(alarm.soundID), systemImage: "speaker.wave.2.fill")
                    ForEach(alarm.missions) { m in Image(systemName: m.type.icon) }
                    if alarm.wakeCheckMinutes > 0 { Image(systemName: "checkmark.circle") }
                    if alarm.smartWakeEnabled { Image(systemName: "sparkles") }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .labelStyle(.titleAndIcon)
                if !alarm.missions.allSatisfy(\.isReady) {
                    Text("Edit to register a photo or code").font(.caption.bold()).foregroundStyle(Color.warningText)
                } else if alarm.isEnabled, let skip = alarm.skipUntil, skip > Date() {
                    Text("Skipping \(skip.formatted(.dateTime.weekday(.abbreviated)))")
                        .font(.caption.weight(.semibold)).foregroundStyle(Color.warningText)
                } else if alarm.isEnabled, let n = next {
                    Text("Rings \(n.date.countdownString)")
                        .font(.caption.weight(.semibold)).foregroundStyle(Color.accentColor)
                }
            }
            Spacer()
            Toggle("", isOn: Binding(get: { alarm.isEnabled }, set: { v in
                if !v, AlarmEngine.shared.isLocked(alarm) {
                    Haptics.error()
                    lockedNotice = true
                    return
                }
                Haptics.selection()
                if !v {
                    AlarmEngine.shared.forget(alarm.id)
                    if alarm.isQuick {
                        alarm.modelContext?.delete(alarm)
                        try? Persistence.context.save()
                        refreshSchedule()
                        return
                    }
                }
                alarm.isEnabled = v
                if v { alarm.skipUntil = nil }
                try? alarm.modelContext?.save()
                refreshSchedule()
            }))
            .labelsHidden()
            .disabled(!alarm.missions.allSatisfy(\.isReady))
            .accessibilityLabel("Alarm on")
        }
        .alert("Locked until it rings", isPresented: $lockedNotice) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Edit lock is on, so this alarm can't be switched off this close to its time.")
        }
        .opacity(alarm.isEnabled ? 1 : 0.5)
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}
