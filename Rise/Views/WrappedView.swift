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
                    Text("Rise Wrapped")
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
            controls(recap)
        }
        .foregroundStyle(.white)
        .tint(.white)
        .background {
            LandscapeArt(scene: scenes[page])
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
                        Text("Rise Wrapped").bold()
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
                    Spacer(minLength: 24)
                    switch index {
                    case 0:
                        let name = AppSettings.userName.trimmingCharacters(in: .whitespacesAndNewlines)
                        headline("sunrise.fill", name.isEmpty ? "Your mornings" : "Your mornings, \(name)",
                                 String(recap.wakeUps), recap.wakeUps == 1 ? "successful wake-up" : "successful wake-ups")
                        Text(recap.alarmCount == 0 ? "Finish an alarm to start your wake-up history." :
                                "You finished \(recap.wakeUps) of \(recap.alarmCount) recorded alarms.")
                    case 1:
                        headline("moon.stars.fill", "After lights out", recap.sleepTime.recapDuration, "of sleep logged")
                        if recap.sleepTime == 0 {
                            Text("Log a night in Sleep or import your sleep history from Apple Health.")
                        } else {
                            let days = Int(recap.sleepTime / 86400)
                            Text(days > 0 ? "That adds up to \(days) full \(days == 1 ? "day" : "days") of rest." :
                                    "Every completed sleep session counts, even a short nap.")
                        }
                    case 2:
                        headline("alarm.fill", "Five more minutes?", String(recap.snoozedAlarms),
                                 recap.snoozedAlarms == 1 ? "alarm snoozed" : "alarms snoozed")
                        Text(recap.alarmCount == 0 ? "No alarms recorded for this year." :
                                "You hit snooze \(recap.snoozes) \(recap.snoozes == 1 ? "time" : "times") across \(recap.alarmCount) recorded alarms.")
                    case 3:
                        headline("waveform", "Your wind-down mix", recap.soundTime.recapDuration, "of sleep sounds")
                        if let id = recap.favorite, let sound = NoiseEngine.Kind(rawValue: id) {
                            Label("\(sound.title) was your favorite at \(recap.favoriteTime.recapDuration).", systemImage: sound.icon)
                        } else {
                            Text("No listening time recorded. Sleep sound history starts with this update.")
                        }
                    case 4:
                        headline("trophy.fill", "Your milestones", String(recap.awards.count),
                                 recap.awards.count == 1 ? "new achievement" : "new achievements")
                        if recap.awards.isEmpty {
                            Text("No first-time unlocks this year. See all your badges in Stats.")
                        }
                        ForEach(recap.awards) { award in
                            HStack {
                                Image(systemName: award.icon).frame(width: 32)
                                Text(award.title).bold()
                                Spacer()
                                if let date = award.earned {
                                    Text(date.formatted(.dateTime.month(.abbreviated).day())).font(.subheadline)
                                }
                            }
                        }
                    default:
                        Text(year == history.currentYear ? "Your year so far" : "Your year in review")
                            .font(.system(.largeTitle, design: .rounded, weight: .heavy))
                        RecapRows(recap: recap)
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

    private func headline(_ icon: String, _ title: String, _ value: String, _ caption: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).font(.title3.bold())
            Text(value)
                .font(.system(size: 80, weight: .heavy, design: .rounded))
                .lineLimit(1).minimumScaleFactor(0.36)
            Text(caption).font(.system(.title, design: .rounded, weight: .bold))
        }
        .accessibilityElement(children: .combine)
    }
}

private struct RecapRows: View {
    let recap: RiseHistory.Recap

    var body: some View {
        VStack(spacing: 14) {
            row("moon.stars.fill", "Sleep logged", recap.sleepTime.recapDuration)
            row("sunrise.fill", "Wake-ups", String(recap.wakeUps))
            row("alarm.fill", "Alarms snoozed", String(recap.snoozedAlarms))
            row("hand.tap.fill", "Snooze taps", String(recap.snoozes))
            row("waveform", "Sleep sounds", recap.soundTime.recapDuration)
            row("trophy.fill", "New badges", String(recap.awards.count))
        }
        .padding(18)
        .background(.black.opacity(0.38), in: RoundedRectangle(cornerRadius: 22))
    }

    private func row(_ icon: String, _ title: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).frame(width: 22)
            Text(title)
            Spacer(minLength: 2)
            Text(value).bold().monospacedDigit().layoutPriority(1)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct RecapShareButton: View {
    let recap: RiseHistory.Recap

    var body: some View {
        let poster = VStack(alignment: .leading, spacing: 12) {
            Label("Rise Wrapped", systemImage: "sunrise.fill").font(.title2.bold())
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
        ShareLink(item: image, preview: SharePreview("Rise Wrapped", image: image)) {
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
