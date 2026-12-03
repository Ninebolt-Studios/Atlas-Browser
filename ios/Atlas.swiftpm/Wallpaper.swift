import SwiftUI
import PhotosUI
import UIKit

/// The picture behind the new-tab page: a few dark gradients, or your own photo.
enum Wallpaper: String, CaseIterable, Identifiable {
    case black, dusk, ember, ocean, forest, aurora, photo

    var id: String { rawValue }
    static var presets: [Wallpaper] { allCases.filter { $0 != .photo } }

    static var photoURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("wallpaper.jpg")
    }

    @ViewBuilder var fill: some View {
        switch self {
        case .black, .photo:
            Color.black
        case .dusk:
            LinearGradient(stops: [.init(color: Color(hex: 0x2A2350), location: 0), .init(color: Color(hex: 0x0D0B1C), location: 0.55), .init(color: .black, location: 1)],
                           startPoint: .topLeading, endPoint: .bottom)
        case .ember:
            RadialGradient(stops: [.init(color: Color(hex: 0x5A2410), location: 0), .init(color: Color(hex: 0x1A0A05), location: 0.45), .init(color: .black, location: 0.8)],
                           center: UnitPoint(x: 0.2, y: 0), startRadius: 0, endRadius: 700)
        case .ocean:
            LinearGradient(stops: [.init(color: Color(hex: 0x0E3550), location: 0), .init(color: Color(hex: 0x06131D), location: 0.55), .init(color: .black, location: 1)],
                           startPoint: .top, endPoint: .bottom)
        case .forest:
            LinearGradient(stops: [.init(color: Color(hex: 0x163D27), location: 0), .init(color: Color(hex: 0x08140D), location: 0.55), .init(color: .black, location: 1)],
                           startPoint: .top, endPoint: .bottom)
        case .aurora:
            LinearGradient(stops: [.init(color: Color(hex: 0x103B3A), location: 0), .init(color: Color(hex: 0x1F1946), location: 0.45), .init(color: .black, location: 1)],
                           startPoint: .topLeading, endPoint: .bottom)
        }
    }

    /// Shrinks a picked photo and saves it as the wallpaper.
    static func savePhoto(_ data: Data) -> Bool {
        guard let image = UIImage(data: data) else { return false }
        let longest = max(image.size.width, image.size.height)
        let scale = min(1, 2000 / max(longest, 1))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let jpeg = small.jpegData(compressionQuality: 0.85) else { return false }
        do { try jpeg.write(to: photoURL, options: .atomic); PhotoCache.shared.clear(); return true } catch { return false }
    }
}

/// Keeps the decoded photo around so the home page doesn't re-read it from disk.
final class PhotoCache {
    static let shared = PhotoCache()
    private var image: UIImage?
    private var loaded = false
    func get() -> UIImage? {
        if !loaded { image = UIImage(contentsOfFile: Wallpaper.photoURL.path); loaded = true }
        return image
    }
    func clear() { image = nil; loaded = false }
}

struct WallpaperBackground: View {
    var isPrivate = false
    @AppStorage("wallpaper") private var wallpaper = Wallpaper.black.rawValue
    @AppStorage("wallpaperVersion") private var version = 0

    var body: some View {
        let wp = Wallpaper(rawValue: wallpaper) ?? .black
        ZStack {
            if isPrivate {
                Color.black
            } else if wp == .photo, let image = PhotoCache.shared.get() {
                Color.black
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .overlay(Color.black.opacity(0.35))
                    .id(version)
            } else {
                wp.fill
            }
        }
        .ignoresSafeArea()
    }
}

/// The wallpaper picker shown in Settings.
struct WallpaperPicker: View {
    @AppStorage("wallpaper") private var wallpaper = Wallpaper.black.rawValue
    @AppStorage("wallpaperVersion") private var version = 0
    @State private var item: PhotosPickerItem?

    var body: some View {
        // Two rows in Settings: the swatches, then the photo picker (separate so taps don't overlap).
        Group {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Wallpaper.presets) { wp in
                        Button { wallpaper = wp.rawValue } label: {
                            wp.fill
                                .frame(width: 46, height: 46)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(wallpaper == wp.rawValue ? Color.white : Color.white.opacity(0.12), lineWidth: wallpaper == wp.rawValue ? 2 : 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(wp.rawValue.capitalized)
                    }
                }
                .padding(.vertical, 2)
            }
            PhotosPicker(selection: $item, matching: .images) {
                Label(wallpaper == Wallpaper.photo.rawValue ? "Change Your Photo" : "Use Your Own Photo", systemImage: "photo")
            }
        }
        .onChange(of: item) { _, newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self), Wallpaper.savePhoto(data) {
                    await MainActor.run {
                        wallpaper = Wallpaper.photo.rawValue
                        version += 1
                    }
                }
                await MainActor.run { item = nil }
            }
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
