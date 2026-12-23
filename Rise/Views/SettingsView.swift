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
    @AppStorage(Keys.missionVolume) private var missionVolume = 0.25
    @AppStorage(Keys.editLock) private var editLock = 0
    @AppStorage(Keys.recordSnoring) private var recordSnoring = false
    @AppStorage(Keys.clipDays) private var clipDays = 7

    @State private var exportURL: URL?
    @State private var importing = false
    @State private var dataMessage: String?
    @State private var weatherConsent = false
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
                    Toggle("Morning weather", isOn: Binding(
                        get: { showWeather },
                        set: { enabled in
                            if enabled { weatherConsent = true }
                            else { showWeather = false; WeatherService.shared.reset() }
                        }
                    ))
                    Link("Open-Meteo privacy and terms", destination: URL(string: "https://open-meteo.com/en/terms")!)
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
                        Text("Surprise me").tag(SoundChoice.random)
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
                    Picker("Edit lock", selection: $editLock) {
                        ForEach(EditLock.choices, id: \.self) { Text($0 == 0 ? "Off" : ($0 < 60 ? "\($0) min before" : "\($0 / 60) hr before")).tag($0) }
                    }
                    .disabled(engine.anyLocked)
                } footer: {
                    Text(engine.anyLocked ? "Locked until your next alarm is done." : "Stops you from switching off or changing an alarm with a mission this close to its time.")
                }

                Section {
                    Toggle("Vacation mode", isOn: vacationOn)
                        .disabled(!vacationOn.wrappedValue && engine.anyLocked)
                    if vacationOn.wrappedValue {
                        DatePicker("Resume alarms on", selection: vacationDate, in: Date()..., displayedComponents: .date)
                    }
                } header: { Text("Vacation") } footer: {
                    Text("Pauses every alarm until the date you pick. Your alarms stay saved.")
                }

                Section {
                    Picker("Alarm during missions", selection: $missionVolume) {
                        Text("Muted").tag(0.0)
                        Text("Quiet").tag(0.25)
                        Text("Half").tag(0.5)
                        Text("Full volume").tag(1.0)
                    }
                    Toggle("Haptic feedback", isOn: $haptics)
                    Toggle("Reduce motion on alarm screen", isOn: $reduceMotion)
                    Toggle("Larger mission text", isOn: $largeText)
                    Toggle("Backup mission after 2 minutes", isOn: $escape)
                } header: { Text("Accessibility & missions") } footer: {
                    Text("Choose movement only where it is safe. During a mission, hold the stop button for 10 seconds to end the alarm. The backup option offers math if a sensor mission stalls.")
                }

                Section("Sleep") {
                    NavigationLink { SleepScheduleView() } label: { Label("Sleep schedule & reminders", systemImage: "bed.double") }
                    Toggle("Listen for snoring", isOn: $recordSnoring)
                    if recordSnoring {
                        Picker("Delete clips after", selection: $clipDays) {
                            ForEach([1, 3, 7, 30], id: \.self) { Text("\($0) day\($0 == 1 ? "" : "s")").tag($0) }
                        }
                    }
                }

                Section {
                    Button { open(UIApplication.openSettingsURLString) } label: {
                        Label("Language & permissions", systemImage: "globe")
                    }
                } footer: {
                    Text("Review permissions in iOS Settings. Manage sleep access in Apple Health.")
                }

                dataSection

                Section("Privacy & support") {
                    Link("Privacy Policy", destination: URL(string: "https://github.com/prdamade/Rise/blob/main/PRIVACY.md")!)
                    Link("Consumer Health Data Privacy Policy", destination: URL(string: "https://github.com/prdamade/Rise/blob/main/HEALTH-PRIVACY.md")!)
                    Link("Help and support", destination: URL(string: "https://github.com/prdamade/Rise/blob/main/SUPPORT.md")!)
                    Link("pradamadedev@gmail.com", destination: URL(string: "mailto:pradamadedev@gmail.com")!)
                    Text("Sleep times are estimates for personal use. Wake cannot diagnose or treat a sleep condition.")
                        .font(.footnote).foregroundStyle(.secondary)
                }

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
            .onDisappear { exportURL = nil; try? BackupService.clearExports() }
            .alert("Allow local weather?", isPresented: $weatherConsent) {
                Button("Cancel", role: .cancel) {}
                Button("Allow weather") {
                    showWeather = true
                    WeatherService.shared.refresh(force: true)
                }
            } message: {
                Text("To show forecasts, Wake sends your location rounded to one decimal place to Open-Meteo. It receives your IP address and may keep request logs for 90 days. Turn this off here at any time.")
            }
            .confirmationDialog("Delete Wake data from this iPhone?", isPresented: $confirmWipe, titleVisibility: .visible) {
                Button("Delete Everything", role: .destructive) {
                    exportURL = nil
                    do {
                        try BackupService.deleteEverything()
                        dataMessage = "Local records and files deleted. Check iOS for any remaining alerts."
                    } catch {
                        dataMessage = "Could not finish deleting all data. Reopen Wake and try again."
                    }
                }
            } message: {
                Text("This removes alarms, history, settings, imported sounds, snoring clips, saved photos and codes. Apple Health records, original files, provider logs and shared copies are separate. This cannot be undone.")
            }
        }
    }

    private var reliabilitySection: some View {
        Section {
            Text("Test alarms and use a backup for important events. Repeating alarms keep ringing on their own, but mission reminders are only booked for the next one. Open Wake now and then.")
                .font(.footnote).foregroundStyle(.secondary)
            LabeledContent("Alarm engine", value: engine.backend == .alarmKit ? "System alarms" : "Notifications")
            if engine.backend == .notifications {
                VStack(alignment: .leading, spacing: 6) {
                    Label(engine.alarmKitSupported ? "System alarms are off" : "System alarms need iOS 26",
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.warningText)
                        .font(.subheadline.weight(.semibold))
                    Text("Notification alarms can't ring in Silent mode or through Focus, and each alert plays at most 30 seconds. Wake repeats the alert every 30 seconds for 3 minutes. Keep your ringer on and allow Time Sensitive notifications.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if engine.alarmKitSupported || engine.notificationStatus != .authorized {
                    Button("Allow alarms") { Task { await engine.requestPermissions() } }
                }
                if engine.notificationStatus == .denied {
                    Button("Open iOS Settings") { open(UIApplication.openSettingsURLString) }
                }
            } else {
                Text("System alarms can sound in Silent mode and Focus. A side or volume button silences the alert, so an alarm with a mission rings again after 3, 7 and 12 minutes until you finish it.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let e = engine.lastError {
                Text("Last scheduling error: \(e)").font(.caption).foregroundStyle(Color.dangerText)
            }
        } header: {
            Text("Alarm reliability")
        }
    }

    private var dataSection: some View {
        Section {
            Button {
                do { exportURL = try BackupService.export() } catch { dataMessage = "Export failed: \(error.localizedDescription)" }
            } label: { Label("Export alarm settings", systemImage: "externaldrive.badge.plus") }
            if let url = exportURL {
                ShareLink(item: url) { Label("Save or share backup", systemImage: "square.and.arrow.up") }
            }
            Button { importing = true } label: { Label("Restore from backup", systemImage: "arrow.down.doc") }
            Button(role: .destructive) { confirmWipe = true } label: { Label("Delete all data", systemImage: "trash") }
            if let m = dataMessage { Text(m).font(.footnote).foregroundStyle(.secondary) }
        } header: { Text("Privacy & data") } footer: {
            Text("Alarm exports are readable JSON, including labels and sound names. History, sleep, snoring clips, photos, codes and audio files are omitted. After restoring, register photo and code missions again and check your sounds before enabling alarms. Older backups may contain sensitive data.")
        }
    }

    private func open(_ s: String) {
        if let u = URL(string: s) { UIApplication.shared.open(u) }
    }
}
