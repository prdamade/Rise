import SwiftUI
import PhotosUI
import ImageIO

struct WallpaperImage: View {
    let image: UIImage
    let framing: PhotoFraming

    var body: some View {
        GeometryReader { geo in
            let extra = framing.overflow(image: image.size, in: geo.size)
            Image(uiImage: image).resizable()
                .frame(width: geo.size.width + extra.width, height: geo.size.height + extra.height)
                .offset(x: -extra.width * framing.x, y: -extra.height * framing.y)
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

@MainActor
final class WallpaperStore: ObservableObject {
    static let shared = WallpaperStore()

    struct Photo: Identifiable {
        let id = UUID()
        let image: UIImage
        let jpeg: Data
        let framing: PhotoFraming
    }

    private struct File: Codable {
        let jpeg: Data
        let framing: PhotoFraming
    }

    @Published private(set) var photo: Photo?
    private let fileURL = URL.applicationSupportDirectory.appending(path: "RiseWallpaper.data")

    private init() {
        if let data = try? Data(contentsOf: fileURL),
           let file = try? PropertyListDecoder().decode(File.self, from: data),
           let image = UIImage(data: file.jpeg) {
            photo = Photo(image: image, jpeg: file.jpeg, framing: file.framing)
        } else if !FileManager.default.fileExists(atPath: fileURL.path),
                  UserDefaults.standard.string(forKey: Keys.background) == Landscape.photo.rawValue {
            UserDefaults.standard.set(Landscape.automatic.rawValue, forKey: Keys.background)
        }
    }

    // Downsample before decoding a full-resolution image. Re-encoding the pixels
    // avoids keeping the original file, location tags or a Photos library identifier.
    nonisolated static func prepare(_ data: Data) async throws -> Data {
        try await Task.detached(priority: .userInitiated) {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 2400
            ]
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
                  let jpeg = UIImage(cgImage: cg).jpegData(compressionQuality: 0.91)
            else { throw CocoaError(.fileReadCorruptFile) }
            return jpeg
        }.value
    }

    func save(_ source: Photo, framing: PhotoFraming) throws {
        let file = File(jpeg: source.jpeg, framing: framing)
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try PropertyListEncoder().encode(file).write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var url = fileURL
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        photo = Photo(image: source.image, jpeg: source.jpeg, framing: framing)
        UserDefaults.standard.set(Landscape.photo.rawValue, forKey: Keys.background)
    }

    func remove() throws {
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try FileManager.default.removeItem(at: fileURL)
        }
        photo = nil
        if UserDefaults.standard.string(forKey: Keys.background) == Landscape.photo.rawValue {
            UserDefaults.standard.set(Landscape.automatic.rawValue, forKey: Keys.background)
        }
    }
}

struct PhotoWallpaperPicker: View {
    @ObservedObject private var store = WallpaperStore.shared
    @AppStorage(Keys.background) private var scene = Landscape.automatic
    @State private var selection: PhotosPickerItem?
    @State private var draft: WallpaperStore.Photo?
    @State private var loading = false
    @State private var removing = false
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let photo = store.photo {
                HStack(spacing: 14) {
                    WallpaperImage(image: photo.image, framing: photo.framing)
                        .frame(width: 52, height: 78).clipShape(RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 8) {
                        Button { scene = .photo } label: {
                            Label(scene == .photo ? "Using my photo" : "Use my photo",
                                  systemImage: scene == .photo ? "checkmark.circle.fill" : "photo")
                        }
                        Button("Adjust framing") { draft = photo }.font(.subheadline)
                    }
                    Spacer()
                    Button(role: .destructive) { removing = true } label: {
                        Image(systemName: "trash").frame(width: 44, height: 44)
                    }.accessibilityLabel("Remove photo from Wake")
                }
            }
            PhotosPicker(selection: $selection, matching: .images) {
                HStack {
                    if loading { ProgressView() }
                    Label(store.photo == nil ? "Choose from Photos" : "Choose another photo",
                          systemImage: "photo.on.rectangle.angled")
                }.frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.borderedProminent)
            .disabled(loading)
            Text("Wake keeps one copy on this device. Your photo stays out of shared recaps and JSON backups.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .task(id: selection) {
            guard let item = selection else { return }
            loading = true
            defer { loading = false; selection = nil }
            do {
                guard let original = try await item.loadTransferable(type: Data.self) else {
                    throw CocoaError(.fileReadUnknown)
                }
                let data = try await WallpaperStore.prepare(original)
                try Task.checkCancellation()
                guard let image = UIImage(data: data) else { throw CocoaError(.fileReadCorruptFile) }
                draft = .init(image: image, jpeg: data, framing: PhotoFraming())
            } catch { if !Task.isCancelled { failed = true } }
        }
        .sheet(item: $draft) { photo in
            FramingEditor(photo: photo, framing: photo.framing)
        }
        .confirmationDialog("Remove the wallpaper from Wake? Your original stays in Photos.",
                            isPresented: $removing, titleVisibility: .visible) {
            Button("Remove wallpaper", role: .destructive) {
                do { try store.remove() } catch { failed = true }
            }
        }
        .alert("Couldn’t update the wallpaper", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: { Text("Try again or choose another photo.") }
    }
}

private struct FramingEditor: View {
    let photo: WallpaperStore.Photo
    @State var framing: PhotoFraming
    @GestureState private var drag = CGSize.zero
    @Environment(\.dismiss) private var dismiss
    @State private var failed = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                GeometryReader { geo in
                    let extra = framing.overflow(image: photo.image.size, in: geo.size)
                    WallpaperImage(image: photo.image, framing: framing.moved(by: drag, overflow: extra))
                        .clipShape(RoundedRectangle(cornerRadius: 24))
                        .contentShape(Rectangle())
                        .gesture(DragGesture()
                            .updating($drag) { value, state, _ in state = value.translation }
                            .onEnded { framing = framing.moved(by: $0.translation, overflow: extra) })
                }
                .aspectRatio(0.49, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                Text("Drag to position your photo").font(.subheadline)
                HStack {
                    Image(systemName: "minus.magnifyingglass")
                    Slider(value: $framing.zoom, in: 1...3).accessibilityLabel("Zoom")
                    Image(systemName: "plus.magnifyingglass")
                    Button("Reset") { framing = PhotoFraming() }
                }
            }
            .padding()
            .navigationTitle("Position photo").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Use Photo") {
                        do {
                            try WallpaperStore.shared.save(photo, framing: framing)
                            dismiss()
                        } catch { failed = true }
                    }
                }
            }
            .alert("Couldn’t save the photo", isPresented: $failed) {
                Button("OK", role: .cancel) {}
            } message: { Text("Check the available storage on your iPhone.") }
        }
    }
}
