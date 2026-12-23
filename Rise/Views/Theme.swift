import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// Values come from replica/design/tokens.json. Every text pair is at least 4.5:1.

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
                  blue: Double(hex & 255) / 255)
    }

    static func adaptive(light: UInt32, dark: UInt32) -> Color {
        #if canImport(UIKit)
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(Color(hex: dark)) : UIColor(Color(hex: light)) })
        #else
        return Color(hex: light)
        #endif
    }

    /// Darker by a share of black, so a gradient never gets lighter than its fill.
    func mix(black amount: Double) -> Color {
        #if canImport(UIKit)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        let k = 1 - amount
        return Color(.sRGB, red: r * k, green: g * k, blue: b * k, opacity: a)
        #else
        return self
        #endif
    }

    static let warningText = adaptive(light: 0xA15D00, dark: 0xFF9400)
    static let dangerText = adaptive(light: 0xDB0B00, dark: 0xFF5D54)
    static let successText = adaptive(light: 0x207C38, dark: 0x33C759)
}

/// Main action button. White label on the deeper accent, so it stays readable in every theme.
struct FilledButtonStyle: ButtonStyle {
    var fill: Color
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var still

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(minHeight: 50)
            .background(fill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
            .scaleEffect(configuration.isPressed && !still ? 0.98 : 1)
    }
}

/// Safety exit: press and hold until the bar fills. Letting go starts over.
/// VoiceOver and Switch Control start the same countdown with one activation and cancel it with a second.
struct HoldToStopButton: View {
    var title = "Hold for 10 seconds to stop"
    var seconds: Double = 10
    let action: () -> Void

    @State private var began: Date?
    @State private var assisted = false
    @State private var finished = false
    private let tick = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
    @State private var now = Date()

    private var progress: Double {
        guard let began else { return 0 }
        return min(1, max(0, now.timeIntervalSince(began) / seconds))
    }

    private var label: String {
        guard began != nil else { return title }
        return "Stopping in \(max(1, Int((seconds * (1 - progress)).rounded(.up))))"
    }

    var body: some View {
        Text(label)
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(minHeight: 48)
            .background {
                GeometryReader { box in
                    ZStack(alignment: .leading) {
                        Color.white.opacity(0.14)
                        Color(hex: 0xDB0B00).frame(width: box.size.width * progress)
                    }
                }
            }
            .clipShape(Capsule())
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in if began == nil, !finished { start() } }
                    .onEnded { _ in if !assisted { began = nil } }
            )
            .onReceive(tick) { date in
                guard began != nil else { return }
                now = date
                if progress >= 1, !finished {
                    finished = true
                    began = nil
                    action()
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(began == nil ? "Starts a \(Int(seconds)) second countdown that ends the alarm" : "Cancels the countdown")
            .accessibilityAction {
                if began == nil { assisted = true; start() } else { assisted = false; began = nil }
            }
    }

    private func start() {
        now = Date()
        began = now
    }
}

/// Seconds left to answer something.
struct CountdownRing: View {
    let remaining: Int
    let total: Int
    var tint: Color

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.18), lineWidth: 12)
            Circle()
                .trim(from: 0, to: total > 0 ? CGFloat(remaining) / CGFloat(total) : 0)
                .stroke(tint, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(remaining)")
                .font(.system(size: 60, weight: .bold, design: .rounded))
                .monospacedDigit()
        }
        .frame(width: 180, height: 180)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(remaining) seconds left")
    }
}

/// Sleep score with its number. An empty ring means there was not enough data.
struct ScoreRing: View {
    let score: Int?
    var tint: Color
    var size: CGFloat = 96

    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.18), lineWidth: size / 10)
            Circle()
                .trim(from: 0, to: CGFloat(score ?? 0) / 100)
                .stroke(tint, style: StrokeStyle(lineWidth: size / 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(score.map(String.init) ?? "–")
                .font(.system(size: size * 0.34, weight: .bold, design: .rounded))
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(score.map { "Sleep score \($0) out of 100" } ?? "No sleep score yet")
    }
}

/// How the morning feels, 1 to 5.
enum Mood: Int, CaseIterable, Identifiable {
    case rough = 1, low, okay, good, great
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .rough: return "Rough"
        case .low: return "Low"
        case .okay: return "Okay"
        case .good: return "Good"
        case .great: return "Great"
        }
    }
    var icon: String {
        switch self {
        case .rough: return "cloud.bolt.rain.fill"
        case .low: return "cloud.rain.fill"
        case .okay: return "cloud.fill"
        case .good: return "cloud.sun.fill"
        case .great: return "sun.max.fill"
        }
    }
}

struct MoodPicker: View {
    @Binding var selection: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Mood.allCases) { mood in
                let on = selection == mood.rawValue
                Button {
                    selection = on ? 0 : mood.rawValue
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: mood.icon).font(.title3).frame(height: 26)
                        Text(mood.title).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .foregroundStyle(on ? .black : .white)
                    .background(on ? Color.white : Color.white.opacity(0.12),
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(mood.title)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

#if canImport(UIKit)
extension ButtonStyle where Self == FilledButtonStyle {
    /// Main action in the chosen theme.
    static var filled: FilledButtonStyle { FilledButtonStyle(fill: AccentTheme.current.fill) }
}
#endif
