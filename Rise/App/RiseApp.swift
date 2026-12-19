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
        Task { @MainActor in AlarmEngine.shared.start() }
        return true
    }

    /// Alarm notification while Rise is open: switch to the in-app ringing screen instead of a banner.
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
        let info = response.notification.request.content.userInfo
        if let e = info["eventID"] as? String, let a = info["alarmID"] as? String {
            Task { @MainActor in AppRouter.shared.handleFired(eventID: e, alarmID: a) }
        }
        completionHandler()
    }
}

struct RootView: View {
    @EnvironmentObject private var router: AppRouter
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
        .tint(tint)
        .preferredColorScheme(scheme)
        .fullScreenCover(item: $router.ringing) { session in
            RingingView(session: session)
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
                permissions.tag(2)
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
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle(radius: 18))
            .padding()
            .disabled(requesting)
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
            Text("Rise").font(.system(size: 48, weight: .bold, design: .rounded))
            Text("The alarm you can't sleep through.\nEvery feature, free, forever.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            TextField("Your first name (for greetings)", text: $name)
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
            Text("Your alarm keeps ringing until you finish a mission. Pick one or chain several.")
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
                "Rise uses Apple's AlarmKit, so alarms ring in Silent mode and through Focus, even when Rise is closed.")
            row("bell.badge.fill", "Older iOS versions",
                "Alarms are time-sensitive notifications. They can't override Silent mode, and sound plays for up to 30 seconds per alert. Keep your ringer on.")
            row("lock.shield.fill", "Your data stays here",
                "Alarms, stats and photos live on this iPhone. Nothing is uploaded. No account, no ads, no purchases.")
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
