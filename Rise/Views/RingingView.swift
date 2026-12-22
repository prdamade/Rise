import SwiftUI
import SwiftData

struct RingingView: View {
    let session: RingSession
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var weather: WeatherService
    @AppStorage(Keys.reduceMotion) private var reduceMotion = false
    @AppStorage(Keys.showQuotes) private var showQuotes = true
    @AppStorage(Keys.showWeather) private var showWeather = false

    enum Phase { case ringing, mission, done }
    @State private var phase: Phase = .ringing
    @State private var snapshot: AlarmSnapshot?
    @State private var missionStart: Date?
    @State private var missionSeconds: Double = 0
    @State private var pulse = false
    @State private var lastSleep: TimeInterval?

    var body: some View {
        ZStack {
            background
            switch phase {
            case .ringing: ringingContent
            case .mission: missionContent
            case .done: doneContent
            }
        }
        .onAppear(perform: begin)
        .onDisappear { AlarmAudio.shared.stop() }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { _ in
            // Keep pushing the safety ring forward while the user is still here.
            guard phase != .done, !session.isPreview, !(snapshot?.missions.isEmpty ?? true) else { return }
            Task { await AlarmEngine.shared.armBackup(for: session.event) }
        }
    }

    private var background: some View {
        LinearGradient(colors: [AccentTheme.current.color.opacity(0.55), Color.black],
                       startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
    }

    // MARK: Phases

    private var ringingContent: some View {
        VStack(spacing: 20) {
            if session.isPreview {
                Text("PREVIEW").font(.caption.bold()).padding(.horizontal, 10).padding(.vertical, 4)
                    .background(.white.opacity(0.15), in: Capsule())
            }
            Spacer()
            ZStack {
                Circle().fill(AccentTheme.current.color.opacity(0.25))
                    .frame(width: 220, height: 220)
                    .scaleEffect(pulse && !reduceMotion ? 1.15 : 0.9)
                Circle().fill(AccentTheme.current.color.opacity(0.4))
                    .frame(width: 160, height: 160)
                    .scaleEffect(pulse && !reduceMotion ? 1.05 : 0.95)
                Image(systemName: "sun.max.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(.white)
                    .rotationEffect(.degrees(pulse && !reduceMotion ? 20 : 0))
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 1.1).repeatForever(autoreverses: true), value: pulse)
            .accessibilityHidden(true)

            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Text(ctx.date.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 76, weight: .bold, design: .rounded))
                    .monospacedDigit()
            }
            Text(snapshot?.label ?? "Alarm")
                .font(.title2.weight(.semibold))
                .foregroundStyle(.white.opacity(0.85))
            if session.event.kind == .smart {
                Label("Early alarm based on your sleep timer.", systemImage: "sparkles")
                    .font(.footnote).foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center).padding(.horizontal)
            }
            Spacer()

            Button {
                Haptics.heavy()
                startMissions()
            } label: {
                Text((snapshot?.missions.isEmpty ?? true) ? "Turn Off" : "Start Mission")
                    .font(.title3.weight(.bold))
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .background(.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .foregroundStyle(.black)
            }
            .buttonStyle(PressableStyle())
            .padding(.horizontal, 24)

            if canSnooze, let s = snapshot {
                Button {
                    Haptics.medium()
                    router.snooze(session: session, minutes: s.snoozeMinutes)
                } label: {
                    Text("Snooze \(s.snoozeMinutes) min\(snoozesLeftText)")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(.white.opacity(0.15), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .foregroundStyle(.white)
                }
                .buttonStyle(PressableStyle())
                .padding(.horizontal, 24)
            }
            if session.isPreview {
                Button("Close preview") { router.close() }
                    .foregroundStyle(.white.opacity(0.7))
            }
            Spacer().frame(height: 12)
        }
        .foregroundStyle(.white)
        .onAppear { pulse = true }
    }

    private var missionContent: some View {
        VStack {
            HStack {
                if session.isPreview {
                    Button("Close") { router.close() }.foregroundStyle(.white.opacity(0.8))
                } else {
                    Button("Stop for safety") { router.endForSafety(session) }
                        .foregroundStyle(.white).frame(minHeight: 44)
                }
                Spacer()
                Image(systemName: "speaker.wave.1.fill").foregroundStyle(.white.opacity(0.6))
                    .accessibilityLabel("Alarm volume lowered during mission")
            }
            .padding(.horizontal)
            MissionHost(missions: snapshot?.missions ?? [],
                        onActivity: {},
                        onIdle: backToRinging,
                        onFinished: finish)
                .padding(.vertical)
                .background(
                    RoundedRectangle(cornerRadius: 32, style: .continuous)
                        .fill(Color(.systemBackground))
                        .ignoresSafeArea(edges: .bottom)
                )
                .environment(\.colorScheme, .dark)
        }
    }

