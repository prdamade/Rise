import SwiftUI

/// Continuously blend the sky and terrain between local clock times. The same
/// calculation drives the gallery previews and the once-per-minute live view.
struct Daylight {
    let hour: Double
    let night: Double
    let sky, haze, horizon, far, mid, near, ink, snow, water: Color

    static func hour(at date: Date, calendar: Calendar = .autoupdatingCurrent) -> Double {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60
    }

    init(hour: Double) {
        self.hour = hour
        let midnight = [0x070E30, 0x1C3569, 0x5982A5, 0x364F76, 0x21395E, 0x112647, 0x06142F, 0xB6D9EE, 0x214A68]
        let dawn = [0x52498C, 0xE08A9C, 0xFFDA92, 0xC87F8E, 0x875897, 0x493C73, 0x221E48, 0xFFDFB2, 0x9077A0]
        let noon = [0x216CCA, 0x7ACDEF, 0xFFF6D9, 0x81ADB9, 0x467F9F, 0x205976, 0x0B324A, 0xFFFDF3, 0x3BBBCD]
        let dusk = [0x46296D, 0xDA566F, 0xFFB958, 0xD47564, 0x8F4361, 0x502C55, 0x211F45, 0xFFD59B, 0xB45E74]
        let blue = [0x101441, 0x46438D, 0xF88B82, 0x715789, 0x483771, 0x292957, 0x10183C, 0xDCC4F2, 0x484B8C]
        let stops: [(Double, Double, [Int])] = [
            (0, 1, midnight), (4.5, 1, midnight), (5.5, 0.55, blue),
            (6.5, 0.06, dawn), (10, 0, noon), (15, 0, noon), (17.5, 0, dawn),
            (18.5, 0.15, dusk), (19.75, 0.75, blue), (21, 1, midnight), (24, 1, midnight)
        ]
        let i = stops.firstIndex { $0.0 > hour } ?? stops.count - 1
        let a = stops[max(0, i - 1)], b = stops[i]
        let u = max(0, min(1, (hour - a.0) / max(0.001, b.0 - a.0)))
        let blend = u * u * (3 - 2 * u)
        night = a.1 + (b.1 - a.1) * blend
        func tone(_ index: Int) -> Color {
            func channel(_ shift: Int) -> Double {
                let x = Double((a.2[index] >> shift) & 255)
                let y = Double((b.2[index] >> shift) & 255)
                return (x + (y - x) * blend) / 255
            }
            return Color(red: channel(16), green: channel(8), blue: channel(0))
        }
        sky = tone(0); haze = tone(1); horizon = tone(2)
        far = tone(3); mid = tone(4); near = tone(5)
        ink = tone(6); snow = tone(7); water = tone(8)
    }
}

struct DaylightArt: View {
    let lighthouse: Bool
    let hour: Double

    var body: some View {
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }
            let drawing = Vista(context: context, w: size.width, h: size.height, light: Daylight(hour: hour))
            drawing.sky()
            if lighthouse { drawing.headland() } else { drawing.alps() }
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

private struct Vista {
    let context: GraphicsContext
    let w, h: CGFloat
    let light: Daylight

