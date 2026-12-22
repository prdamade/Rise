import SwiftUI

struct WrappedLink: View {
    let history: RiseHistory

    var body: some View {
        let year = history.featuredYear
        NavigationLink {
            WrappedView(history: history, year: year)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 7) {
                    Label(String(year), systemImage: "sunrise.fill")
                        .font(.subheadline.bold())
                    Text("Year in Review")
                        .font(.system(.title, design: .rounded, weight: .heavy))
                    Text(year == history.currentYear ? "Your year so far" : "Your year in review")
                        .font(.subheadline)
                }
                Spacer()
                Image(systemName: "arrow.right.circle.fill").font(.title)
            }
            .foregroundStyle(.white)
            .padding(22)
            .background {
                LandscapeArt(scene: .dunes)
                    .overlay(LinearGradient(colors: [.black.opacity(0.69), .black.opacity(0.12)],
                                            startPoint: .leading, endPoint: .trailing))
            }
            .clipShape(RoundedRectangle(cornerRadius: 24))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

private extension TimeInterval {
    var recapDuration: String {
        if self < 1 && self > 0 { return "<1s" }
        if self < 60 { return "\(Int(self))s" }
        return hoursMinutes
    }
}

private struct WrappedView: View {
    let history: RiseHistory
    @State var year: Int
    @State private var page = 0
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let scenes: [Landscape] = [.peaks, .aurora, .dunes, .coast, .peaks, .aurora]

