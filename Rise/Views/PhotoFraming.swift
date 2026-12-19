import Foundation

struct PhotoFraming: Codable {
    var x = 0.5
    var y = 0.5
    var zoom = 1.0

    func overflow(image: CGSize, in size: CGSize) -> CGSize {
        let scale = max(size.width / image.width, size.height / image.height) * zoom
        return CGSize(width: max(0, image.width * scale - size.width),
                      height: max(0, image.height * scale - size.height))
    }

    func moved(by delta: CGSize, overflow: CGSize) -> Self {
        var result = self
        if overflow.width > 0 { result.x = min(1, max(0, x - delta.width / overflow.width)) }
        if overflow.height > 0 { result.y = min(1, max(0, y - delta.height / overflow.height)) }
        return result
    }
}