    // Unit coordinates keep the horizon and landmarks aligned across aspect ratios.
    private func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: w * x, y: h * y) }

    private func polygon(_ vertices: [(CGFloat, CGFloat)], _ color: Color) {
        var path = Path()
        for (i, v) in vertices.enumerated() {
            if i == 0 { path.move(to: point(v.0, v.1)) }
            else { path.addLine(to: point(v.0, v.1)) }
        }
        path.closeSubpath()
        context.fill(path, with: .color(color))
    }

    private func band(_ start: CGFloat, _ end: CGFloat, _ colors: [Color]) {
        let area = CGRect(x: 0, y: start * h, width: w, height: (end - start) * h)
        context.fill(Path(area), with: .linearGradient(Gradient(colors: colors),
                                                     startPoint: point(0, start), endPoint: point(0, end)))
    }

    private func line(_ x: CGFloat, _ y: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ color: Color, _ width: CGFloat) {
        var path = Path()
        path.move(to: point(x, y))
        path.addLine(to: point(x2, y2))
        context.stroke(path, with: .color(color), lineWidth: width * min(w, h))
    }

    private func glow(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: Color) {
        let center = point(x, y)
        let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
        context.fill(Path(ellipseIn: rect), with: .radialGradient(Gradient(colors: [color, color.opacity(0)]),
                                                               center: center, startRadius: 0, endRadius: r))
    }

    private func disc(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: Color) {
        let p = point(x, y)
        let rect = CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)
        context.fill(Path(ellipseIn: rect), with: .color(color))
    }

    // Stable positions for texture, trees, glints and stars.
    private func scatter(_ i: Int) -> CGFloat {
        let value = sin(Double(i) * 12.9898 + 17.41) * 43758.5453
        return CGFloat(value - floor(value))
    }

    private var sunX: CGFloat { 0.17 + 0.66 * CGFloat((light.hour - 5.5) / 14) }
    private var moonPhase: CGFloat { CGFloat((light.hour < 12 ? light.hour + 24 : light.hour) - 18) / 12 }
    private var moonX: CGFloat { 0.13 + 0.68 * moonPhase }

    func sky() {
        let c = light
        let scale = min(w, h)
        band(0, 0.61, [c.sky, c.haze, c.horizon])
        if c.night > 0 {
            for i in 0..<110 {
                let x = scatter(i), y = scatter(i + 130) * 0.47
                let r = scale * (0.0009 + 0.002 * scatter(i + 270))
                disc(x, y, r, .white.opacity(c.night * (i % 3 == 0 ? 0.94 : 0.52)))
                if i % 13 == 0 { glow(x, y, r * 7, .white.opacity(0.5 * c.night)) }
            }
            let y = 0.51 - 0.335 * sin(moonPhase * .pi)
            glow(moonX, y, 0.23 * scale, .white.opacity(0.35 * c.night))
            disc(moonX, y, scale * 0.064, c.snow.opacity(c.night))
        }
        if c.hour > 5 && c.hour < 20 {
            let arc = CGFloat((c.hour - 5.5) / 14)
            let y = 0.53 - 0.357 * sin(.pi * arc)
            let gold = Color(red: 1, green: 0.96, blue: 0.76)
            glow(sunX, y, scale * 0.48, gold.opacity(0.75 * (1 - c.night)))
            disc(sunX, y, scale * 0.086, gold.opacity(1 - c.night))
        }
        for i in 0..<16 {
            let x = scatter(i + 77), y = 0.14 + 0.28 * scatter(i + 21)
            let width = 0.08 + scatter(i + 34) * 0.22
            polygon([(x-width,y), (x-width*0.2,y-0.008), (x,y-0.014), (x+width*0.4,y-0.004),
                     (x+width,y), (x+width*0.1,y+0.003)], c.snow.opacity(0.09 + 0.18 * (1 - c.night)))
        }
    }

    private func water(_ level: CGFloat) {
        let c = light
        band(level, 1, [c.water, c.near, c.ink])
        let x = c.night > 0.5 ? moonX : sunX
        for i in 0..<230 {
            let u = scatter(i + 63)
            let y = level + (1 - level) * u * u
            let width = (0.006 + 0.076 * scatter(i + 32)) * (0.5 + u)
            let start = scatter(i + 8)
            line(start, y, start + width, y, i % 2 == 0 ? c.snow.opacity(0.25) : c.ink.opacity(0.16), 0.0025)
            if i < 80 {
                let offset = (scatter(i + 289) - 0.5) * (0.12 + u * 0.33)
                line(x + offset - width, y, x + offset + width, y, c.snow.opacity(0.55 * (1 - u)), 0.004)
            }
        }
    }

    private func pine(_ x: CGFloat, _ y: CGFloat, _ height: CGFloat, _ color: Color) {
        let b = height * h / w * 0.175
        line(x, y, x, y - height * 0.9, color, 0.004)
        for i in 0..<4 {
            let k = CGFloat(i)
            let top = y - height * (1 - k * 0.17)
            let r = b * (0.45 + 0.2 * k)
            polygon([(x,top),(x-r,top+height*0.37),(x,top+height*0.3),(x+r,top+height*0.37)], color)
        }
    }

    func alps() {
        let c = light
        polygon([(0,0.42),(0.18,0.35),(0.42,0.45),(0.78,0.29),(1,0.44),(1,0.69),(0,0.69)], c.far)
        func peak(_ x: CGFloat, _ y: CGFloat, _ base: CGFloat, _ r: CGFloat, _ color: Color) {
            let d = base - y
            polygon([(x-r,base),(x-r*0.54,y+d*0.42),(x-r*0.4,y+d*0.39),(x,y),
                     (x+r*0.36,y+d*0.35),(x+r*0.49,y+d*0.34),(x+r,base)], color)
            polygon([(x,y),(x+r*0.36,y+d*0.35),(x+r*0.49,y+d*0.34),(x+r,base),
                     (x+r*0.21,base),(x+r*0.12,y+d*0.42)], c.ink.opacity(0.44))
            polygon([(x-r*0.52,y+d*0.41),(x-r*0.4,y+d*0.39),(x,y),(x+r*0.36,y+d*0.35),
                     (x+r*0.12,y+d*0.23),(x+r*0.19,y+d*0.48),(x-r*0.03,y+d*0.23),
                     (x-r*0.24,y+d*0.51),(x-r*0.19,y+d*0.32)], c.snow.opacity(0.92))
            polygon([(x,y),(x+r*0.36,y+d*0.35),(x+r*0.12,y+d*0.23),(x+r*0.19,y+d*0.48)],
                    c.sky.opacity(0.4))
        }
        peak(0.18, 0.29, 0.64, 0.49, c.mid)
        peak(0.68, 0.225, 0.67, 0.54, c.mid)
        peak(1.02, 0.36, 0.68, 0.48, c.near)
        polygon([(0,0.47),(0.22,0.53),(0.36,0.59),(0.65,0.54),(1,0.47),(1,0.68),(0,0.68)], c.near)
        water(0.62)
        polygon([(0.14,0.62),(0.68,0.93),(1,0.72),(1,0.62)],c.near.opacity(0.27))
        for side in 0...1 {
            let start = CGFloat(side)
            let tip: CGFloat = side == 0 ? 0.48 : 0.62
            let bottom: CGFloat = side == 0 ? 0.72 : 0.66
            polygon([(start,bottom-0.19),(tip,bottom),(start,bottom+0.024)],c.ink)
            for i in 0..<46 {
                let u = CGFloat(i) / 46
                let x = start + u * (tip - start)
                let y = bottom - 0.19 * (1 - u) + 0.006
                pine(x, y, (0.026 + scatter(i + side * 20) * 0.087) * (1 - u), c.ink)
            }
        }
        polygon([(0,0.87),(0.23,0.92),(0.54,0.94),(0.9,0.83),(1,0.8),(1,1),(0,1)],c.ink)
        for i in 0..<38 {
            let x = scatter(i)
            pine(x, 0.98 - 0.12 * x, (0.045 + scatter(i + 92) * 0.22) * abs(x - 0.43) * 2, c.ink)
        }
    }

    func headland() {
        let c = light
        polygon([(0,0.5),(0.11,0.48),(0.2,0.52),(0.31,0.54),(0.41,0.57),(0,0.59)],c.far)
        polygon([(1,0.49),(0.72,0.53),(0.63,0.57),(1,0.59)],c.mid)
        water(0.568)
        let lamp = Color(red: 1, green: 0.9, blue: 0.53)
        let red = Color(red: 0.84, green: 0.24, blue: 0.19)
        let x: CGFloat = 0.735
        let r = min(0.088, 0.048 * h / w)
        let top: CGFloat = 0.299
        if c.night > 0 {
            var cone = Path()
            cone.move(to: point(x, top))
            cone.addLine(to: point(0, top - 0.13))
            cone.addLine(to: point(0, top + 0.055))
            cone.closeSubpath()
            context.fill(cone, with: .linearGradient(Gradient(colors: [lamp.opacity(0.82*c.night), lamp.opacity(0)]),
                                                   startPoint: point(x,top), endPoint: point(0,top)))
        }
        // Keeper's cottage, tapered masonry tower and lantern gallery.
        polygon([(0.79,0.48),(0.97,0.48),(0.97,0.58),(0.79,0.58)],c.snow)
        polygon([(0.77,0.49),(0.81,0.442),(0.95,0.442),(0.99,0.49)],red)
        for i in 0..<3 {
            let u = 0.833 + CGFloat(i) * 0.053
            line(u,0.504,u,0.531,c.ink,0.026)
            line(u,0.504,u,0.531,lamp.opacity(c.night),0.017)
        }
        for i in 0..<5 {
            let v = CGFloat(i)
            let y = 0.33 + v * 0.046
            let a = (0.52 + 0.096 * v) * r
            let b = a + 0.096 * r
            polygon([(x-a,y),(x+a,y),(x+b,y+0.047),(x-b,y+0.047)],i % 2 == 0 ? c.snow : red)
        }
        polygon([(x+0.15*r,0.33),(x+0.52*r,0.33),(x+r,0.56),(x+0.36*r,0.56)],c.ink.opacity(0.37))
        for y: CGFloat in [0.345,0.438,0.529] { line(x,y,x,y+0.019,c.ink,0.016) }
        polygon([(x-r*0.65,0.326),(x-r*0.65,0.276),(x+r*0.65,0.276),(x+r*0.65,0.326)],c.ink)
        polygon([(x-r*0.46,0.318),(x-r*0.46,0.282),(x+r*0.46,0.282),(x+r*0.46,0.318)],lamp)
        polygon([(x-r*0.86,0.276),(x,0.24),(x+r*0.86,0.276)],red)
        line(x,0.22,x,0.245,c.ink,0.008)
        line(x-r,0.328,x+r,0.328,c.ink,0.015)
        line(x-r,0.31,x+r,0.31,c.ink,0.004)
        for i in -3...3 {
            let u = x + r * CGFloat(i) / 3
            line(u,0.31,u,0.33,c.ink,0.004)
        }
        glow(x,top,0.21 * min(w,h),lamp.opacity(0.85 * c.night))
        disc(x,top,min(w,h) * 0.018,.white.opacity(c.night))
        polygon([(0.28,0.74),(0.41,0.665),(0.44,0.605),(0.56,0.59),(0.61,0.55),
                 (0.74,0.54),(1,0.545),(1,0.78)],c.near)
        polygon([(0.28,0.74),(0.41,0.665),(0.44,0.605),(0.56,0.59),(0.49,0.69),(0.58,0.67),
                 (0.68,0.56),(0.77,0.548),(0.7,0.704),(1,0.64),(1,0.78)],c.ink)
        polygon([(0.44,0.605),(0.55,0.557),(0.68,0.539),(1,0.544),(1,0.568),(0.66,0.562)],c.mid)
        for i in 0..<22 {
            let u = CGFloat(i) / 22
            let y = 0.74 + u * 0.035
            line(0.28+u*0.72-scatter(i)*0.12, y, 0.32+u*0.72, y, c.snow.opacity(0.55), 0.005)
        }
        for i in 0..<5 {
            let u = 0.13 + CGFloat(i) * 0.065
            let y = 0.31 + scatter(i + 18) * 0.11
            line(u-0.022,y-0.006,u,y,c.ink,0.004)
            line(u,y,u+0.018,y-0.008,c.ink,0.004)
        }
        polygon([(0,0.82),(0.22,0.89),(0.29,0.882),(0.39,0.94),(0.8,0.96),(1,0.91),(1,1),(0,1)],c.ink)
        for i in 0..<40 {
            let u = scatter(i) * 0.34
            line(u,0.85+0.32*u,u-0.03*scatter(i+4),0.82+0.32*u-0.09*scatter(i+7),c.ink,0.005)
        }
    }
}
