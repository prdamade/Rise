import SwiftUI
import SwiftData
import UserNotifications

@main
struct RiseApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var router = AppRouter.shared
    @StateObject private var engine = AlarmEngine.shared
    @StateObject private var noise = NoiseEngine.shared
    @StateObject private var weather = WeatherService.shared
    @StateObject private var audio = AlarmAudio.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(router)
                .environmentObject(engine)
                .environmentObject(noise)
                .environmentObject(weather)
                .environmentObject(audio)
        }
        .modelContainer(Persistence.container)
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        WakeCheckCenter.registerActions()
        Task { @MainActor in
            try? BackupService.clearExports()
            _ = MissionPhotos.dir
            AlarmEngine.shared.start()
        }
        return true
    }

    /// Alarm notification while Wake is open: switch to the in-app ringing screen instead of a banner.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let info = notification.request.content.userInfo
        if let e = info["eventID"] as? String, let a = info["alarmID"] as? String {
            Task { @MainActor in AppRouter.shared.handleFired(eventID: e, alarmID: a) }
            completionHandler([])
        } else {
            completionHandler([.banner, .sound, .list])
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if response.actionIdentifier == WakeCheckCenter.confirmAction {
            // Finish cancelling the next ring before iOS suspends the app again.
            Task { @MainActor in
                await WakeCheckCenter.shared.confirm()
                completionHandler()
            }
            return
        }
        let info = response.notification.request.content.userInfo
        if let e = info["eventID"] as? String, let a = info["alarmID"] as? String {
            Task { @MainActor in AppRouter.shared.handleFired(eventID: e, alarmID: a) }
        }
        completionHandler()
    }
}

struct RootView: View {
    @EnvironmentObject private var router: AppRouter
    @ObservedObject private var check = WakeCheckCenter.shared
    @Environment(\.scenePhase) private var phase
    @AppStorage(Keys.appearance) private var appearance = 0
    @AppStorage(Keys.accent) private var accent = AccentTheme.sunrise.rawValue
    @AppStorage(Keys.onboarded) private var onboarded = false

    private var scheme: ColorScheme? { appearance == 1 ? .light : (appearance == 2 ? .dark : nil) }
    private var tint: Color { (AccentTheme(rawValue: accent) ?? .sunrise).color }

    var body: some View {
        TabView(selection: $router.selectedTab) {
            HomeView()
                .tabItem { Label("Alarms", systemImage: "alarm.fill") }
                .tag(0)
            SleepView()
                .tabItem { Label("Sleep", systemImage: "bed.double.fill") }
                .tag(1)
            StatsView()
                .tabItem { Label("Stats", systemImage: "chart.bar.fill") }
                .tag(2)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                .tag(3)
        }
        .safeAreaInset(edge: .top) {
            if Persistence.temporary {
                Text("Storage unavailable. Changes won’t persist. Reopen Wake and use a backup alarm.")
                    .font(.footnote.bold()).padding().background(.regularMaterial)
            }
        }
        .tint(tint)
        .preferredColorScheme(scheme)
        // One cover for everything that must not be missed, so a check can turn into a ring without closing first.
        .fullScreenCover(isPresented: Binding(get: { router.ringing != nil || check.asking != nil }, set: { _ in })) {
            ZStack {
                if let session = router.ringing, !(router.showingSummary && check.asking != nil) {
                    RingingView(session: session).id(session.id)
                } else if let question = check.asking {
                    WakeCheckView(check: question)
                }
            }
            .tint(tint)
            .preferredColorScheme(.dark)
            .interactiveDismissDisabled()
        }
        .sheet(isPresented: Binding(get: { !onboarded }, set: { if !$0 { onboarded = true } })) {
            OnboardingView { onboarded = true }
                .tint(tint)
                .interactiveDismissDisabled()
        }
        .onChange(of: phase) { _, p in
            NoiseEngine.shared.checkpoint()
            if p == .active {
                Task {
                    await AlarmEngine.shared.refreshPermissions()
                    router.checkPendingRings()
                }
                WeatherService.shared.refresh()
                Task { await SnoreAnalyzer.shared.run() }
            }
        }
    }
}

struct OnboardingView: View {
    var onDone: () -> Void
    @State private var page = 0
    @State private var requesting = false
    @AppStorage(Keys.userName) private var name = ""

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                welcome.tag(0)
                missions.tag(1)
                ScrollView { permissions }.tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            Button {
                if page < 2 {
                    withAnimation { page += 1 }
                } else {
                    requesting = true
                    Task {
                        await AlarmEngine.shared.requestPermissions()
                        requesting = false
                        onDone()
                    }
                }
            } label: {
                Text(page < 2 ? "Continue" : (requesting ? "Setting up…" : "Allow Alarms & Get Started"))
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(.filled)
            .padding()
            .disabled(requesting)
            if page == 2 { Button("Set up later", action: onDone).disabled(requesting).padding(.bottom) }
        }
        .background(SkyBackground())
    }

    private var welcome: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "sunrise.fill")
                .font(.system(size: 84))
                .foregroundStyle(AccentTheme.current.gradient)
                .symbolEffect(.pulse)
            Text("Wake").font(.system(size: 48, weight: .bold, design: .rounded))
            Text("Alarms, sleep sounds and a look back at your year.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            TextField("First name (optional)", text: $name)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal, 40)
            Spacer()
        }
        .padding()
    }

    private var missions: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer()
            Text("Wake-up missions").font(.largeTitle.bold())
            Text("Try a puzzle or movement after an alarm. Choose activities you can do safely and stop if you feel unsteady.")
                .foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                ForEach(MissionType.allCases) { m in
                    VStack(spacing: 6) {
                        Image(systemName: m.icon).font(.title2).foregroundStyle(Color.accentColor)
                        Text(m.title).font(.caption.weight(.medium))
                    }
                    .frame(maxWidth: .infinity, minHeight: 80)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                }
            }
            Spacer()
        }
        .padding(24)
    }

    private var permissions: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            Text("How alarms work").font(.largeTitle.bold())
            row("alarm.waves.left.and.right.fill", "System alarms (iOS 26+)",
                "Wake uses Apple's AlarmKit, so alarms ring in Silent mode and through Focus, even when Wake is closed.")
            row("bell.badge.fill", "Older iOS versions",
                "Alarms are time-sensitive notifications. They can't override Silent mode, and sound plays for up to 30 seconds per alert. Keep your ringer on.")
            row("exclamationmark.triangle", "Test your alarm",
                "Use a backup for important events. Reopen Wake regularly to schedule future alarms.")
            row("lock.shield.fill", "Privacy",
                "Sleep history stays in the app unless you choose to share it or save to Health. Optional weather sends rounded coordinates to Open-Meteo.")
            Link("Privacy Policy", destination: URL(string: "https://github.com/prdamade/Rise/blob/main/PRIVACY.md")!)
            Spacer()
        }
        .padding(24)
    }

    private func row(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon).font(.title2).foregroundStyle(Color.accentColor).frame(width: 36)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}
