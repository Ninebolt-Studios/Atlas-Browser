import WidgetKit
import SwiftUI

/// Home screen widget: jump straight into a search, a new tab or a private tab.
@main
struct AtlasWidgets: WidgetBundle {
    var body: some Widget {
        AtlasSearchWidget()
    }
}

struct AtlasSearchWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "AtlasSearch", provider: Provider()) { _ in
            WidgetView()
        }
        .configurationDisplayName("Wick")
        .description("Search the web, or open a new or private tab.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

struct Entry: TimelineEntry { let date: Date }

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry(date: .now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [Entry(date: .now)], policy: .never))
    }
}

private let flame = Color(red: 0.94, green: 0.55, blue: 0.0)
private let ink = Color(red: 0.95, green: 0.92, blue: 0.89)
private let field = Color(red: 1, green: 0.94, blue: 0.86).opacity(0.09)
private let link = (search: URL(string: "atlas://search")!, new: URL(string: "atlas://new")!, priv: URL(string: "atlas://private")!)

struct WidgetView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        content
            .containerBackground(for: .widget) {
                // The Wick wallpaper: near-black with a warm glow at the top.
                ZStack {
                    Color(red: 0.04, green: 0.03, blue: 0.03)
                    RadialGradient(colors: [Color(red: 0.42, green: 0.21, blue: 0.06), .clear], center: .top, startRadius: 0, endRadius: 140)
                }
            }
    }

    @ViewBuilder private var content: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "magnifyingglass").font(.title2.weight(.semibold))
            }
            .widgetURL(link.search)
        case .accessoryRectangular:
            HStack {
                Image(systemName: "magnifyingglass")
                Text("Search Wick").font(.headline)
            }
            .widgetURL(link.search)
        case .systemMedium:
            VStack(spacing: 10) {
                Link(destination: link.search) { searchBar }
                HStack(spacing: 10) {
                    Link(destination: link.new) { pill("New Tab", "plus.square.on.square") }
                    Link(destination: link.priv) { pill("Private", "eyeglasses") }
                }
            }
            .padding(2)
        default:
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "flame.fill")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(LinearGradient(colors: [Color(red: 1, green: 0.95, blue: 0.75), flame], startPoint: .top, endPoint: .bottom))
                Spacer()
                Text("Wick").font(.headline).foregroundStyle(ink)
                searchBar
            }
            .widgetURL(link.search)
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(flame)
            Text("Search").foregroundStyle(ink.opacity(0.7))
            Spacer(minLength: 0)
        }
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(field, in: Capsule())
        .overlay(Capsule().stroke(flame.opacity(0.35), lineWidth: 1))
    }

    private func pill(_ title: String, _ icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity)
            .frame(height: 38)
            .background(field, in: Capsule())
    }
}
