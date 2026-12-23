import SwiftUI
import SwiftData

struct AlarmEditorView: View {
    let alarm: Alarm?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var router: AppRouter

    @State private var time: Date
    @State private var label: String
    @State private var repeatDays: [Int]
    @State private var soundID: String
    @State private var volume: Double
    @State private var gradual: Bool
    @State private var gradualSeconds: Int
    @State private var vibrate: Bool
    @State private var snoozeEnabled: Bool
    @State private var snoozeMinutes: Int
    @State private var snoozeLimit: Int
    @State private var missions: [MissionConfig]
    @State private var smartWake: Bool
    @State private var smartWindow: Int
    @State private var wakeCheck: Int
    @State private var autoStop: Int
    @State private var extraLoud: Bool
    @State private var addingMission = false
    @State private var confirmDelete = false

    init(alarm: Alarm?) {
        self.alarm = alarm
        let a = alarm
        var c = DateComponents()
        c.hour = a?.hour ?? 7
        c.minute = a?.minute ?? 0
        _time = State(initialValue: Calendar.current.date(from: c) ?? Date())
        _label = State(initialValue: a?.label ?? "")
        _repeatDays = State(initialValue: a?.repeatDays ?? [2, 3, 4, 5, 6])
        _soundID = State(initialValue: a?.soundID ?? AppSettings.defaultSound)
        _volume = State(initialValue: a?.volume ?? 1.0)
        _gradual = State(initialValue: a?.gradualVolume ?? true)
        _gradualSeconds = State(initialValue: a?.gradualSeconds ?? 30)
        _vibrate = State(initialValue: a?.vibrate ?? true)
        _snoozeEnabled = State(initialValue: a?.snoozeEnabled ?? true)
        _snoozeMinutes = State(initialValue: a?.snoozeMinutes ?? AppSettings.defaultSnooze)
        _snoozeLimit = State(initialValue: a?.snoozeLimit ?? 3)
        _missions = State(initialValue: a?.missions ?? [MissionConfig(type: .math)])
        _smartWake = State(initialValue: a?.smartWakeEnabled ?? false)
        _smartWindow = State(initialValue: a?.smartWindowMinutes ?? 20)
        _wakeCheck = State(initialValue: a?.wakeCheckMinutes ?? 0)
        _autoStop = State(initialValue: a?.autoStopMinutes ?? 0)
        _extraLoud = State(initialValue: a?.extraLoud ?? false)
    }

    private var hour: Int { Calendar.current.component(.hour, from: time) }
    private var minute: Int { Calendar.current.component(.minute, from: time) }

    private var untilText: String {
        guard let d = Alarm.occurrences(hour: hour, minute: minute, repeatDays: repeatDays,
                                        after: Date(), count: 1).first else { return "" }
        return "Rings \(d.countdownString)"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                        .onChange(of: time) { _, _ in Haptics.selection() }
                    Text(untilText)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                        .frame(maxWidth: .infinity)
                }

                Section("Repeat") {
                    WeekdayPicker(days: $repeatDays)
                        .padding(.vertical, 4)
                }

                Section {
                    TextField("Label (e.g. Gym, Work)", text: $label)
                }

                missionSection

                Section {
                    Picker("Wake-up check", selection: $wakeCheck) {
                        ForEach(WakeCheck.delays, id: \.self) { Text($0 == 0 ? "Off" : "After \($0) min").tag($0) }
                    }
                } footer: {
                    Text("Asks if you are up after you turn the alarm off. Without an answer in \(WakeCheck.answerSeconds) seconds it rings again. If a Focus hides the question, open Wake to answer.")
                }

                Section {
                    NavigationLink {
                        SoundPickerView(selection: $soundID)
                    } label: {
                        LabeledContent("Alarm sound", value: SoundLibrary.name(soundID))
                    }
                    VStack(alignment: .leading) {
                        Text("In-app volume")
                        HStack {
                            Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                            Slider(value: $volume, in: 0.1...1)
                            Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
                        }
                    }
                    Toggle("Gradually increase volume", isOn: $gradual)
                    if gradual {
                        Picker("Reach full volume in", selection: $gradualSeconds) {
                            ForEach([15, 30, 60, 120], id: \.self) { s in
                                Text(s < 60 ? "\(s) seconds" : "\(s / 60) min").tag(s)
                            }
                        }
                    }
                    Toggle("Extra loud", isOn: $extraLoud)
                    Toggle("Vibrate", isOn: $vibrate)
                } header: { Text("Sound") } footer: {
                    Text("Extra loud makes the sound itself fuller. Turn it down first if you use headphones. Your iPhone's ringer volume still applies to the Lock Screen alarm.")
                }

