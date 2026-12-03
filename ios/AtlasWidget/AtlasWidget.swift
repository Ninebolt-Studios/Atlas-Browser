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
        .configurationDisplayName("Atlas")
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

private let blue = Color(red: 0.18, green: 0.42, blue: 1.0)
private let link = (search: URL(string: "atlas://search")!, new: URL(string: "atlas://new")!, priv: URL(string: "atlas://private")!)

struct WidgetView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        content
            .containerBackground(for: .widget) {
                LinearGradient(colors: [Color(red: 0.87, green: 0.91, blue: 0.95), Color(red: 0.72, green: 0.83, blue: 0.9)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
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
                Text("Search Atlas").font(.headline)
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
                Image(systemName: "globe")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(blue)
                Spacer()
                Text("Atlas").font(.headline).foregroundStyle(.primary)
                searchBar
            }
            .widgetURL(link.search)
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            Text("Search").foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(.white.opacity(0.75), in: Capsule())
    }

    private func pill(_ title: String, _ icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(blue)
            .frame(maxWidth: .infinity)
            .frame(height: 38)
            .background(.white.opacity(0.75), in: Capsule())
    }
}
