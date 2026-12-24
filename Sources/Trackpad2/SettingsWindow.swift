import AppKit
import Combine
import Carbon.HIToolbox
import SwiftUI
import UniformTypeIdentifiers

/// Opens SwiftUI windows from the menu bar app, one of each kind.
final class Windows {
    private var windows: [String: NSWindow] = [:]

    func show<V: View>(_ id: String, title: String, size: NSSize, @ViewBuilder content: () -> V) {
        if let window = windows[id] {
            window.makeKeyAndOrderFront(nil)
        } else {
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            window.title = title
            window.isReleasedWhenClosed = false
            let host = NSHostingView(rootView: content())
            window.contentView = host
            // Never smaller than the content needs (the Welcome window grows with the apps installed).
            let fit = host.fittingSize
            window.setContentSize(NSSize(width: max(size.width, fit.width), height: max(size.height, fit.height)))
            window.center()
            windows[id] = window
            window.makeKeyAndOrderFront(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func close(_ id: String) { windows[id]?.close() }
}

// MARK: - Settings

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var store: LayoutStore
    let updater: Updater

    var body: some View {
        TabView {
            GeneralPane(settings: settings, updater: updater)
                .tabItem { Label("General", systemImage: "gearshape") }
            LayoutsPane(store: store)
                .tabItem { Label("Layouts", systemImage: "square.grid.3x2") }
        }
        .padding(16)
        .frame(minWidth: 640, minHeight: 520)
    }
}

private struct GeneralPane: View {
    @ObservedObject var settings: AppSettings
    let updater: Updater
    @State private var launchAtLogin = LoginItem.isEnabled
    @State private var loginError: String?
    @State private var updateState: Updater.State = .idle

    var body: some View {
        Form {
            Section("Trigger key") {
                TriggerPicker(trigger: $settings.trigger)
                Text("Hold \(settings.trigger.display) to open the pad. Choose more than one to need them held together.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Feel") {
                Picker("Haptics", selection: $settings.haptics) {
                    ForEach(HapticStrength.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .onChange(of: settings.haptics) { _, strength in
                    // Let the user feel the new strength right away.
                    if let w = strength.fire { Haptics.play(device: 0, w, fallback: .levelChange) }
                }
                Toggle("Show hints on the pad", isOn: $settings.showHints)
                Toggle("Let the Trackpad2 website's demo use these haptics", isOn: $settings.webHaptics)
                Text("The demo on the website can then click this trackpad. It can't do anything else.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Startup") {
                Toggle("Launch Trackpad2 at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        loginError = LoginItem.set(on)
                        if loginError != nil { launchAtLogin = LoginItem.isEnabled }
                    }
                if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
            }
            Section("Updates") {
                Toggle("Check for updates automatically", isOn: $settings.checkForUpdates)
                HStack {
                    Text("Version \(Updater.currentVersion)")
                    Spacer()
                    updateStatus
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            updateState = updater.state
            updater.onChange = { updateState = $0 }
        }
    }

    @ViewBuilder private var updateStatus: some View {
        switch updateState {
        case .idle, .failed:
            if case .failed(let message) = updateState { Text(message).font(.caption).foregroundStyle(.red).lineLimit(2) }
            Button("Check Now") { updater.check() }
        case .checking:
            ProgressView().controlSize(.small)
        case .upToDate:
            Text("Up to date").foregroundStyle(.secondary)
            Button("Check Again") { updater.check() }
        case .available(let release):
            Link("What's new", destination: release.notesURL)
            Button("Install \(release.version)") { updater.install(release) }.buttonStyle(.borderedProminent)
        case .installing:
            ProgressView().controlSize(.small)
            Text("Installing…").foregroundStyle(.secondary)
        }
    }
}

private struct TriggerPicker: View {
    @Binding var trigger: TriggerKey

    var body: some View {
        ForEach(TriggerKey.Modifier.allCases) { modifier in
            Picker(selection: binding(for: modifier)) {
                Text("Not used").tag(TriggerKey.KeySide?.none)
                ForEach(TriggerKey.KeySide.allCases) { side in
                    Text(side == .either ? "Either side" : "\(side.title) side").tag(Optional(side))
                }
            } label: {
                Text("\(modifier.symbol)  \(modifier.rawValue.capitalized)")
            }
        }
        Toggle("fn  Function", isOn: Binding(get: { trigger.fn }, set: { on in
            var t = trigger
            t.fn = on
            if !t.isEmpty { trigger = t }
        }))
    }

    /// Changes that would leave no key at all are ignored, so the pad can always be opened.
    private func binding(for modifier: TriggerKey.Modifier) -> Binding<TriggerKey.KeySide?> {
        Binding(get: { trigger.modifiers[modifier] }, set: { side in
            var t = trigger
            t.modifiers[modifier] = side
            if !t.isEmpty { trigger = t }
        })
    }
}

// MARK: - Layouts

private struct LayoutsPane: View {
    @ObservedObject var store: LayoutStore
    @State private var selection: String? = ""
    @State private var importMessage: String?

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                List(selection: $selection) {
                    ForEach(store.layouts) { layout in
                        LayoutRow(layout: layout).tag(Optional(layout.id))
                    }
                }
                Divider()
                HStack(spacing: 4) {
                    Menu {
                        ForEach(RunningApps.candidates(excluding: Set(store.layouts.compactMap(\.bundleID))), id: \.bundleID) { app in
                            Button(app.name) { add(app.bundleID, app.name) }
                        }
                        Divider()
                        Button("Choose App…") { chooseApp() }
                    } label: { Image(systemName: "plus") }
                    .menuStyle(.borderlessButton).fixedSize()
                    Button { removeSelected() } label: { Image(systemName: "minus") }
                        .buttonStyle(.borderless)
                        .disabled(selection == nil || selection == "")
                    Spacer()
                    Menu {
                        Button("Export Layouts…") { exportLayouts() }
                        Button("Import Layouts…") { importLayouts() }
                        Divider()
                        Button("Reset to Built-in Layouts") { store.resetToDefaults(); selection = "" }
                    } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).fixedSize()
                }
                .padding(6)
            }
            .frame(minWidth: 180, maxWidth: 240)

            Group {
                if let id = selection, let index = store.layouts.firstIndex(where: { $0.id == id }) {
                    LayoutEditor(layout: $store.layouts[index])
                } else {
                    Text("Choose a layout").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(minWidth: 380)
        }
        .alert(importMessage ?? "", isPresented: Binding(get: { importMessage != nil }, set: { if !$0 { importMessage = nil } })) {
            Button("OK") { importMessage = nil }
        }
    }

    private func add(_ bundleID: String, _ name: String) {
        store.layouts.append(Layouts.new(forApp: bundleID, name: name))
        selection = bundleID
    }

    private func removeSelected() {
        guard let id = selection, id != "" else { return }
        store.layouts.removeAll { $0.id == id }
        selection = ""
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url, let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else { return }
        if store.layouts.contains(where: { $0.bundleID == id }) { selection = id; return }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        add(id, name)
    }

    private func exportLayouts() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Trackpad2 Layouts.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try store.exportData().write(to: url, options: .atomic) } catch { importMessage = error.localizedDescription }
    }

    private func importLayouts() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let layouts = try LayoutStore.decode(Data(contentsOf: url))
            // A layouts file can carry AppleScript, shortcuts and app launches; show the user before trusting it.
            let risky = layouts.flatMap(\.buttons).filter(\.action.runsCode)
            if !risky.isEmpty {
                let alert = NSAlert()
                alert.messageText = "This file runs scripts or opens apps"
                alert.informativeText = risky.prefix(8).map { "• \($0.title): \($0.action.summary)" }.joined(separator: "\n")
                    + "\n\nOnly import layouts from people you trust."
                alert.addButton(withTitle: "Import")
                alert.addButton(withTitle: "Cancel")
                guard alert.runModal() == .alertFirstButtonReturn else { return }
            }
            store.layouts = layouts
            selection = ""
            importMessage = "Imported \(layouts.count) layouts."
        } catch {
            importMessage = "That isn't a Trackpad2 layouts file."
        }
    }
}

private struct LayoutRow: View {
    let layout: Layout

    var body: some View {
        HStack(spacing: 8) {
            if let id = layout.bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 18, height: 18)
            } else {
                Image(systemName: layout.bundleID == nil ? "sparkles" : "app.dashed").frame(width: 18, height: 18)
            }
            Text(layout.bundleID == nil ? "Everywhere" : layout.name)
        }
    }
}

