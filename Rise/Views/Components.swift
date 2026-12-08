import SwiftUI

/// Rounded card used across the app.
struct Card<Content: View>: View {
    var padding: CGFloat = 18
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
                    .shadow(color: .black.opacity(0.05), radius: 12, y: 4)
            )
    }
}

struct StatTile: View {
    let title: String
    let value: String
    let icon: String
    var tint: Color = .accentColor

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .font(.headline)
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            Text(value)
                .font(.title2.weight(.bold))
                .fontDesign(.rounded)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Soft time-of-day background.
struct SkyBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let h = Calendar.current.component(.hour, from: Date())
        let top: Color = {
            switch h {
            case 5..<10: return Color(red: 1.0, green: 0.78, blue: 0.55)
            case 10..<17: return Color(red: 0.62, green: 0.80, blue: 1.0)
            case 17..<21: return Color(red: 0.98, green: 0.56, blue: 0.52)
            default: return Color(red: 0.22, green: 0.22, blue: 0.48)
            }
        }()
        LinearGradient(colors: [top.opacity(scheme == .dark ? 0.28 : 0.45), Color(.systemGroupedBackground)],
                       startPoint: .top, endPoint: .center)
            .ignoresSafeArea()
    }
}

struct WeekdayPicker: View {
    @Binding var days: [Int]
    private let symbols = Calendar.current.veryShortWeekdaySymbols   // index 0 = Sunday
    private var order: [Int] {
        let first = Calendar.current.firstWeekday
        return (0..<7).map { (first - 1 + $0) % 7 + 1 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                ForEach(order, id: \.self) { d in
                    let on = days.contains(d)
                    Button {
                        Haptics.selection()
                        if on { days.removeAll { $0 == d } } else { days.append(d); days.sort() }
                    } label: {
                        Text(symbols[d - 1])
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .background(Circle().fill(on ? Color.accentColor : Color.secondary.opacity(0.15)))
                            .foregroundStyle(on ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Calendar.current.weekdaySymbols[d - 1])
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            HStack {
                preset("Once", [])
                preset("Weekdays", [2, 3, 4, 5, 6])
                preset("Weekends", [1, 7])
                preset("Every day", [1, 2, 3, 4, 5, 6, 7])
            }
        }
    }

    private func preset(_ title: String, _ value: [Int]) -> some View {
        Button(title) {
            Haptics.selection()
            days = value
        }
        .font(.caption.weight(.medium))
        .buttonStyle(.bordered)
        .tint(days == value ? Color.accentColor : Color.secondary)
    }
}

extension Array where Element == Int {
    /// "Weekdays", "Mon, Wed", "Once"
    var repeatSummary: String {
        let s = Set(self)
        if s.isEmpty { return "Once" }
        if s.count == 7 { return "Every day" }
        if s == [2, 3, 4, 5, 6] { return "Weekdays" }
        if s == [1, 7] { return "Weekends" }
        let names = Calendar.current.shortWeekdaySymbols
        return self.sorted().map { names[$0 - 1] }.joined(separator: ", ")
    }
}

extension Date {
    /// "in 7h 12m"
    var countdownString: String {
        let s = max(0, timeIntervalSinceNow)
        if s < 60 { return "in less than a minute" }
        let h = Int(s) / 3600, m = (Int(s) % 3600) / 60
        if h >= 24 { return "in \(h / 24)d \(h % 24)h" }
        return h > 0 ? "in \(h)h \(m)m" : "in \(m)m"
    }
}
