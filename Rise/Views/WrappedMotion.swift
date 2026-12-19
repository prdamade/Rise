import SwiftUI

/// A finite animation on the visible page. No frame clock runs between stories.
struct WrappedMotion: View {
    let page: Int
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var start: Date?

    var body: some View {
        let play = active && !reduced
        Group {
            if play, let start {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { frame in
                    StoryArtwork(page: page, elapsed: max(0, frame.date.timeIntervalSince(start)))
                }
            } else {
                StoryArtwork(page: page, elapsed: 4)
            }
        }
        .task(id: play) {
            guard play else { start = nil; return }
            start = Date()
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            start = nil
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// These shapes use the same 320 by 184 artboard on screen and in render tests.
struct StoryArtwork: View {
    let page: Int
    let elapsed: Double

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / 320, size.height / 184)
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: scale, y: scale)
            let t = min(4.0, elapsed)
            let intro = 1 - pow(max(0, 1 - t / 0.8), 3)
            let gold = Color(red: 1, green: 0.86, blue: 0.42)
            let ice = Color(red: 0.61, green: 0.98, blue: 1)
            let ink = Color(red: 0.11, green: 0.09, blue: 0.28)
            let highlight = page == 1 || page == 3 ? ice : gold
            let halo = CGRect(x: -88, y: -88, width: 176, height: 176)
            context.fill(Path(ellipseIn: halo), with: .radialGradient(
                Gradient(colors: [highlight.opacity(0.46), highlight.opacity(0)]),
                center: .zero, startRadius: 8, endRadius: 88))
            for i in 0..<3 {
                let phase = (t * 0.5 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                let r = 40 + phase * 52
                let orbit = CGRect(x: -r, y: -r, width: 2*r, height: 2*r)
                context.stroke(Path(ellipseIn: orbit), with: .color(.white.opacity((1 - phase) * 0.46)), lineWidth: 1.2)
            }
            let grow = 0.65 + 0.35 * intro
            context.scaleBy(x: grow, y: grow)
            switch page {
            case 0:
                // The sun rises into a rotating crown of rays.
                var sun = context
                sun.translateBy(x: 0, y: 54 * (1 - intro))
                sun.rotate(by: .degrees(t * 12))
                for i in 0..<16 {
                    let length = i.isMultiple(of: 2) ? 22.0 : 11.0
                    let rect = CGRect(x: -2.5, y: 46, width: 5, height: length)
                    sun.fill(Path(roundedRect: rect, cornerRadius: 2.5), with: .color(gold))
                    sun.rotate(by: .degrees(22.5))
                }
                sun.fill(Path(ellipseIn: CGRect(x: -37, y: -37, width: 74, height: 74)),
                         with: .linearGradient(Gradient(colors: [.white, gold]), startPoint: .zero, endPoint: CGPoint(x: 0, y: 37)))
            case 1:
                var moon = context
                moon.rotate(by: .degrees(-24 * intro + 6 * sin(t * .pi)))
                var crescent = Path()
                crescent.move(to: CGPoint(x: 8, y: -52))
                crescent.addCurve(to: CGPoint(x: 51, y: 8), control1: CGPoint(x: -77, y: -55),
                                  control2: CGPoint(x: -46, y: 84))
                crescent.addCurve(to: CGPoint(x: 8, y: -52), control1: CGPoint(x: 6, y: 27),
                                  control2: CGPoint(x: -17, y: -20))
                moon.fill(crescent, with: .color(ice))
                for i in 0..<16 {
                    let x = Double(i * 47 % 252) - 126
                    let y = Double(i * 89 % 144) - 72
                    guard abs(x) + abs(y) > 64 else { continue }
                    let s = 4.5 + 3.5 * sin(t * .pi + Double(i))
                    var star = Path()
                    star.move(to: CGPoint(x: x, y: y - s))
                    star.addLine(to: CGPoint(x: x, y: y + s))
                    star.move(to: CGPoint(x: x - s * 0.7, y: y))
                    star.addLine(to: CGPoint(x: x + s * 0.7, y: y))
                    context.stroke(star, with: .color(.white), lineWidth: 2)
                }
            case 2:
                var clock = context
                clock.rotate(by: .degrees(sin(t * 28) * 17 * exp(-1.15 * t)))
                for side in [-1.0, 1.0] {
                    var bell = clock
                    bell.rotate(by: .degrees(42 * side))
                    bell.fill(Path(roundedRect: CGRect(x: -19, y: -63, width: 38, height: 18), cornerRadius: 9),
                              with: .color(gold))
                    bell.fill(Path(roundedRect: CGRect(x: -4, y: 39, width: 8, height: 20), cornerRadius: 4),
                              with: .color(.white))
                }
                let face = Path(ellipseIn: CGRect(x: -41, y: -41, width: 82, height: 82))
                clock.fill(face, with: .color(ink))
                clock.stroke(face, with: .color(.white), lineWidth: 6)
                for angle in [125.0, 360 * intro] {
                    var hand = clock
                    hand.rotate(by: .degrees(angle))
                    let length = angle == 125 ? 20.0 : 30.0
                    hand.fill(Path(roundedRect: CGRect(x: -3, y: -length, width: 6, height: length + 4),
                                   cornerRadius: 3), with: .color(gold))
                }
            case 3:
                for i in -19...19 {
                    let u = Double(i)
                    let pulse = 0.52 + 0.27 * sin(t * 2 * .pi + u * 0.68) + 0.20 * cos(t * .pi - u)
                    let height = 5 + 134 * pulse * (1 - abs(u / 21))
                    let rect = CGRect(x: u * 7 - 2.4, y: -height / 2, width: 4.8, height: height)
                    context.fill(Path(roundedRect: rect, cornerRadius: 2.4),
                                 with: .color(i.isMultiple(of: 3) ? .white : ice))
                }
            default:
                let colors: [Color] = [gold, ice, .white, .pink, .mint]
                for i in 0..<48 {
                    let a = Double(i) * 2.4
                    let f = min(1, max(0, (t - 0.09 * Double(i % 5)) / 2.6))
                    let distance = (1 - pow(1 - f, 3)) * Double(72 + (i * 19) % 83)
                    var piece = context
                    piece.translateBy(x: cos(a) * distance, y: sin(a) * distance * 0.6 + 74 * f * f)
                    piece.rotate(by: .radians(6 * f + a))
                    piece.opacity = 1 - f
                    piece.fill(Path(roundedRect: CGRect(x: -2, y: -5, width: 4, height: 10), cornerRadius: 2),
                               with: .color(colors[i % colors.count]))
                }
                var medal = context
                medal.rotate(by: .degrees(-72 * (1 - intro)))
                var star = Path()
                for i in 0..<10 {
                    let a = Double(i) * .pi / 5 - .pi / 2
                    let radius = i.isMultiple(of: 2) ? 54.0 : 29.0
                    let pt = CGPoint(x: radius * cos(a), y: radius * sin(a))
                    if i == 0 { star.move(to: pt) } else { star.addLine(to: pt) }
                }
                star.closeSubpath()
                medal.fill(star, with: .color(gold))
                medal.stroke(star, with: .color(.white), style: StrokeStyle(lineWidth: 4, lineJoin: .round))
            }
        }
    }
}
