import SwiftUI

enum Landscape: String, CaseIterable, Identifiable {
    case lighthouse = "Lighthouse"
    case mountains = "Mountains"
    case photo = "My photo"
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

struct WallpaperArt: View {
    let scene: Landscape
    let date: Date
    var previewHour: Double? = nil
    @ObservedObject private var store = WallpaperStore.shared

    var body: some View {
        switch scene {
        case .lighthouse, .mountains:
            DaylightArt(lighthouse: scene == .lighthouse, hour: previewHour ?? Daylight.hour(at: date))
        case .photo:
            if let photo = store.photo {
                WallpaperImage(image: photo.image, framing: photo.framing)
            } else {
                LandscapeArt(scene: Landscape.automatic.resolved(at: date))
            }
        default:
            LandscapeArt(scene: scene.resolved(at: date))
        }
    }
}

struct SkyBackground: View {
    @AppStorage(Keys.background) private var scene = Landscape.automatic
    @AppStorage(Keys.backgroundStrength) private var strength = 0.44
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        TimelineView(.everyMinute) { time in
            ZStack {
                Color(.systemGroupedBackground)
                WallpaperArt(scene: scene, date: time.date)
                    .opacity(contrast == .increased ? 0.12 : strength)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

private enum SampleTime: String, CaseIterable {
    case now = "Now", dawn = "Dawn", day = "Noon", dusk = "Dusk", night = "Night"

    var hour: Double? {
        switch self {
        case .now: return nil
        case .dawn: return 6.5
        case .day: return 12
        case .dusk: return 18.5
        case .night: return 23
        }
    }
}

struct BackgroundPicker: View {
    @AppStorage(Keys.background) private var scene = Landscape.automatic
    @AppStorage(Keys.backgroundStrength) private var strength = 0.44
    @State private var sample = SampleTime.now
    @State private var preview: Landscape?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Card { PhotoWallpaperPicker() }
                Card {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Wallpaper intensity").font(.headline)
                            Spacer()
                            Text(strength, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                        }
                        Slider(value: $strength, in: 0.15...0.68, step: 0.01)
                            .accessibilityLabel("Wallpaper intensity")
                        Button("Preview current wallpaper") { preview = scene }
                    }
                }
                Text("Changing light").font(.title2.bold())
                Picker("Preview time", selection: $sample) {
                    ForEach(SampleTime.allCases, id: \.self) { t in Text(t.rawValue).tag(t) }
                }.pickerStyle(.segmented)
                TimelineView(.everyMinute) { time in
                    grid([.lighthouse, .mountains], at: time.date, hour: sample.hour)
                }
                Text("Preview different hours above. Both scenes follow your phone’s clock when applied.")
                    .font(.footnote).foregroundStyle(.secondary)
                Text("More backgrounds").font(.title2.bold())
                grid([.automatic, .dunes, .coast, .aurora, .peaks, .plain], at: Date(), hour: nil)
                Text("Time of day switches between four illustrations throughout the day.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(20)
        }
        .background(SkyBackground())
        .navigationTitle("Background")
        .sheet(item: $preview) { option in
            WallpaperPreview(scene: option, sample: sample) {
                scene = option
                Haptics.selection()
                preview = nil
            }
        }
    }

    private func grid(_ options: [Landscape], at date: Date, hour: Double?) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), spacing: 16)], spacing: 18) {
            ForEach(options) { option in
                Button {
                    if option == .lighthouse || option == .mountains {
                        preview = option
                    } else {
                        scene = option
                        Haptics.selection()
                    }
                } label: {
                    VStack(spacing: 10) {
                        WallpaperArt(scene: option, date: date, previewHour: hour)
                            .aspectRatio(hour != nil || option == .lighthouse || option == .mountains ? 0.65 : 0.92,
                                         contentMode: .fit)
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
    }
}

private struct WallpaperPreview: View {
    let scene: Landscape
    @State var sample: SampleTime
    let apply: () -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Keys.backgroundStrength) private var strength = 0.44
    @State private var softened = false

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            TimelineView(.everyMinute) { time in
                WallpaperArt(scene: scene, date: time.date, previewHour: sample.hour)
                    .opacity(softened ? strength : 1)
            }
            .ignoresSafeArea()
            VStack {
                HStack {
                    Text(scene.rawValue).font(.title2.bold())
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark.circle.fill").font(.title).frame(width: 44, height: 44)
                    }.accessibilityLabel("Close")
                }
                Spacer()
                VStack(spacing: 12) {
                    if scene == .lighthouse || scene == .mountains {
                        Picker("Time", selection: $sample) {
                            ForEach(SampleTime.allCases, id: \.self) { t in Text(t.rawValue).tag(t) }
                        }.pickerStyle(.segmented)
                    }
                    Toggle("Show at app intensity", isOn: $softened)
                    Button(action: apply) {
                        Text("Use wallpaper").bold().frame(maxWidth: .infinity, minHeight: 36)
                    }.buttonStyle(.borderedProminent)
                }
                .padding(16)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
            }
            .padding(18)
        }
    }
}
