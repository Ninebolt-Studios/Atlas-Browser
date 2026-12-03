import SwiftUI

/// First-run setup: start fresh or continue from a save, then search engine, wallpaper and auto-save.
struct SetupView: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var saves = SaveSync.shared
    @AppStorage("setupDone") private var setupDone = false
    @AppStorage("wallpaper") private var wallpaper = Wallpaper.aurora.rawValue

    private enum Step { case welcome, load, engine, wallpaper, autosave }
    @State private var step = Step.welcome
    @State private var name = ""
    @State private var password = ""
    @State private var autosave = true
    @State private var error: String?
    @State private var working = false
    @State private var askLoad = false

    var body: some View {
        ZStack {
            WallpaperBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    content
                }
                .frame(maxWidth: 440, alignment: .leading)
                .padding(24)
                // One frosted pane over the wallpaper.
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 32, style: .continuous).stroke(Color.white.opacity(0.8), lineWidth: 1))
                .shadow(color: Color(hex: 0x1E283C).opacity(0.1), radius: 24, y: 10)
                .padding(.horizontal, 16)
                .padding(.top, 60)
                .padding(.bottom, 40)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .animation(.easeOut(duration: 0.2), value: step)
        .alert("You already have a save called \"\(name.trimmingCharacters(in: .whitespaces))\"", isPresented: $askLoad) {
            Button("Load It") { Task { await load() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Load it on this device?")
        }
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .welcome:
            Image(systemName: "globe")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(Color.atlas)
                .frame(width: 68, height: 68)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            title("Welcome to Atlas")
            detail("A small, fast browser. Want to start fresh, or pick up where you left off on another device?")
            primary("Start Fresh") { go(.engine) }
            secondary("Continue from a Save") { go(.load) }

        case .load:
            title("Continue from a save")
            detail("Type the save name and password you made on your other device.")
            fields(newPassword: false)
            errorText
            primary(working ? "One Moment…" : "Continue") { Task { await load() } }
                .disabled(working)
            Button("Back") { go(.welcome) }
                .frame(maxWidth: .infinity)
                .padding(.top, 14)

        case .engine:
            title("Search with")
            detail("What you type in the address bar searches here.")
            ForEach(SearchEngine.allCases) { engine in
                Button { store.engine = engine } label: {
                    HStack {
                        Text(engine.name)
                        Spacer()
                        if store.engine == engine { Image(systemName: "checkmark").foregroundStyle(Color.atlas) }
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 52)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(store.engine == engine ? Color.atlas : .clear, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .padding(.bottom, 8)
            }
            primary("Next") { go(.wallpaper) }
            dots(1)

        case .wallpaper:
            title("Pick a wallpaper")
            detail("Shows on every new tab. You can use your own photo later in Settings.")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 60), spacing: 12)], spacing: 12) {
                ForEach(Wallpaper.presets) { wp in
                    Button { wallpaper = wp.rawValue } label: {
                        wp.fill
                            .frame(height: 60)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(wallpaper == wp.rawValue ? Color.primary : Color.white.opacity(0.8), lineWidth: wallpaper == wp.rawValue ? 2 : 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(wp.rawValue.capitalized)
                }
            }
            primary("Next") { go(.autosave) }
            dots(2)

        case .autosave:
            title("Auto-save")
            detail("Saves your tabs, favorites and settings by itself, so you can continue on your other devices: phone, iPad, Mac, Windows or Android.")
            Toggle("Turn on auto-save", isOn: $autosave)
                .padding(.horizontal, 16)
                .frame(height: 52)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            if autosave {
                fields(newPassword: true)
                Text("Don't forget your password. It's the only way to open your save.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.top, 10)
            }
            errorText
            primary(working ? "One Moment…" : "Start Browsing") { Task { await finish() } }
                .disabled(working)
            dots(3)
        }
    }

    // MARK: Actions

    private func go(_ next: Step) {
        error = nil
        step = next
    }

    private func load() async {
        working = true
        defer { working = false }
        do {
            try await saves.load(name: name, password: password, store: store)
            setupDone = true
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func finish() async {
        if autosave {
            working = true
            defer { working = false }
            do {
                if try await saves.exists(name: name, password: password) {
                    askLoad = true
                    return
                }
                try await saves.make(name: name, password: password, store: store)
            } catch {
                self.error = error.localizedDescription
                return
            }
        }
        setupDone = true
    }

    // MARK: Pieces

    private func title(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 30, weight: .bold))
            .padding(.top, 18)
            .padding(.bottom, 6)
    }

    private func detail(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(.secondary)
            .padding(.bottom, 20)
    }

    private func fields(newPassword: Bool) -> some View {
        VStack(spacing: 10) {
            TextField("Save name", text: $name)
                .textContentType(.username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField(newPassword ? "Password (6+ characters)" : "Password", text: $password)
                .textContentType(newPassword ? .newPassword : .password)
        }
        .textFieldStyle(SetupFieldStyle())
        .padding(.top, 10)
    }

    @ViewBuilder private var errorText: some View {
        if let error {
            Text(error)
                .font(.footnote)
                .foregroundStyle(.red)
                .padding(.top, 10)
        }
    }

    private func primary(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(Color(hex: 0x1D1F23), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.top, 14)
    }

    private func secondary(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.headline)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.top, 10)
    }

    private func dots(_ n: Int) -> some View {
        HStack(spacing: 6) {
            ForEach(1...3, id: \.self) { i in
                Circle().fill(i == n ? Color.primary : Color.primary.opacity(0.2)).frame(width: 7, height: 7)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 26)
    }
}