    var body: some View {
        let recap = history.recap(for: year)
        VStack(spacing: 12) {
            header
            TabView(selection: $page) {
                ForEach(scenes.indices, id: \.self) { index in
                    story(index, recap).tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .id(year)
            controls(recap)
        }
        .foregroundStyle(.white)
        .tint(.white)
        .background {
            ZStack {
                LandscapeArt(scene: scenes[page])
                    .id(page)
                    .transition(.opacity)
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: page)
                .overlay(LinearGradient(colors: [.black.opacity(0.47), .black.opacity(0.13),
                                                 .black.opacity(0.66), .black.opacity(0.72)],
                                        startPoint: .top, endPoint: .bottom))
                .ignoresSafeArea()
        }
        .toolbar(.hidden, for: .navigationBar, .tabBar)
        .onChange(of: year) { _, _ in page = 0 }
    }

    private var header: some View {
        VStack(spacing: 12) {
            HStack(spacing: 5) {
                ForEach(scenes.indices, id: \.self) { index in
                    Capsule().fill(.white.opacity(index <= page ? 1 : 0.28)).frame(height: 4)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Page \(page + 1) of \(scenes.count)")
            HStack {
                Menu {
                    Picker("Year", selection: $year) {
                        ForEach(history.years, id: \.self) { option in
                            Text(String(option)).tag(option)
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text("Year in Review").bold()
                        Text(String(year))
                        Image(systemName: "chevron.down").font(.caption.bold())
                    }
                    .frame(minHeight: 44)
                }
                .accessibilityHint("Choose a year")
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44)
                        .background(.black.opacity(0.26), in: Circle())
                }.accessibilityLabel("Close")
            }
        }
        .padding(.horizontal, 22).padding(.top, 8)
    }

    private func controls(_ recap: RiseHistory.Recap) -> some View {
        HStack(spacing: 14) {
            Button { move(to: page - 1) } label: {
                Image(systemName: "arrow.left").frame(width: 48, height: 48)
                    .overlay(Circle().stroke(.white.opacity(0.6)))
            }.disabled(page == 0).opacity(page == 0 ? 0.32 : 1).accessibilityLabel("Previous page")
            if page == scenes.count - 1 {
                Button { move(to: 0) } label: {
                    Image(systemName: "arrow.counterclockwise").frame(width: 48, height: 48)
                }.accessibilityLabel("Replay")
                RecapShareButton(recap: recap)
            } else {
                Button { move(to: page + 1) } label: {
                    Label("Next", systemImage: "arrow.right")
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .foregroundStyle(.black).background(.white, in: Capsule())
                }
            }
        }
        .font(.headline)
        .padding(.horizontal, 24).padding(.bottom, 16)
    }

    private func move(to index: Int) {
        guard scenes.indices.contains(index) else { return }
        Haptics.selection()
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.28)) { page = index }
    }

    private func story(_ index: Int, _ recap: RiseHistory.Recap) -> some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Spacer(minLength: 8)
                    if index < 5 {
                        WrappedMotion(page: index, active: page == index)
                            .frame(height: min(208, max(105, geo.size.height * 0.32)))
                    }
                    switch index {
                    case 0:
                        let name = AppSettings.userName.trimmingCharacters(in: .whitespacesAndNewlines)
                        headline(index, "sunrise.fill", name.isEmpty ? "Your mornings" : "Your mornings, \(name)",
                                 Double(recap.wakeUps), recap.wakeUps == 1 ? "successful wake-up" : "successful wake-ups")
                        Text(recap.alarmCount == 0 ? "Finish an alarm to start your wake-up history." :
                                "You finished \(recap.wakeUps) of \(recap.alarmCount) recorded alarms.")
                    case 1:
                        headline(index, "moon.stars.fill", "After lights out", recap.sleepTime, "of sleep logged", duration: true)
                        if recap.sleepTime == 0 {
                            Text("Log a night in Sleep or import your sleep history from Apple Health.")
                        } else {
                            let days = Int(recap.sleepTime / 86400)
                            Text(days > 0 ? "That adds up to \(days) full \(days == 1 ? "day" : "days") of rest." :
                                    "Every completed sleep session counts, even a short nap.")
                        }
                    case 2:
                        headline(index, "alarm.fill", "Five more minutes?", Double(recap.snoozedAlarms),
                                 recap.snoozedAlarms == 1 ? "alarm snoozed" : "alarms snoozed")
                        Text(recap.alarmCount == 0 ? "No alarms recorded for this year." :
                                "You hit snooze \(recap.snoozes) \(recap.snoozes == 1 ? "time" : "times") across \(recap.alarmCount) recorded alarms.")
                    case 3:
                        headline(index, "waveform", "Your wind-down mix", recap.soundTime, "of sleep sounds", duration: true)
                        if let id = recap.favorite, let sound = SleepSound(rawValue: id) {
                            Label("\(sound.title) was your favorite at \(recap.favoriteTime.recapDuration).", systemImage: sound.icon)
                        } else {
                            Text("No listening time recorded. Sleep sound history starts with this update.")
                        }
                    case 4:
                        headline(index, "trophy.fill", "Your milestones", Double(recap.awards.count),
                                 recap.awards.count == 1 ? "new achievement" : "new achievements")
                        if recap.awards.isEmpty {
                            Text("No first-time unlocks this year. See all your badges in Stats.")
                        }
                        ForEach(Array(recap.awards.enumerated()), id: \.element.id) { position, award in
                            HStack {
                                Image(systemName: award.icon).frame(width: 32)
                                Text(award.title).bold()
                                Spacer()
                                if let date = award.earned {
                                    Text(date.formatted(.dateTime.month(.abbreviated).day())).font(.subheadline)
                                }
                            }
                            .modifier(StoryReveal(active: page == index, order: position))
                        }
                    default:
                        Text(year == history.currentYear ? "Your year so far" : "Your year in review")
                            .font(.system(.largeTitle, design: .rounded, weight: .heavy))
                        RecapRows(recap: recap, active: page == index)
                    }
                }
                .font(.body.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: max(0, geo.size.height - 56), alignment: .bottomLeading)
                .padding(28)
                .shadow(color: .black.opacity(0.28), radius: 5, y: 2)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func headline(_ index: Int, _ icon: String, _ title: String, _ value: Double,
                          _ caption: String, duration: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).font(.title3.bold())
            StoryCounter(target: value, duration: duration, active: page == index)
                .font(.system(size: 80, weight: .heavy, design: .rounded))
                .lineLimit(1).minimumScaleFactor(0.36)
            Text(caption).font(.system(.title, design: .rounded, weight: .bold))
        }
        .accessibilityElement(children: .combine)
    }
}

