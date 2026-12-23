import SwiftUI
import ImageIO
import UniformTypeIdentifiers

@main
struct RenderChecks {
    @MainActor static func render<V: View>(_ view: V, scale: CGFloat = 1) -> CGImage {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        guard let image = renderer.cgImage else { fatalError("No artwork rendered") }
        return image
    }

    @MainActor static func main() throws {
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let testDate = Date(timeIntervalSince1970: 6 * 3600 + 1800)
        var clock = Calendar(identifier: .gregorian)
        clock.timeZone = TimeZone(secondsFromGMT: 0)!
        precondition(Daylight.hour(at: testDate, calendar: clock) == 6.5)
        clock.timeZone = TimeZone(secondsFromGMT: -8 * 3600)!
        precondition(Daylight.hour(at: testDate, calendar: clock) == 22.5)
        precondition(Daylight(hour: 0).night == 1 && Daylight(hour: 12).night == 0)
        for minute in 0..<1440 {
            precondition((0...1).contains(Daylight(hour: Double(minute) / 60).night))
        }
        let viewport = CGSize(width: 390, height: 844)
        let frame = PhotoFraming()
        let excess = frame.overflow(image: CGSize(width: 1200, height: 600), in: viewport)
        precondition(excess.width == 1298 && excess.height == 0)
        let left = frame.moved(by: CGSize(width: -3000, height: 50), overflow: excess)
        precondition(left.x == 1 && left.y == 0.5)
        let data = try PropertyListEncoder().encode(left)
        let saved = try PropertyListDecoder().decode(PhotoFraming.self, from: data)
        precondition(saved.x == 1 && saved.y == 0.5 && saved.zoom == 1)

        let gallery = VStack(spacing: 12) {
            ForEach([true, false], id: \.self) { lighthouse in
                HStack(spacing: 12) {
                    ForEach([6.5, 12, 18.5, 23], id: \.self) { hour in
                        DaylightArt(lighthouse: lighthouse, hour: hour)
                            .frame(width: 195, height: 422)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                    }
                }
            }
        }
        .padding(14)
        .background(Color(red: 0.05, green: 0.065, blue: 0.12))
        let sheet = render(gallery, scale: 2)
        let png = output.appendingPathComponent("Wallpapers.png")
        let still = CGImageDestinationCreateWithURL(png as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(still, sheet, nil)
        precondition(CGImageDestinationFinalize(still))

        let parts = VStack(spacing: 24) {
            Button("Start sleeping") {}.buttonStyle(FilledButtonStyle(fill: Color(hex: 0xB54F00)))
            HoldToStopButton {}
            HStack(spacing: 24) {
                CountdownRing(remaining: 64, total: 100, tint: .white)
                ScoreRing(score: 86, tint: .white)
                ScoreRing(score: nil, tint: .white)
            }
            MoodPicker(selection: .constant(4))
        }
        .foregroundStyle(.white)
        .padding(24)
        .frame(width: 460)
        .background(LinearGradient(colors: [Color(hex: 0xB54F00), .black], startPoint: .top, endPoint: .bottom))
        let kit = CGImageDestinationCreateWithURL(output.appendingPathComponent("Components.png") as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(kit, render(parts, scale: 2), nil)
        precondition(CGImageDestinationFinalize(kit))

        let gif = output.appendingPathComponent("Wrapped.gif")
        let images = CGImageDestinationCreateWithURL(gif as CFURL, UTType.gif.identifier as CFString, 120, nil)!
        let loop = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]]
        CGImageDestinationSetProperties(images, loop as CFDictionary)
        let delay = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.10]]
        let colors: [Color] = [.purple, .teal, .orange, .blue, .pink]
        for page in 0..<5 {
            for step in 0..<24 {
                autoreleasepool {
                    let art = StoryArtwork(page: page, elapsed: Double(step) / 10)
                        .frame(width: 360, height: 210)
                        .background(LinearGradient(colors: [colors[page].opacity(0.52), .clear],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing))
                        .background(Color(red: 0.075, green: 0.072, blue: 0.18))
                    CGImageDestinationAddImage(images, render(art), delay as CFDictionary)
                }
            }
        }
        precondition(CGImageDestinationFinalize(images))
        print("Local clock, photo framing and Wrapped rendering passed")
    }
}
