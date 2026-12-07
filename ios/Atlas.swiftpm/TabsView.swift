import SwiftUI

/// Every tab in one sheet, as a grid of page previews.
struct TabsView: View {
    @EnvironmentObject private var store: BrowserStore
    @Environment(\.dismiss) private var dismiss
    @State private var privateMode: Bool
    @State private var naming: Naming?
    @State private var nameText = ""
    @State private var confirmDelete = false
    @State private var query = ""

    private enum Naming: Identifiable { case new, rename; var id: Int { self == .new ? 0 : 1 } }

    init(startPrivate: Bool) {
        _privateMode = State(initialValue: startPrivate)
    }

    private var shown: [BrowserTab] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return store.visibleTabs(isPrivate: privateMode) }
        // Searching looks through every group.
        return store.tabs.filter { $0.isPrivate == privateMode && ($0.displayTitle.localizedCaseInsensitiveContains(q) || ($0.url?.absoluteString.localizedCaseInsensitiveContains(q) ?? false)) }
    }

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 250), spacing: 14)]

    var body: some View {
        NavigationStack {
            ScrollView {
                if shown.isEmpty && !query.isEmpty {
                    ContentUnavailableView.search(text: query).padding(.top, 60)
                } else if shown.isEmpty {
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
                                Haptics.select()
                                withAnimation(.smooth(duration: 0.28)) { store.close(tab) }
                            }
                        )
                        .transition(.asymmetric(
                            insertion: .scale(scale: 0.9).combined(with: .opacity),
                            removal: .scale(scale: 0.6).combined(with: .opacity)))
                    }
                }
                .padding()
                .animation(.smooth(duration: 0.28), value: shown.map(\.id))
            }
            .searchable(text: $query, prompt: "Search tabs")
            .background(Color(.systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Tabs", selection: $privateMode) {
                        Text(store.currentGroup.isEmpty ? "\(store.visibleTabs(isPrivate: false).count) Tabs" : "\(store.currentGroup) · \(store.visibleTabs(isPrivate: false).count)").tag(false)
                        Text("Private").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 220)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.bold()
                }
                ToolbarItem(placement: .topBarLeading) {
                    if !privateMode { groupsMenu }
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
            .alert(naming == .rename ? "Rename Group" : "New Tab Group", isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
                TextField("School, Games, Shopping…", text: $nameText)
                Button("Cancel", role: .cancel) {}
                Button(naming == .rename ? "Rename" : "Create") {
                    if naming == .rename { store.renameGroup(store.currentGroup, to: nameText) } else { store.addGroup(nameText) }
                }
            } message: {
                Text(naming == .rename ? "" : "A group keeps its own set of tabs. Switch between groups any time.")
            }
            .confirmationDialog("Delete \"\(store.currentGroup)\"?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Move Its Tabs to Main Tabs") { withAnimation { store.deleteGroup(store.currentGroup, closeTabs: false) } }
                Button("Close Its Tabs", role: .destructive) { withAnimation { store.deleteGroup(store.currentGroup, closeTabs: true) } }
            }
        }
    }
}

extension TabsView {
    /// Tab groups: switch, make, rename, delete.
    var groupsMenu: some View {
        Menu {
            Picker("Group", selection: Binding(get: { store.currentGroup }, set: { g in withAnimation(.snappy) { store.switchGroup(g) } })) {
                Label("Tabs · \(store.tabCount(in: ""))", systemImage: "square.on.square").tag("")
                ForEach(store.groups, id: \.self) { g in
                    Label("\(g) · \(store.tabCount(in: g))", systemImage: "square.stack").tag(g)
                }
            }
            Divider()
            Button { nameText = ""; naming = .new } label: { Label("New Group…", systemImage: "plus.rectangle.on.rectangle") }
            if !store.currentGroup.isEmpty {
                Button { nameText = store.currentGroup; naming = .rename } label: { Label("Rename Group…", systemImage: "pencil") }
                Button(role: .destructive) { confirmDelete = true } label: { Label("Delete Group…", systemImage: "trash") }
            }
        } label: {
            Label("Groups", systemImage: "square.stack")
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