    private var doneContent: some View {
        ScrollView {
            VStack(spacing: 22) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 72))
                    .foregroundStyle(.white, AccentTheme.current.color)
                    .symbolEffect(.bounce, value: phase == .done)
                    .padding(.top, 50)
                Text(Quotes.greeting())
                    .font(.largeTitle.bold()).multilineTextAlignment(.center)
                Text(Date().formatted(.dateTime.weekday(.wide).month(.wide).day()))
                    .foregroundStyle(.white.opacity(0.7))

                VStack(spacing: 12) {
                    if missionSeconds > 0 {
                        infoRow("timer", "Mission time", "\(Int(missionSeconds))s")
                    }
                    if let s = lastSleep {
                        infoRow("bed.double.fill", "Sleep logged", s.hoursMinutes)
                    }
                    if showWeather, let w = weather.current {
                        infoRow(w.symbol, w.summary, "\(Int(w.temperature.rounded()))\(w.unit) · H \(Int(w.high.rounded()))° L \(Int(w.low.rounded()))°")
                        Link("Weather by Open-Meteo", destination: URL(string: "https://open-meteo.com/")!).font(.caption)
                    }
                }
                .padding(.horizontal, 24)

                if showQuotes {
                    Text("“\(Quotes.today)”")
                        .font(.title3.italic())
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                        .foregroundStyle(.white.opacity(0.9))
                }
                Button {
                    router.close()
                } label: {
                    Text("Start my day")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 58)
                        .background(.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .foregroundStyle(.black)
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
            }
            .foregroundStyle(.white)
        }
    }

    private func infoRow(_ icon: String, _ title: String, _ value: String) -> some View {
        HStack {
            Image(systemName: icon).frame(width: 28)
            Text(title)
            Spacer()
            Text(value).fontWeight(.semibold)
        }
        .padding()
        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: Logic

    private var canSnooze: Bool {
        guard let s = snapshot, s.snoozeEnabled else { return false }
        return s.snoozeLimit == 0 || session.event.snoozes < s.snoozeLimit
    }

    private var snoozesLeftText: String {
        guard let s = snapshot, s.snoozeLimit > 0 else { return "" }
        let left = s.snoozeLimit - session.event.snoozes
        return " · \(left) left"
    }

    private func begin() {
        if let p = session.previewConfig {
            snapshot = p
        } else if let a = AlarmEngine.shared.alarm(session.event.alarmID) {
            snapshot = AlarmSnapshot(a)
        }
        guard let s = snapshot else { router.close(); return }
        if !session.isPreview { NoiseEngine.shared.stop() }
        // Smart wake rings gently.
        let sound = session.event.kind == .smart ? "sunrise" : s.soundID
        let ramp = session.event.kind == .smart ? 60 : s.gradualSeconds
        AlarmAudio.shared.start(soundID: sound, volume: s.volume, gradualSeconds: ramp, vibrate: s.vibrate)
        if !session.isPreview && !s.missions.isEmpty {
            // If Wake is closed before the mission is done, the alarm rings again.
            Task { await AlarmEngine.shared.armBackup(for: session.event) }
        }
        if !session.isPreview { WeatherService.shared.refresh() }
    }

    private func startMissions() {
        guard let s = snapshot else { return }
        if s.missions.isEmpty {
            finish()
            return
        }
        if missionStart == nil { missionStart = Date() }
        AlarmAudio.shared.duck(true)
        withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { phase = .mission }
    }

    private func backToRinging() {
        guard phase == .mission else { return }
        AlarmAudio.shared.duck(false)
        withAnimation { phase = .ringing }
    }

    private func finish() {
        missionSeconds = missionStart.map { Date().timeIntervalSince($0) } ?? 0
        let ctx = Persistence.context
        let types = (snapshot?.missions ?? []).map(\.type.rawValue)
        router.finish(session: session, missionSeconds: missionSeconds, missionTypes: types)
        let sessions = (try? ctx.fetch(FetchDescriptor<SleepSession>(sortBy: [SortDescriptor(\.start, order: .reverse)]))) ?? []
        if let last = sessions.first, let end = last.end, Date().timeIntervalSince(end) < 600 {
            lastSleep = last.duration
        }
        Haptics.success()
        withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { phase = .done }
    }
}
