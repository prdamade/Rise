import SwiftUI
import UIKit
import SwiftData
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var engine: AlarmEngine
    @AppStorage(Keys.appearance) private var appearance = 0
    @AppStorage(Keys.background) private var backgroundScene = Landscape.automatic
    @AppStorage(Keys.accent) private var accent = AccentTheme.sunrise.rawValue
    @AppStorage(Keys.haptics) private var haptics = true
    @AppStorage(Keys.userName) private var name = ""
    @AppStorage(Keys.showQuotes) private var quotes = true
    @AppStorage(Keys.showWeather) private var showWeather = false
    @AppStorage(Keys.fahrenheit) private var fahrenheit = Locale.current.measurementSystem == .us
    @AppStorage(Keys.defaultSound) private var defaultSound = "classic"
    @AppStorage(Keys.defaultSnooze) private var defaultSnooze = 5
    @AppStorage(Keys.defaultDifficulty) private var defaultDifficulty = 1
    @AppStorage(Keys.vacationUntil) private var vacationUntil: Double = 0
    @AppStorage(Keys.reduceMotion) private var reduceMotion = false
    @AppStorage(Keys.largeMissionText) private var largeText = false
    @AppStorage(Keys.missionEscape) private var escape = true

    @State private var exportURL: URL?
    @State private var importing = false
    @State private var dataMessage: String?
    @State private var confirmWipe = false

    private var vacationOn: Binding<Bool> {
        Binding(get: { vacationUntil > Date().timeIntervalSince1970 },
                set: { on in
                    vacationUntil = on ? (Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date()).timeIntervalSince1970 : 0
                    refreshSchedule()
                })
    }

    private var vacationDate: Binding<Date> {
        Binding(get: { Date(timeIntervalSince1970: vacationUntil) },
                set: { vacationUntil = Calendar.current.startOfDay(for: $0).timeIntervalSince1970; refreshSchedule() })
    }

    var body: some View {
        NavigationStack {
            Form {
                reliabilitySection

                Section("Appearance") {
                    Picker("Theme", selection: $appearance) {
                        Text("System").tag(0)
                        Text("Light").tag(1)
                        Text("Dark").tag(2)
                    }
                    .pickerStyle(.segmented)
                    HStack(spacing: 12) {
                        ForEach(AccentTheme.allCases) { t in
                            Button {
                                Haptics.selection()
                                accent = t.rawValue
                            } label: {
                                Circle().fill(t.gradient)
                                    .frame(width: 36, height: 36)
                                    .overlay(Circle().stroke(Color.primary, lineWidth: accent == t.rawValue ? 3 : 0).padding(-4))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(t.name) theme")
                            .accessibilityAddTraits(accent == t.rawValue ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 6)
                    NavigationLink {
                        BackgroundPicker()
                    } label: {
                        LabeledContent("Background", value: backgroundScene.rawValue)
                    }
                }

                Section("Personalization") {
                    TextField("Your name (for greetings)", text: $name)
                    Toggle("Daily motivational message", isOn: $quotes)
                    Toggle("Morning weather", isOn: $showWeather)
                        .onChange(of: showWeather) { _, on in if on { WeatherService.shared.refresh(force: true) } }
                    if showWeather {
                        Picker("Units", selection: $fahrenheit) {
                            Text("°F").tag(true)
                            Text("°C").tag(false)
                        }
                        .onChange(of: fahrenheit) { _, _ in WeatherService.shared.refresh(force: true) }
                    }
                }

                Section("New alarm defaults") {
                    Picker("Sound", selection: $defaultSound) {
                        ForEach(SoundLibrary.all) { Text($0.name).tag($0.id) }
                    }
                    Picker("Snooze length", selection: $defaultSnooze) {
                        ForEach([1, 3, 5, 10, 15, 20, 30], id: \.self) { Text("\($0) min").tag($0) }
                    }
                    Picker("Mission difficulty", selection: $defaultDifficulty) {
                        ForEach(Difficulty.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                }

                Section {
                    Toggle("Vacation mode", isOn: vacationOn)
                    if vacationOn.wrappedValue {
                        DatePicker("Resume alarms on", selection: vacationDate, in: Date()..., displayedComponents: .date)
                    }
                } header: { Text("Vacation") } footer: {
                    Text("Pauses every alarm until the date you pick. Your alarms stay saved.")
                }

                Section {
                    Toggle("Haptic feedback", isOn: $haptics)
                    Toggle("Reduce motion on alarm screen", isOn: $reduceMotion)
                    Toggle("Larger mission text", isOn: $largeText)
                    Toggle("Backup mission after 2 minutes", isOn: $escape)
                } header: { Text("Accessibility & missions") } footer: {
                    Text("If a camera or motion mission can't work (bad light, broken sensor), Rise offers 5 hard math problems instead after 2 minutes so you're never stuck with a ringing alarm.")
                }

                Section("Sleep") {
                    NavigationLink { SleepScheduleView() } label: { Label("Sleep schedule & reminders", systemImage: "bed.double") }
                }

                Section {
                    Button { open(UIApplication.openSettingsURLString) } label: {
                        Label("Language & permissions", systemImage: "globe")
                    }
                } footer: {
                    Text("Rise follows your iPhone's language. Change it per app in iOS Settings.")
                }

                dataSection

                Section("About") {
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                    LabeledContent("Price", value: "Free. Everything unlocked.")
                    Text("No ads, no subscriptions, no account, no tracking.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .scrollContentBackground(.hidden)
            .background(SkyBackground())
            .navigationTitle("Settings")
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                if case .success(let url) = result {
                    do { dataMessage = try BackupService.importBackup(from: url); refreshSchedule() }
                    catch { dataMessage = "Couldn't read that backup: \(error.localizedDescription)" }
                }
            }
            .confirmationDialog("Delete alarms, history, sleep data and the saved wallpaper?", isPresented: $confirmWipe, titleVisibility: .visible) {
                Button("Delete Everything", role: .destructive) {
                    BackupService.deleteEverything()
                    refreshSchedule()
                    dataMessage = "All data deleted."
                }
            } message: {
                Text("This can't be undone. Export a backup first if you might want it later.")
            }
        }
    }

    private var reliabilitySection: some View {
        Section {
            LabeledContent("Alarm engine", value: engine.backend == .alarmKit ? "System alarms" : "Notifications")
            if engine.backend == .notifications {
                VStack(alignment: .leading, spacing: 6) {
                    Label(engine.alarmKitSupported ? "System alarms are off" : "System alarms need iOS 26",
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.subheadline.weight(.semibold))
                    Text("Notification alarms can't ring in Silent mode or through Focus, and each alert plays at most 30 seconds. Rise repeats the alert every 30 seconds for 3 minutes. Keep your ringer on and allow Time Sensitive notifications.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if engine.alarmKitSupported || engine.notificationStatus != .authorized {
                    Button("Allow alarms") { Task { await engine.requestPermissions() } }
                }
                if engine.notificationStatus == .denied {
                    Button("Open iOS Settings") { open(UIApplication.openSettingsURLString) }
                }
            } else {
                Text("Alarms ring through Silent mode and Focus, even if Rise is closed. Tapping “Wake Up” opens your mission; if you leave before finishing, the alarm rings again in a few minutes.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let e = engine.lastError {
                Text("Last scheduling error: \(e)").font(.caption).foregroundStyle(.red)
            }
        } header: {
            Text("Alarm reliability")
        }
    }

    private var dataSection: some View {
        Section {
            Button {
                do { exportURL = try BackupService.export() } catch { dataMessage = "Export failed: \(error.localizedDescription)" }
            } label: { Label("Create backup file", systemImage: "externaldrive.badge.plus") }
            if let url = exportURL {
                ShareLink(item: url) { Label("Save or share backup", systemImage: "square.and.arrow.up") }
            }
            Button { importing = true } label: { Label("Restore from backup", systemImage: "arrow.down.doc") }
            Button(role: .destructive) { confirmWipe = true } label: { Label("Delete all data", systemImage: "trash") }
            if let m = dataMessage { Text(m).font(.footnote).foregroundStyle(.secondary) }
        } header: { Text("Privacy & data") } footer: {
            Text("Everything is stored only on this iPhone. Backups are plain JSON files you control: save one to iCloud Drive or Files to move to a new phone. Reference photos stay on device and aren't included.")
        }
    }

    private func open(_ s: String) {
        if let u = URL(string: s) { UIApplication.shared.open(u) }
    }
}