                Section {
                    Toggle("Snooze", isOn: $snoozeEnabled)
                    if snoozeEnabled {
                        Picker("Snooze length", selection: $snoozeMinutes) {
                            ForEach([1, 3, 5, 10, 15, 20, 30], id: \.self) { Text("\($0) min").tag($0) }
                        }
                        Picker("Snooze limit", selection: $snoozeLimit) {
                            Text("Unlimited").tag(0)
                            ForEach([1, 2, 3, 5, 10], id: \.self) { Text("\($0) time\($0 == 1 ? "" : "s")").tag($0) }
                        }
                    }
                    Picker("Stop ringing after", selection: $autoStop) {
                        Text("Never").tag(0)
                        ForEach([5, 10, 30, 60, 180], id: \.self) { Text($0 < 60 ? "\($0) min" : "\($0 / 60) hr").tag($0) }
                    }
                } header: {
                    Text("Snooze")
                } footer: {
                    Text("Stopping by itself counts as missed. It works while Wake is open and ringing.")
                }

                Section {
                    Toggle(isOn: $smartWake) {
                        Label("Smart wake-up", systemImage: "sparkles")
                    }
                    if smartWake {
                        Picker("Wake-up window", selection: $smartWindow) {
                            ForEach([10, 20, 30, 45], id: \.self) { Text("\($0) min before").tag($0) }
                        }
                    }
                } header: {
                    Text("Smart wake-up")
                } footer: {
                    Text("Tap “Start sleeping” in Sleep. Wake uses a fixed 90-minute interval to suggest an earlier alarm within your window. It cannot detect sleep stages.")
                }

                Section {
                    Button {
                        router.preview(snapshot)
                    } label: {
                        Label("Preview alarm", systemImage: "play.circle.fill")
                    }
                    if alarm != nil {
                        Button(role: .destructive) { confirmDelete = true } label: {
                            Label("Delete alarm", systemImage: "trash")
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(SkyBackground())
            .navigationTitle(alarm == nil ? "New Alarm" : "Edit Alarm")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.fontWeight(.semibold)
                        .disabled(!missions.allSatisfy(\.isReady))
                }
            }
            .sheet(isPresented: $addingMission) {
                MissionPickerView(existing: missions.map(\.type)) { type in
                    missions.append(MissionConfig(type: type))
                }
            }
            .confirmationDialog("Delete this alarm?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let a = alarm { AlarmEngine.shared.forget(a.id); context.delete(a); try? context.save(); refreshSchedule() }
                    dismiss()
                }
            }
        }
    }

    private var missionSection: some View {
        Section {
            if missions.isEmpty {
                Text("No mission: the alarm turns off with one tap.")
                    .foregroundStyle(.secondary)
            }
            ForEach($missions) { $m in
                NavigationLink {
                    MissionConfigView(config: $m)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: m.type.icon)
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(AccentTheme.current.fill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        VStack(alignment: .leading) {
                            Text(m.type.title).font(.body.weight(.medium))
                            Text(m.summary).font(.caption).foregroundStyle(m.isReady ? Color.secondary : Color.warningText)
                        }
                    }
                }
            }
            .onDelete { missions.remove(atOffsets: $0) }
            .onMove { missions.move(fromOffsets: $0, toOffset: $1) }
            if missions.count < 5 {
                Button { addingMission = true } label: { Label("Add mission", systemImage: "plus") }
            }
        } header: {
            Text("Wake-up missions")
        } footer: {
            Text("Missions run in order. Swipe to remove one.")
        }
    }

    private var snapshot: AlarmSnapshot {
        AlarmSnapshot(label: label.isEmpty ? "Alarm" : label, hour: hour, minute: minute, soundID: soundID,
                      volume: volume, gradualSeconds: gradual ? min(gradualSeconds, 10) : nil, vibrate: vibrate,
                      snoozeEnabled: snoozeEnabled, snoozeMinutes: snoozeMinutes, snoozeLimit: snoozeLimit,
                      missions: missions, extraLoud: extraLoud, autoStopMinutes: 0, wakeCheckMinutes: wakeCheck)
    }

    private func save() {
        let a = alarm ?? Alarm()
        a.hour = hour
        a.minute = minute
        a.label = label.trimmingCharacters(in: .whitespaces)
        a.repeatDays = repeatDays.sorted()
        a.soundID = soundID
        a.volume = volume
        a.gradualVolume = gradual
        a.gradualSeconds = gradualSeconds
        a.vibrate = vibrate
        a.snoozeEnabled = snoozeEnabled
        a.snoozeMinutes = snoozeMinutes
        a.snoozeLimit = snoozeLimit
        a.missions = missions
        a.smartWakeEnabled = smartWake
        a.smartWindowMinutes = smartWindow
        a.wakeCheckMinutes = wakeCheck
        a.autoStopMinutes = autoStop
        a.extraLoud = extraLoud
        if alarm == nil { a.sortIndex = Int(Date().timeIntervalSince1970) }
        a.isEnabled = true
        a.skipUntil = nil
        if alarm == nil { context.insert(a) }
        try? context.save()
        Haptics.success()
        refreshSchedule()
        dismiss()
    }
}

