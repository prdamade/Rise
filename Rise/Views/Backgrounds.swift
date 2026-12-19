import SwiftUI

enum Landscape: String, CaseIterable, Identifiable {
    case automatic = "Time of day"
    case dunes = "Ember dunes"
    case coast = "Blue hour"
    case aurora = "Northern lights"
    case peaks = "Alpine rose"
    case plain = "Plain"

    var id: String { rawValue }

    func resolved(at date: Date) -> Landscape {
        guard self == .automatic else { return self }
        switch Calendar.current.component(.hour, from: date) {
        case 5..<10: return .peaks
        case 10..<17: return .coast
        case 17..<21: return .dunes
        default: return .aurora
        }
    }

    // Upper sky, horizon, distant ridge, middle ridge, foreground.
    var colors: [Color] {
        let hex: [Int]
        switch self {
        case .dunes: hex = [0x9E325A, 0xFFC677, 0xEE7948, 0xAE394B, 0x491D42]
        case .coast: hex = [0x243B94, 0x84E6EB, 0x328EC1, 0x1C5696, 0x12265A]
        case .peaks: hex = [0x7254B2, 0xFFBDAE, 0xBD6DA3, 0x734781, 0x331F59]
        case .aurora: hex = [0x0A1140, 0x299999, 0x115674, 0x173267, 0x08153D]
        default: return Array(repeating: Color(.systemGroupedBackground), count: 5)
        }
        return hex.map {
            Color(red: Double($0 >> 16) / 255, green: Double(($0 >> 8) & 255) / 255, blue: Double($0 & 255) / 255)
        }
    }
}

/// Draw at the actual destination size, from a Settings thumbnail to the full screen.
struct LandscapeArt: View {
    let scene: Landscape

    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            guard w > 0, h > 0 else { return }
            let colors = scene.colors
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                Gradient(colors: [colors[0], colors[1]]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h * 0.61)))
            guard scene != .plain else { return }
            let night = scene == .aurora || scene == .coast
            let radius = min(w, h) * 0.125
            let sun = CGPoint(x: w * (scene == .peaks ? 0.31 : 0.73), y: h * 0.365)
            if night {
                for i in 0..<54 {
                    let x = CGFloat((i * 83 + 17) % 101) * w / 101
                    let y = CGFloat((i * i * 43 + 21) % 131) * h / 305
                    let d = CGFloat(i % 3 + 1) * radius * 0.018
                    context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: d, height: d)),
                                 with: .color(.white.opacity(0.78)))
                }
            }
            if scene == .aurora {
                for i in 0..<74 {
                    let u = CGFloat(i) / 74
                    var ribbon = Path()
                    ribbon.move(to: CGPoint(x: 0, y: h * (0.55 - u * 0.37)))
                    ribbon.addCurve(to: CGPoint(x: w, y: h * (0.12 - u * 0.24)),
                                    control1: CGPoint(x: w * 0.56, y: h * (0.46 - u * 0.52)),
                                    control2: CGPoint(x: w * 0.24, y: h * (0.16 - u * 0.09)))
                    context.stroke(ribbon, with: .color(.mint.opacity(0.12 * (1 - Double(u)))), lineWidth: h / 110)
                }
            }
            for i in [3.2, 2.1, 1.45, 1.0] {
                let r = radius * CGFloat(i)
                let circle = CGRect(x: sun.x - r, y: sun.y - r, width: 2*r, height: 2*r)
                let tone = night ? Color.white : Color(red: 1, green: 0.94, blue: 0.74)
                context.fill(Path(ellipseIn: circle), with: .color(tone.opacity(i == 1 ? 1 : 0.11)))
            }

            for layer in 0..<3 {
                let level = 0.53 + Double(layer) * 0.15
                var ridge = Path()
                ridge.move(to: CGPoint(x: 0, y: h))
                for i in 0...160 {
                    let x = Double(i) / 160
                    let shift = Double(layer) * 2.3
                    let y: Double
                    switch scene {
                    case .dunes:
                        y = level + 0.096 * sin(5.1 * x + shift) + 0.023 * cos(10 * x - shift)
                    case .coast:
                        y = level + 0.038 * sin(6 * x + shift) + 0.018 * cos(12 * x + shift)
                    default:
                        let peak = abs(sin(5.5 * x + shift))
                        let detail = 0.025 * sin(29 * x + shift) + 0.009 * cos(122 * x)
                        y = level + 0.216 * (peak - 0.57) + detail
                    }
                    ridge.addLine(to: CGPoint(x: CGFloat(x) * w, y: CGFloat(y) * h))
                }
                ridge.addLine(to: CGPoint(x: w, y: h))
                ridge.closeSubpath()
                context.fill(ridge, with: .color(colors[layer + 2]))
            }
            if scene == .coast {
                for i in 0..<36 {
                    let offset = CGFloat((i * 53) % 37 - 18) / 120
                    let x = sun.x + offset * w
                    let y = h * (0.59 + CGFloat(i) / 96)
                    let line = CGRect(x: x, y: y, width: w * CGFloat(i % 7 + 1) / 82, height: h / 400)
                    context.fill(Path(line), with: .color(.white.opacity(0.42)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

struct SkyBackground: View {
    @AppStorage(Keys.background) private var scene = Landscape.automatic
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        TimelineView(.everyMinute) { time in
            ZStack {
                Color(.systemGroupedBackground)
                LandscapeArt(scene: scene.resolved(at: time.date))
                    .opacity(contrast == .increased ? 0.12 : (scheme == .dark ? 0.34 : 0.32))
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

struct BackgroundPicker: View {
    @AppStorage(Keys.background) private var scene = Landscape.automatic

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 138), spacing: 16)], spacing: 20) {
                ForEach(Landscape.allCases) { option in
                    Button {
                        scene = option
                        Haptics.selection()
                    } label: {
                        VStack(spacing: 9) {
                            LandscapeArt(scene: option.resolved(at: Date()))
                                .aspectRatio(0.82, contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: 20))
                                .overlay {
                                    if option == scene {
                                        RoundedRectangle(cornerRadius: 23).stroke(Color.primary, lineWidth: 2).padding(-4)
                                    }
                                }
                                .overlay(alignment: .topTrailing) {
                                    if option == scene {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.title2).foregroundStyle(.white, .black).padding(10)
                                    }
                                }
                            Text(option.rawValue).font(.subheadline.weight(.semibold))
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(option == scene ? .isSelected : [])
                }
            }
            .padding(22)
            Text("Time of day follows your local clock. Rise softens each scene behind text and controls.")
                .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 22)
        }
        .background(SkyBackground())
        .navigationTitle("Background")
    }
}
