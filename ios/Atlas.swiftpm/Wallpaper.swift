import SwiftUI
import PhotosUI
import UIKit

/// The picture behind the new-tab page: a few dark gradients, or your own photo.
enum Wallpaper: String, CaseIterable, Identifiable {
    case wick, flame, live, aurora, dusk, ember, ocean, forest, sunset, rose, mint, midnight, black, photo

    var id: String { rawValue }
    static var presets: [Wallpaper] { allCases.filter { $0 != .photo } }
    /// Dark wallpapers get white text on the new-tab page.
    var isDark: Bool { self == .wick || self == .flame || self == .black || self == .midnight || self == .photo }

    static var photoURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("wallpaper.jpg")
    }

    /// Soft shapes (sky, sunlight, leaves) that show through Atlas's frosted glass.
    @ViewBuilder var fill: some View {
        switch self {
        case .wick, .flame:
            Self.scene(0x0A0807, [(0x6A3510, 0.5, 0.1, 0.6), (0x3A1D0C, 0.88, 0.65, 0.5), (0x2A160B, 0.15, 0.95, 0.6)])
        case .black:
            Self.scene(0x1F2227, [(0x6B7280, 0.2, 0.15, 0.55), (0x4B5563, 0.85, 0.6, 0.5), (0x374151, 0.3, 0.95, 0.6)])
        case .dusk:
            Self.scene(0xD9D2EA, [(0xFFD6A5, 0.78, 0.14, 0.45), (0xB8A9E0, 0.18, 0.3, 0.55), (0xE6A8C8, 0.85, 0.7, 0.5), (0x7D6BB3, 0.25, 1.0, 0.6)])
        case .ember:
            Self.scene(0xEFD9C3, [(0xFFF1C9, 0.8, 0.12, 0.45), (0xF2B880, 0.15, 0.35, 0.55), (0xE08E6D, 0.88, 0.72, 0.5), (0xB5714F, 0.3, 1.0, 0.6)])
        case .ocean:
            Self.scene(0xCFE2F1, [(0xFFFFFF, 0.75, 0.1, 0.45), (0x8FC3EA, 0.15, 0.25, 0.55), (0x5F9FD6, 0.9, 0.65, 0.5), (0x3F7FB8, 0.3, 1.0, 0.6)])
        case .forest:
            Self.scene(0xD7E6D3, [(0xFFFBE6, 0.78, 0.1, 0.45), (0x7FB07A, 0.12, 0.4, 0.55), (0x5E9A6B, 0.9, 0.62, 0.5), (0x3F7A4F, 0.35, 1.0, 0.6)])
        case .sunset:
            Self.scene(0xF6D7C3, [(0xFFE9A8, 0.8, 0.1, 0.45), (0xF59E8B, 0.15, 0.3, 0.55), (0xE2779A, 0.9, 0.65, 0.5), (0x8E6BBF, 0.3, 1.0, 0.6)])
        case .rose:
            Self.scene(0xF3DCE3, [(0xFFF4F6, 0.78, 0.1, 0.45), (0xF2B5C6, 0.12, 0.32, 0.55), (0xD98BA5, 0.9, 0.65, 0.5), (0xB76E8C, 0.3, 1.0, 0.6)])
        case .mint:
            Self.scene(0xD9EFE8, [(0xF7FFF9, 0.78, 0.1, 0.45), (0x9ED9C3, 0.12, 0.35, 0.55), (0x6CC2A8, 0.9, 0.62, 0.5), (0x3E9C86, 0.32, 1.0, 0.6)])
        case .midnight:
            Self.scene(0x12172B, [(0x3B4A8C, 0.2, 0.15, 0.55), (0x5B3F8C, 0.85, 0.6, 0.5), (0x1F5C7A, 0.3, 0.95, 0.6)])
        case .aurora, .photo, .live:
            Self.scene(0xDFE7EE, [(0xFFFBE8, 0.78, 0.08, 0.42), (0xA7CBE8, 0.1, 0.22, 0.52), (0x86B38A, 0.92, 0.55, 0.48), (0x6F9F78, 0.08, 0.75, 0.5), (0xC9B49A, 0.6, 1.0, 0.55)])
        }
    }

    private static func scene(_ base: UInt32, _ blobs: [(UInt32, CGFloat, CGFloat, CGFloat)]) -> some View {
        ZStack {
            Color(hex: base)
            ForEach(Array(blobs.enumerated()), id: \.offset) { _, b in
                EllipticalGradient(colors: [Color(hex: b.0), Color(hex: b.0).opacity(0)],
                                   center: UnitPoint(x: b.1, y: b.2), startRadiusFraction: 0, endRadiusFraction: b.3)
            }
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
    @AppStorage("wallpaper") private var wallpaper = Wallpaper.wick.rawValue
    @AppStorage("wallpaperVersion") private var version = 0

    var body: some View {
        let wp = Wallpaper(rawValue: wallpaper) ?? .wick
        ZStack {
            if isPrivate {
                Wallpaper.dusk.fill
                Color(hex: 0x7C5CFF).opacity(0.12)
            } else if wp == .photo, let image = PhotoCache.shared.get() {
                Color.black
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .overlay(Color.black.opacity(0.18))
                    .id(version)
            } else if wp == .live {
                LiveWallpaper()
            } else if wp == .flame {
                FlameWallpaper()
            } else {
                wp.fill
            }
        }
        .ignoresSafeArea()
    }
}

/// The animated wallpaper: the aurora's lights drift slowly. It redraws at a smooth but low frame rate
/// and only while the new-tab page is on screen, so it costs almost no battery.
struct LiveWallpaper: View {
    private static let blobs: [(UInt32, CGFloat, CGFloat, CGFloat, Double)] = [
        (0xFFFBE8, 0.78, 0.08, 0.42, 0.0), (0xA7CBE8, 0.1, 0.22, 0.52, 1.3), (0x86B38A, 0.92, 0.55, 0.48, 2.6),
        (0x6F9F78, 0.08, 0.75, 0.5, 3.9), (0xC9B49A, 0.6, 1.0, 0.55, 5.2), (0xB8A9E0, 0.5, 0.45, 0.4, 0.7)
    ]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
            let t = context.date.timeIntervalSinceReferenceDate / 9
            ZStack {
                Color(hex: 0xDFE7EE)
                ForEach(Array(Self.blobs.enumerated()), id: \.offset) { _, b in
                    let dx = CGFloat(sin(t + b.4) * 0.08), dy = CGFloat(cos(t * 0.8 + b.4) * 0.06)
                    EllipticalGradient(colors: [Color(hex: b.0), Color(hex: b.0).opacity(0)],
                                       center: UnitPoint(x: b.1 + dx, y: b.2 + dy),
                                       startRadiusFraction: 0, endRadiusFraction: b.3)
                }
            }
            .drawingGroup()
        }
    }
}