struct MissionPickerView: View {
    let existing: [MissionType]
    let onPick: (MissionType) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(MissionType.allCases) { t in
                        Button {
                            Haptics.tap()
                            onPick(t)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 10) {
                                Image(systemName: t.icon)
                                    .font(.title2)
                                    .foregroundStyle(.white)
                                    .frame(width: 46, height: 46)
                                    .background(AccentTheme.current.gradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                Text(t.title).font(.headline).foregroundStyle(.primary)
                                Text(t.blurb).font(.caption).foregroundStyle(.secondary)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                if existing.contains(t) {
                                    Text("Already added").font(.caption2.weight(.semibold)).foregroundStyle(Color.accentColor)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, minHeight: 170, alignment: .topLeading)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .padding()
            }
            .background(SkyBackground())
            .navigationTitle("Choose a Mission")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

struct MissionConfigView: View {
    @Binding var config: MissionConfig
    @State private var registeringCode = false
    @State private var takingPhoto = false
    @State private var trying = false

    var body: some View {
        Form {
            Section {
                Label(config.type.blurb, systemImage: config.type.icon)
            }
            if config.type.usesDifficulty {
                Section("Difficulty") {
                    Picker("Difficulty", selection: $config.difficulty) {
                        ForEach(Difficulty.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Text(example).font(.footnote).foregroundStyle(.secondary)
                }
            }
            if !config.type.countLabel.isEmpty {
                Section(config.type.countLabel) {
                    Stepper(value: $config.count, in: config.type.countRange, step: config.type.countStep) {
                        Text("\(config.count) \(config.type.countLabel.lowercased())")
                            .font(.body.weight(.medium))
                    }
                }
            }
            if config.type == .barcode {
                Section {
                    if let c = config.codeValue {
                        LabeledContent("Registered code", value: c.count > 24 ? String(c.prefix(24)) + "…" : c)
                    }
                    Button(config.codeValue == nil ? "Register a code" : "Register a different code") { registeringCode = true }
                } header: { Text("Code") } footer: {
                    Text("Pick something far from your bed. To turn the alarm off you'll have to walk to it and scan it.")
                }
            }
            if config.type == .photo {
                Section {
                    if let id = config.referenceImageID, let img = MissionPhotos.load(id) {
                        Image(uiImage: img).resizable().scaledToFill()
                            .frame(height: 200).frame(maxWidth: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                    }
                    Button(config.referenceImageID == nil ? "Take reference photo" : "Retake reference photo") { takingPhoto = true }
                } header: { Text("Reference photo") } footer: {
                    Text("Photograph a spot with clear details, like your bathroom sink or front door. In the morning, take the same photo from about the same place. Photos stay on this iPhone.")
                }
            }
            Section {
                Button { trying = true } label: { Label("Try this mission", systemImage: "play.fill") }
                    .disabled(!config.isReady)
            }
        }
        .scrollContentBackground(.hidden)
        .background(SkyBackground())
        .navigationTitle(config.type.title)
        .sheet(isPresented: $registeringCode) {
            RegisterCodeSheet { config.codeValue = $0 }
        }
        .fullScreenCover(isPresented: $takingPhoto) {
            CameraPicker { img in
                if let id = MissionPhotos.save(img) { config.referenceImageID = id }
            }
            .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $trying) {
            NavigationStack {
                MissionHost(missions: [config]) { trying = false }
                    .padding(.top)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { trying = false } } }
            }
        }
    }

    private var example: String {
        switch config.type {
        case .math: return "Example: \(MathProblem.make(config.difficulty).text)"
        case .typing: return "Easy: short phrase. Extreme: three exact sentences."
        case .memory: return "Sequence starts at \(3 + config.difficulty.rawValue) tiles and grows each round."
        case .squats: return "Higher difficulty needs deeper, firmer squats."
        case .puzzle: return "Higher difficulty shuffles the tiles further."
        case .oddTile: return "Higher difficulty adds tiles and makes the difference smaller."
        case .photo: return "Higher difficulty needs a closer match."
        default: return ""
        }
    }
}