/// Apps worth offering in the "+" menu: running regular apps without a layout yet.
enum RunningApps {
    struct App { let name: String; let bundleID: String }

    static func candidates(excluding: Set<String>) -> [App] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app -> App? in
                guard let id = app.bundleIdentifier, id != Bundle.main.bundleIdentifier, !excluding.contains(id) else { return nil }
                return App(name: app.localizedName ?? id, bundleID: id)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

private struct LayoutEditor: View {
    @Binding var layout: Layout
    @State private var editing: PadButton.ID?

    var body: some View {
        Form {
            Section {
                if layout.bundleID != nil { TextField("Name", text: $layout.name) }
                Picker("Middle of the pad", selection: $layout.center) {
                    Text("Draw area (still tap clicks)").tag(Center.draw)
                    ForEach(Browser.all, id: \.bundleID) { Text("Tabs in \($0.appName)").tag(Center.tabs($0)) }
                    ForEach(Player.all, id: \.bundleID) { Text("Now playing in \($0.appName)").tag(Center.nowPlaying($0)) }
                }
                Text("Edges are always brightness (left) and volume (right).").font(.caption).foregroundStyle(.secondary)
            }
            Section("Buttons (\(layout.buttons.count) of 8)") {
                ForEach($layout.buttons) { $button in
                    HStack {
                        Image(systemName: button.symbol).frame(width: 20)
                        VStack(alignment: .leading) {
                            Text(button.title)
                            Text(button.action.summary).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Edit") { editing = button.id }.buttonStyle(.borderless)
                    }
                    .popover(isPresented: Binding(get: { editing == button.id }, set: { if !$0 { editing = nil } })) {
                        ButtonEditor(button: $button).frame(width: 340).padding()
                    }
                }
                .onMove { layout.buttons.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { offsets in if layout.buttons.count > offsets.count { layout.buttons.remove(atOffsets: offsets) } }
                HStack {
                    Menu("Add Button") {
                        ForEach(ActionCatalog.groups) { group in
                            Menu(group.name) {
                                ForEach(group.entries) { entry in
                                    Button(entry.name) {
                                        layout.buttons.append(PadButton(title: entry.name, symbol: entry.symbol, action: entry.action))
                                    }
                                }
                            }
                        }
                    }
                    .disabled(layout.buttons.count >= 8)
                    .fixedSize()
                    Spacer()
                    Text("Drag to reorder · select and press ⌫ to remove").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// Edits one button: its label, icon and what it does.
private struct ButtonEditor: View {
    @Binding var button: PadButton

    private enum Kind: String, CaseIterable, Identifiable {
        case preset = "Built-in", shortcut = "Keyboard shortcut", open = "Open app, file or folder", link = "Open link",
             text = "Type text", shortcutsApp = "Run a Shortcut", script = "AppleScript"
        var id: String { rawValue }
    }

    @State private var kind: Kind = .preset
    @State private var text = ""
    @State private var recording = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Label", text: $button.title)
            HStack {
                TextField("SF Symbol", text: $button.symbol)
                Image(systemName: button.symbol).frame(width: 24)
            }
            Picker("Does", selection: $kind) {
                ForEach(Kind.allCases) { Text($0.rawValue).tag($0) }
            }
            switch kind {
            case .preset:
                Menu(ActionCatalog.entry(for: button.action)?.name ?? "Choose…") {
                    ForEach(ActionCatalog.groups) { group in
                        Section(group.name) {
                            ForEach(group.entries) { entry in Button(entry.name) { button.action = entry.action } }
                        }
                    }
                }
            case .shortcut:
                HStack {
                    Text(currentCombo?.display ?? "None").font(.system(.body, design: .monospaced))
                    Spacer()
                    Button(recording ? "Press keys…" : "Record") { recording.toggle() }
                }
                .background(recording ? ShortcutRecorder { combo in
                    button.action = .key(combo)
                    recording = false
                } : nil)
            case .open:
                HStack {
                    Text(openPath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "Nothing chosen").lineLimit(1)
                    Spacer()
                    Button("Choose…") { chooseFile() }
                }
            case .link:
                TextField("https://…", text: $text).onSubmit { button.action = .openURL(text) }
            case .text:
                TextField("Text to type", text: $text, axis: .vertical).onSubmit { button.action = .typeText(text) }
            case .shortcutsApp:
                TextField("Shortcut name", text: $text).onSubmit { button.action = .runShortcut(text) }
            case .script:
                TextEditor(text: $text).font(.system(.caption, design: .monospaced)).frame(height: 90)
            }
            if [.link, .text, .shortcutsApp, .script].contains(kind) {
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .onAppear(perform: load)
    }

    private var currentCombo: KeyCombo? {
        if case .key(let c) = button.action { return c }
        return nil
    }

    private var openPath: String? {
        if case .openApp(let path, _) = button.action { return path }
        return nil
    }

    private func load() {
        if ActionCatalog.entry(for: button.action) != nil { kind = .preset; return }
        switch button.action {
        case .key: kind = .shortcut
        case .openApp: kind = .open
        case .openURL(let s): kind = .link; text = s
        case .typeText(let s): kind = .text; text = s
        case .runShortcut(let s): kind = .shortcutsApp; text = s
        case .appleScript(let s): kind = .script; text = s
        case .media: kind = .preset
        }
    }

    private func save() {
        switch kind {
        case .link: button.action = .openURL(text)
        case .text: button.action = .typeText(text)
        case .shortcutsApp: button.action = .runShortcut(text)
        case .script: button.action = .appleScript(text)
        default: break
        }
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        button.action = .openApp(path: url.path)
        if button.title.isEmpty || button.title == "New" { button.title = url.deletingPathExtension().lastPathComponent }
    }
}

/// Captures the next key press with its modifiers while it is in the view hierarchy.
private struct ShortcutRecorder: NSViewRepresentable {
    let onRecord: (KeyCombo) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = event.modifierFlags
            var flags: CGEventFlags = []
            if mods.contains(.command) { flags.insert(.maskCommand) }
            if mods.contains(.option) { flags.insert(.maskAlternate) }
            if mods.contains(.control) { flags.insert(.maskControl) }
            if mods.contains(.shift) { flags.insert(.maskShift) }
            onRecord(KeyCombo(Int(event.keyCode), flags))
            return nil
        }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        if let monitor = coordinator.monitor { NSEvent.removeMonitor(monitor) }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var monitor: Any? }
}

// MARK: - Onboarding

/// First-run window: what Trackpad2 does and the permissions it needs, with live checkmarks.
struct OnboardingView: View {
    @ObservedObject var settings: AppSettings
    let onDone: () -> Void
    @State private var status = PermissionStatus.current()
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Welcome to Trackpad2").font(.system(size: 22, weight: .bold))
                    Text("Hold \(settings.trigger.display) and your trackpad becomes a control pad.").foregroundStyle(.secondary)
                }
            }
            PermissionRow(title: ControlPermission.name, detail: "Needed. Notices the key, keeps the pointer still and presses buttons.",
                          granted: status.accessibility, required: true) {
                AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
                open("Privacy_Accessibility")
            }
            PermissionRow(title: "Screen Recording", detail: "Optional. Shows page previews on browser tab cards.",
                          granted: status.screenRecording, required: false) {
                if !CGRequestScreenCaptureAccess() { open("Privacy_ScreenCapture") }
            }
            AutomationSection()
            if Bundle.main.bundleURL.pathExtension == "app" {
                Toggle("Launch Trackpad2 at login", isOn: Binding(get: { LoginItem.isEnabled }, set: { _ = LoginItem.set($0) }))
            }
            HStack {
                Text(status.accessibility ? "You're set. Hold \(settings.trigger.display) to try it."
                                          : "Turn on \(ControlPermission.name) for Trackpad2, then come back.")
                    .font(.callout).foregroundStyle(status.accessibility ? .green : .secondary)
                Spacer()
                Button("Done") { onDone() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 520)
        .onReceive(timer) { _ in status = PermissionStatus.current() }
    }

    private func open(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }
}

/// Automation can't be switched on in System Settings: an app only appears there after macOS has asked
/// "Trackpad2 wants to control …" and the user answered. So each installed app gets its own Ask button,
/// and System Settings is offered only to undo a refusal.
private struct AutomationSection: View {
    struct Target: Identifiable, Equatable {
        let bundleID: String
        let name: String
        var id: String { bundleID }
    }

    enum Access: Equatable { case allowed, notAsked, refused, notRunning, unknown }

    @State private var states: [String: Access] = [:]
    @State private var asking: String?
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    /// Installed browsers and players, in the order the pad supports them.
    private let targets: [Target] = (Browser.all.map { Target(bundleID: $0.bundleID, name: $0.appName) }
                                     + Player.all.map { Target(bundleID: $0.bundleID, name: $0.appName) })
        .filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundleID) != nil }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: allAllowed ? "checkmark.circle.fill" : "circle.dashed")
                .font(.system(size: 20))
                .foregroundStyle(allAllowed ? .green : .secondary)
            VStack(alignment: .leading, spacing: 6) {
                Text("Automation").font(.headline)
                Text("Optional. Lets the pad read and switch browser tabs and show what Music or Spotify is playing. macOS asks once per app.")
                    .font(.callout).foregroundStyle(.secondary)
                ForEach(targets) { target in
                    HStack {
                        Text(target.name)
                        Spacer()
                        control(for: target)
                    }
                    .font(.callout)
                }
                if targets.isEmpty {
                    Text("No supported browser or music app is installed.").font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .onAppear(perform: refresh)
        .onReceive(timer) { _ in refresh() }
    }

    private var allAllowed: Bool { !targets.isEmpty && targets.allSatisfy { states[$0.bundleID] == .allowed } }

    @ViewBuilder
    private func control(for target: Target) -> some View {
        switch states[target.bundleID] ?? .unknown {
        case .allowed:
            Label("Allowed", systemImage: "checkmark").foregroundStyle(.green)
        case .refused:
            Button("Turn On in Settings…") { Automation.openSettings() }
        case .notAsked, .notRunning, .unknown:
            Button(asking == target.bundleID ? "Asking…" : "Allow…") { ask(target) }
                .disabled(asking != nil)
        }
    }

    /// macOS can only ask about a running app, so open it first (in the background) if needed.
    private func ask(_ target: Target) {
        asking = target.bundleID
        let request = {
            Automation.request(bundleID: target.bundleID, name: target.name) { _ in
                asking = nil
                refresh()
            }
        }
        if NSRunningApplication.runningApplications(withBundleIdentifier: target.bundleID).isEmpty,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: target.bundleID) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            config.hides = true
            NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in
                // Give the app a moment to start answering Apple events.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: request)
            }
        } else {
            request()
        }
    }

    private func refresh() {
        let targets = targets
        DispatchQueue.global(qos: .utility).async {
            var result: [String: Access] = [:]
            for t in targets {
                switch Automation.determine(bundleID: t.bundleID, ask: false) {
                case noErr: result[t.bundleID] = .allowed
                case OSStatus(errAEEventWouldRequireUserConsent): result[t.bundleID] = .notAsked
                case OSStatus(errAEEventNotPermitted): result[t.bundleID] = .refused
                case OSStatus(procNotFound): result[t.bundleID] = .notRunning
                default: result[t.bundleID] = .unknown
                }
            }
            DispatchQueue.main.async { states = result }
        }
    }
}

struct PermissionStatus: Equatable {
    var accessibility: Bool
    var screenRecording: Bool

    static func current() -> PermissionStatus {
        PermissionStatus(accessibility: AXIsProcessTrusted(), screenRecording: CGPreflightScreenCaptureAccess())
    }
}

private struct PermissionRow: View {
    let title: String
    let detail: String
    let granted: Bool?
    let required: Bool
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: granted == true ? "checkmark.circle.fill" : granted == false ? "circle" : "circle.dashed")
                .font(.system(size: 20))
                .foregroundStyle(granted == true ? .green : required ? .orange : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if granted != true { Button(granted == nil ? "Open Settings" : "Allow…", action: action) }
        }
    }
}