/// The live Wick wallpaper: the warm glow flickers gently like a candle. Same frame rate as the live one.
struct FlameWallpaper: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let flicker = 0.045 * sin(t * 2.1) + 0.025 * sin(t * 5.3 + 1) + 0.015 * sin(t * 9.7 + 2)
            ZStack {
                Color(hex: 0x0A0807)
                EllipticalGradient(colors: [Color(hex: 0x6A3510), Color(hex: 0x6A3510).opacity(0)],
                                   center: UnitPoint(x: 0.5 + CGFloat(sin(t * 0.7) * 0.02), y: 0.1),
                                   startRadiusFraction: 0, endRadiusFraction: 0.6 + CGFloat(flicker))
                    .opacity(0.88 + flicker * 2.2)
                EllipticalGradient(colors: [Color(hex: 0x3A1D0C), Color(hex: 0x3A1D0C).opacity(0)],
                                   center: UnitPoint(x: 0.88 + CGFloat(sin(t / 7) * 0.05), y: 0.65 + CGFloat(cos(t / 9) * 0.04)),
                                   startRadiusFraction: 0, endRadiusFraction: 0.5)
                EllipticalGradient(colors: [Color(hex: 0x2A160B), Color(hex: 0x2A160B).opacity(0)],
                                   center: UnitPoint(x: 0.15 + CGFloat(cos(t / 8) * 0.05), y: 0.95),
                                   startRadiusFraction: 0, endRadiusFraction: 0.6)
            }
            .drawingGroup()
        }
    }
}

/// The wallpaper picker shown in Settings.
struct WallpaperPicker: View {
    @AppStorage("wallpaper") private var wallpaper = Wallpaper.wick.rawValue
    @AppStorage("wallpaperVersion") private var version = 0
    @State private var item: PhotosPickerItem?

    var body: some View {
        // Two rows in Settings: the swatches, then the photo picker (separate so taps don't overlap).
        Group {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Wallpaper.presets) { wp in
                        Button { wallpaper = wp.rawValue; Haptics.select() } label: {
                            wp.fill
                                .overlay {
                                    if wp == .live || wp == .flame {
                                        Image(systemName: "sparkles").font(.caption.weight(.bold)).foregroundStyle(.white)
                                            .shadow(radius: 2)
                                    }
                                }
                                .frame(width: 46, height: 46)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(wallpaper == wp.rawValue ? Color.primary : Color.white.opacity(0.8), lineWidth: wallpaper == wp.rawValue ? 2 : 1))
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
    init(hexString: String) {
        self.init(hex: UInt32(hexString.dropFirst(), radix: 16) ?? 0xFFFFFF)
    }

    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
