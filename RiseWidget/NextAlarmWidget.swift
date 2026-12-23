import SwiftUI
import WidgetKit

struct NextAlarmEntry: TimelineEntry {
    let date: Date
    let next: NextRing?
}

struct NextAlarmProvider: TimelineProvider {
    func placeholder(in context: Context) -> NextAlarmEntry {
        NextAlarmEntry(date: .now, next: NextRing(date: Calendar.current.date(bySettingHour: 7, minute: 0, second: 0, of: .now) ?? .now, label: "Morning"))
    }

    func getSnapshot(in context: Context, completion: @escaping (NextAlarmEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : current(.now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NextAlarmEntry>) -> Void) {
        let now = current(.now)
        // Clear the time once it has rung. The app sends the following one.
        if let next = now.next {
            completion(Timeline(entries: [now, NextAlarmEntry(date: next.date.addingTimeInterval(60), next: nil)], policy: .atEnd))
        } else {
            completion(Timeline(entries: [now], policy: .after(.now.addingTimeInterval(6 * 3600))))
        }
    }

    private func current(_ date: Date) -> NextAlarmEntry {
        NextAlarmEntry(date: date, next: NextRing.load().flatMap { $0.date > date ? $0 : nil })
    }
}

struct NextAlarmView: View {
    let entry: NextAlarmEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                Label(entry.next.map { time($0) } ?? "Open Wake", systemImage: "alarm")
            case .accessoryRectangular:
                VStack(alignment: .leading) {
                    Label("Next alarm", systemImage: "alarm").font(.headline)
                    if let next = entry.next {
                        Text("\(day(next)) \(time(next))")
                        Text(next.label).lineLimit(1).foregroundStyle(.secondary)
                    } else {
                        Text("Open Wake to check")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            default:
                VStack(alignment: .leading, spacing: 4) {
                    Image(systemName: "alarm.fill").font(.title3)
                    Spacer()
                    if let next = entry.next {
                        Text(day(next)).font(.subheadline)
                        Text(time(next)).font(.system(size: 34, weight: .bold, design: .rounded)).minimumScaleFactor(0.6).lineLimit(1)
                        Text(next.label).font(.footnote).lineLimit(1)
                    } else {
                        Text("Open Wake").font(.headline)
                        Text("to check your next alarm").font(.footnote)
                    }
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .containerBackground(for: .widget) {
            LinearGradient(colors: [Color(red: 0.71, green: 0.31, blue: 0), Color(red: 0.36, green: 0.12, blue: 0.10)],
                           startPoint: .top, endPoint: .bottom)
        }
    }

    private func time(_ next: NextRing) -> String { next.date.formatted(date: .omitted, time: .shortened) }
    private func day(_ next: NextRing) -> String {
        if Calendar.current.isDate(next.date, inSameDayAs: entry.date) { return "Today" }
        if let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: entry.date),
           Calendar.current.isDate(next.date, inSameDayAs: tomorrow) { return "Tomorrow" }
        return next.date.formatted(.dateTime.weekday(.wide))
    }
}

@main
struct NextAlarmWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: NextRing.widgetKind, provider: NextAlarmProvider()) { NextAlarmView(entry: $0) }
            .configurationDisplayName("Next alarm")
            .description("When your next alarm rings.")
            .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryInline])
    }
}
