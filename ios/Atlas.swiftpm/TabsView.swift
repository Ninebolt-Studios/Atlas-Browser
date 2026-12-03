import SwiftUI

/// Every tab in one sheet, as a grid of page previews.
struct TabsView: View {
    @EnvironmentObject private var store: BrowserStore
    @Environment(\.dismiss) private var dismiss
    @State private var privateMode: Bool

    init(startPrivate: Bool) {
        _privateMode = State(initialValue: startPrivate)
    }

    private var shown: [BrowserTab] {
        store.tabs.filter { $0.isPrivate == privateMode }
    }

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 250), spacing: 14)]

    var body: some View {
        NavigationStack {
            ScrollView {
                if shown.isEmpty {
                    ContentUnavailableView(
                        privateMode ? "No Private Tabs" : "No Tabs",
                        systemImage: privateMode ? "eyeglasses" : "square.on.square",
                        description: Text(privateMode
                            ? "Private tabs don't keep history or cookies once closed."
                            : "Tap + to open a new tab.")
                    )
                    .padding(.top, 60)
                }
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(shown) { tab in
                        TabCard(
                            tab: tab,
                            isCurrent: tab.id == store.currentTab?.id,
                            onSelect: {
                                store.select(tab)
                                dismiss()
                            },
                            onClose: {
                                withAnimation(.snappy) { store.close(tab) }
                            }
                        )
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Tabs", selection: $privateMode) {
                        Text("\(store.tabs.filter { !$0.isPrivate }.count) Tabs").tag(false)
                        Text("Private").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 220)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.bold()
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Menu {
                        Button(role: .destructive) {
                            withAnimation { store.closeAll(isPrivate: privateMode) }
                        } label: {
                            Label("Close All \(shown.count) Tabs", systemImage: "xmark")
                        }
                    } label: {
                        Text("Close All")
                    }
                    .disabled(shown.isEmpty)
                    Spacer()
                    Button {
                        store.newTab(isPrivate: privateMode)
                        dismiss()
                    } label: {
                        Image(systemName: "plus").font(.title3.weight(.semibold))
                    }
                    Spacer()
                    Button {
                        store.reopenClosedTab()
                        dismiss()
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                    }
                    .disabled(store.closedTabs.isEmpty || privateMode)
                }
            }
        }
    }
}

struct TabCard: View {
    @ObservedObject var tab: BrowserTab
    let isCurrent: Bool
    let onSelect: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                LetterIcon(title: tab.displayTitle, size: 18)
                Text(tab.displayTitle)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.leading, 8)
            .frame(height: 32)
            .background(.ultraThinMaterial)

            ZStack {
                Color(.secondarySystemBackground)
                if let snapshot = tab.snapshot {
                    Image(uiImage: snapshot)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                } else {
                    Image(systemName: tab.url == nil ? (tab.isPrivate ? "eyeglasses" : "magnifyingglass") : "globe")
                        .font(.largeTitle)
                        .foregroundStyle(.tertiary)
                }
                if tab.isAsleep {
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            Image(systemName: "moon.zzz.fill")
                                .font(.caption)
                                .padding(6)
                                .background(.ultraThinMaterial, in: Circle())
                                .padding(6)
                        }
                    }
                }
            }
            .frame(height: 190)
            .clipped()
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(isCurrent ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: isCurrent ? 3 : 1)
        )
        .shadow(color: .black.opacity(0.08), radius: 6, y: 3)
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .onTapGesture(perform: onSelect)
    }
}
