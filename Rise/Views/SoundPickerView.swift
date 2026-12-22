import SwiftUI
import UniformTypeIdentifiers

struct SoundPickerView: View {
    @Binding var selection: String
    @EnvironmentObject private var audio: AlarmAudio
    @State private var favorites = AppSettings.favoriteSounds
    @State private var importing = false
    @State private var customs = SoundLibrary.custom
    @State private var message: String?

    var body: some View {
        List {
            if !favorites.isEmpty {
                Section("Favorites") {
                    ForEach(SoundLibrary.all.filter { favorites.contains($0.id) }) { row($0) }
                }
            }
            ForEach(SoundCategory.allCases.filter { $0 != .custom }) { cat in
                Section {
                    ForEach(SoundLibrary.builtIn.filter { $0.category == cat }) { row($0) }
                } header: {
                    Label(cat.rawValue, systemImage: cat.icon)
                }
            }
            Section {
                ForEach(customs) { row($0) }
                    .onDelete { idx in
                        for i in idx { SoundLibrary.deleteCustom(customs[i].id) }
                        customs = SoundLibrary.custom
                        if !SoundLibrary.all.contains(where: { $0.id == selection }) { selection = "classic" }
                    }
                Button { importing = true } label: { Label("Import a sound…", systemImage: "square.and.arrow.down") }
            } header: {
                Label(SoundCategory.custom.rawValue, systemImage: SoundCategory.custom.icon)
            } footer: {
                Text(message ?? "Start with low volume. Only import audio you have permission to use. For the lock-screen alarm, iOS plays .wav, .caf or .aiff files up to 30 seconds. Longer sounds play in full inside Wake.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(SkyBackground())
        .navigationTitle("Sound")
        .onDisappear { audio.stopPreview() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio]) { result in
            switch result {
            case .success(let url):
                do {
                    let id = try SoundLibrary.importSound(from: url)
                    customs = SoundLibrary.custom
                    selection = id
                    let dur = SoundLibrary.duration(of: id)
                    let ext = url.pathExtension.lowercased()
                    if dur > 30 || !["wav", "caf", "aif", "aiff"].contains(ext) {
                        message = "Imported. Note: the system alarm will use a default sound for this file (too long or unsupported format); it plays fully in the app."
                    } else {
                        message = "Imported \(url.lastPathComponent)."
                    }
                } catch {
                    message = "Import failed: \(error.localizedDescription)"
                }
            case .failure(let e):
                message = "Import failed: \(e.localizedDescription)"
            }
        }
    }

    private func row(_ s: AlarmSound) -> some View {
        HStack(spacing: 12) {
            Button {
                audio.preview(s.id)
            } label: {
                Image(systemName: audio.previewingID == s.id ? "stop.circle.fill" : "play.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(audio.previewingID == s.id ? "Stop preview" : "Preview \(s.name)")

            Text(s.name)
            Spacer()
            Button {
                Haptics.selection()
                if favorites.contains(s.id) { favorites.remove(s.id) } else { favorites.insert(s.id) }
                AppSettings.favoriteSounds = favorites
            } label: {
                Image(systemName: favorites.contains(s.id) ? "star.fill" : "star")
                    .foregroundStyle(favorites.contains(s.id) ? Color.yellow : Color.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(favorites.contains(s.id) ? "Remove favorite" : "Add favorite")
            if selection == s.id {
                Image(systemName: "checkmark").foregroundStyle(Color.accentColor).fontWeight(.semibold)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            Haptics.selection()
            selection = s.id
            audio.preview(s.id)
        }
    }
}