private struct StoryCounter: View {
    let target: Double
    let duration: Bool
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var progress = 0.0

    var body: some View {
        NumberFrame(value: target * (reduced ? 1 : progress), duration: duration)
            .monospacedDigit()
            .accessibilityLabel(duration ? target.recapDuration : String(Int(target)))
            .onChange(of: active, initial: true) { _, on in
                if on && !reduced {
                    withAnimation(.easeOut(duration: 1.1)) { progress = 1 }
                } else { progress = on ? 1 : 0 }
            }
    }

    private struct NumberFrame: View, Animatable {
        var value: Double
        let duration: Bool
        var animatableData: Double {
            get { value }
            set { value = newValue }
        }
        var body: some View {
            Text(duration ? value.recapDuration : String(Int(value.rounded())))
        }
    }
}

private struct StoryReveal: ViewModifier {
    let active: Bool?
    let order: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduced

    func body(content: Content) -> some View {
        let visible = reduced || active == nil || shown
        content
            .opacity(visible ? 1 : 0)
            .offset(y: visible ? 0 : 14)
            .onChange(of: active, initial: true) { _, on in
                if on == true && !reduced {
                    withAnimation(.easeOut(duration: 0.42).delay(0.07 * Double(order))) { shown = true }
                } else { shown = on == true }
            }
    }
}

private struct RecapRows: View {
    let recap: RiseHistory.Recap
    // The static share poster always renders every row immediately.
    var active: Bool? = nil

    var body: some View {
        VStack(spacing: 14) {
            row(0, "moon.stars.fill", "Sleep logged", recap.sleepTime.recapDuration)
            row(1, "sunrise.fill", "Wake-ups", String(recap.wakeUps))
            row(2, "alarm.fill", "Alarms snoozed", String(recap.snoozedAlarms))
            row(3, "hand.tap.fill", "Snooze taps", String(recap.snoozes))
            row(4, "waveform", "Sleep sounds", recap.soundTime.recapDuration)
            row(5, "trophy.fill", "New badges", String(recap.awards.count))
        }
        .padding(18)
        .background(.black.opacity(0.38), in: RoundedRectangle(cornerRadius: 22))
    }

    private func row(_ index: Int, _ icon: String, _ title: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).frame(width: 22)
            Text(title)
            Spacer(minLength: 2)
            Text(value).bold().monospacedDigit().layoutPriority(1)
        }
        .accessibilityElement(children: .combine)
        .modifier(StoryReveal(active: active, order: index))
    }
}

private struct RecapShareButton: View {
    let recap: RiseHistory.Recap

    var body: some View {
        let poster = VStack(alignment: .leading, spacing: 12) {
            Label("Year in Review", systemImage: "sunrise.fill").font(.title2.bold())
            Text(String(recap.year)).font(.system(size: 76, weight: .heavy, design: .rounded))
            Spacer()
            RecapRows(recap: recap).font(.headline)
        }
        .dynamicTypeSize(.large)
        .foregroundStyle(.white)
        .padding(28)
        .frame(width: 390, height: 650)
        .background { LandscapeArt(scene: .aurora).overlay(.black.opacity(0.25)) }
        let renderer = ImageRenderer(content: poster)
        let image = Image(uiImage: render(renderer))
        ShareLink(item: image, preview: SharePreview("Year in Review", image: image)) {
            Label("Share recap", systemImage: "square.and.arrow.up")
                .frame(maxWidth: .infinity, minHeight: 50)
                .foregroundStyle(.black).background(.white, in: Capsule())
        }
    }

    private func render(_ renderer: ImageRenderer<some View>) -> UIImage {
        renderer.scale = 3
        return renderer.uiImage ?? UIImage()
    }
}