private struct SetupFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .padding(.horizontal, 14)
            .frame(height: 50)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// The Auto-save section in Settings.
struct AutoSaveSection: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var saves = SaveSync.shared
    @AppStorage("setupDone") private var setupDone = true
    @State private var mode: Mode?
    @State private var name = ""
    @State private var password = ""
    @State private var error: String?
    @State private var working = false
    @State private var confirmOff = false

    private enum Mode { case make, load }

    var body: some View {
        Section {
            if saves.isOn {
                LabeledContent("Saved as", value: saves.saveName.isEmpty ? "Your save" : saves.saveName)
                LabeledContent("Last saved", value: saves.lastSaved.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "Not yet")
                Button(working ? "Saving…" : "Save Now") {
                    Task { working = true; await saves.sync(store); working = false }
                }
                .disabled(working)
                Button("Turn Off on This Device", role: .destructive) { confirmOff = true }
            } else if let mode {
                TextField("Save name", text: $name)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField(mode == .make ? "Password (6+ characters)" : "Password", text: $password)
                    .textContentType(mode == .make ? .newPassword : .password)
                if let error {
                    Text(error).font(.footnote).foregroundStyle(.red)
                }
                Button(working ? "One Moment…" : (mode == .make ? "Make Save" : "Continue")) {
                    Task { await submit(mode) }
                }
                .disabled(working)
                Button("Cancel") { self.mode = nil; error = nil }
            } else {
                Button("Make a Save") { mode = .make }
                Button("Continue from a Save") { mode = .load }
                Button("Run Setup Again") { setupDone = false }
            }
        } header: {
            Text("Auto-save")
        } footer: {
            Text(saves.isOn
                 ? "Everything saves by itself. On another device, choose Continue from a save and type your save name and password."
                 : "Pick a save name and a password. Atlas saves your tabs, favorites and settings by itself, encrypted so only your password opens them.")
        }
        .confirmationDialog("Turn off auto-save on this device? Your stuff stays here and in your save.", isPresented: $confirmOff, titleVisibility: .visible) {
            Button("Turn Off", role: .destructive) { saves.turnOff() }
        }
    }

    private func submit(_ mode: Mode) async {
        working = true
        defer { working = false }
        do {
            if mode == .make { try await saves.make(name: name, password: password, store: store) }
            else { try await saves.load(name: name, password: password, store: store) }
            self.mode = nil
            name = ""
            password = ""
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}
