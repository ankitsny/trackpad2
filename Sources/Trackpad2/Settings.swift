import AppKit
import Combine
import ServiceManagement

/// The key, or keys held together, that turn the pad on.
struct TriggerKey: Codable, Equatable {
    enum Modifier: String, Codable, CaseIterable, Identifiable {
        case command, option, control, shift
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .command: return "⌘"
            case .option: return "⌥"
            case .control: return "⌃"
            case .shift: return "⇧"
            }
        }
        /// Device-dependent bits (NX_DEVICE*KEYMASK) for the left and right keys, and the generic flag.
        var masks: (left: UInt64, right: UInt64, either: CGEventFlags) {
            switch self {
            case .command: return (0x08, 0x10, .maskCommand)
            case .option: return (0x20, 0x40, .maskAlternate)
            case .control: return (0x01, 0x2000, .maskControl)
            case .shift: return (0x02, 0x04, .maskShift)
            }
        }
    }

    enum KeySide: String, Codable, CaseIterable, Identifiable {
        case left, right, either
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
    }

    var modifiers: [Modifier: KeySide]
    var fn: Bool

    static let rightCommand = TriggerKey(modifiers: [.command: .right], fn: false)

    var isEmpty: Bool { modifiers.isEmpty && !fn }

    /// Whether every chosen key is down in these event flags.
    func isHeld(_ flags: UInt64) -> Bool {
        guard !isEmpty else { return false }
        if fn && flags & CGEventFlags.maskSecondaryFn.rawValue == 0 { return false }
        return modifiers.allSatisfy { modifier, side in
            let m = modifier.masks
            switch side {
            case .left: return flags & m.left != 0
            case .right: return flags & m.right != 0
            case .either: return flags & m.either.rawValue != 0
            }
        }
    }

    /// "Right ⌘", "Left ⌥ + Right ⌘", "fn".
    var display: String {
        let keys = Modifier.allCases.compactMap { m -> String? in
            guard let side = modifiers[m] else { return nil }
            return side == .either ? m.symbol : "\(side.title) \(m.symbol)"
        } + (fn ? ["fn"] : [])
        return keys.isEmpty ? "No key" : keys.joined(separator: " + ")
    }
}

/// How strongly the trackpad clicks back.
enum HapticStrength: String, Codable, CaseIterable, Identifiable {
    case off, light, medium, strong
    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    /// Taptic waveforms (MTActuatorActuate) for a notch and for a button firing.
    var detent: (actuation: Int32, intensity: Float)? {
        switch self {
        case .off: return nil
        case .light: return (3, 1.0)
        case .medium: return (4, 1.5)
        case .strong: return (6, 2.0)
        }
    }

    var fire: (actuation: Int32, intensity: Float)? {
        switch self {
        case .off: return nil
        case .light: return (4, 1.2)
        case .medium: return (6, 2.0)
        case .strong: return (16, 2.0)
        }
    }
}

/// User preferences, stored in UserDefaults. Main thread only.
final class AppSettings: ObservableObject {
    static let shared: AppSettings = {
        importLegacySettings()
        return AppSettings()
    }()

    /// Before 0.1.3 the bundle ID was app.tracky.Tracky, so settings lived in that defaults domain.
    /// Copies them over once, if this domain has none yet.
    static func importLegacySettings(into defaults: UserDefaults = .standard, from legacyDomain: String = "app.tracky.Tracky") {
        guard defaults.object(forKey: "legacySettingsImported") == nil else { return }
        defaults.set(true, forKey: "legacySettingsImported")
        guard defaults.object(forKey: "onboarded") == nil,
              let old = UserDefaults.standard.persistentDomain(forName: legacyDomain) else { return }
        for (key, value) in old { defaults.set(value, forKey: key) }
    }
    private let defaults: UserDefaults

    @Published var trigger: TriggerKey { didSet { save(trigger, "trigger") } }
    @Published var haptics: HapticStrength { didSet { defaults.set(haptics.rawValue, forKey: "haptics") } }
    /// Labels on the pad's zones, shown the first few times it opens.
    @Published var showHints: Bool { didSet { defaults.set(showHints, forKey: "showHints") } }
    @Published var checkForUpdates: Bool { didSet { defaults.set(checkForUpdates, forKey: "checkForUpdates") } }
    @Published var onboarded: Bool { didSet { defaults.set(onboarded, forKey: "onboarded") } }
    /// Lets the demo on the Trackpad2 website play haptics on this trackpad (see WebBridge).
    @Published var webHaptics: Bool { didSet { defaults.set(webHaptics, forKey: "webHaptics") } }
    /// How many more times the hints show before turning themselves off.
    var hintsRemaining: Int {
        get { defaults.object(forKey: "hintsRemaining") as? Int ?? 6 }
        set { defaults.set(newValue, forKey: "hintsRemaining") }
    }
    var lastUpdateCheck: Date? {
        get { defaults.object(forKey: "lastUpdateCheck") as? Date }
        set { defaults.set(newValue, forKey: "lastUpdateCheck") }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        trigger = (defaults.data(forKey: "trigger")).flatMap { try? JSONDecoder().decode(TriggerKey.self, from: $0) }
            .flatMap { $0.isEmpty ? nil : $0 } ?? .rightCommand
        haptics = defaults.string(forKey: "haptics").flatMap(HapticStrength.init) ?? .strong
        showHints = defaults.object(forKey: "showHints") as? Bool ?? true
        checkForUpdates = defaults.object(forKey: "checkForUpdates") as? Bool ?? true
        onboarded = defaults.bool(forKey: "onboarded")
        webHaptics = defaults.object(forKey: "webHaptics") as? Bool ?? true
    }

    /// Called each time the pad opens; hints switch off after a few showings.
    func padOpened() {
        guard showHints else { return }
        hintsRemaining -= 1
        if hintsRemaining <= 0 { showHints = false }
    }

    func resetHints() {
        hintsRemaining = 6
        showHints = true
    }

    private func save<T: Encodable>(_ value: T, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }
}

/// Launch at login, through the system's login items (needs the app to run from its bundle).
enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    /// Returns an error message, or nil on success.
    static func set(_ enabled: Bool) -> String? {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            return nil
        } catch {
            log.error("login item: \(error, privacy: .public)")
            return Bundle.main.bundleURL.pathExtension == "app"
                ? error.localizedDescription
                : "Launch at login works once Trackpad2 is installed in Applications."
        }
    }
}

/// The user's layouts: one used everywhere, plus one per app. Saved as JSON in Application Support. Main thread only.
final class LayoutStore: ObservableObject {
    static let shared = LayoutStore()

    @Published var layouts: [Layout] { didSet { if layouts != oldValue { save() } } }

    private let fileURL: URL?
    private let defaults: UserDefaults

    /// `fileURL` nil keeps everything in memory (tests).
    init(fileURL: URL? = LayoutStore.defaultFileURL, defaults: UserDefaults = .standard) {
        self.fileURL = fileURL
        self.defaults = defaults
        var loaded: [Layout] = Layouts.defaults
        if let fileURL, let data = try? Data(contentsOf: fileURL) {
            do { loaded = try Self.decode(data) } catch { log.error("layouts file unreadable, using defaults: \(error, privacy: .public)") }
        }
        layouts = Self.addingNewDefaults(to: loaded, seen: Set(defaults.stringArray(forKey: "seenDefaultLayouts") ?? []),
                                         fileExisted: fileURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false)
        defaults.set(Layouts.defaults.compactMap(\.bundleID), forKey: "seenDefaultLayouts")
    }

    static var defaultFileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Trackpad2/layouts.json")
    }

    var everywhere: Layout { layouts.first { $0.bundleID == nil } ?? Layouts.everywhere }

    func layout(forApp bundleID: String?) -> Layout {
        bundleID.flatMap { id in layouts.first { $0.bundleID == id } } ?? everywhere
    }

    func resetToDefaults() { layouts = Layouts.defaults }

    // MARK: Files

    func exportData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(LayoutFile(version: 1, layouts: layouts))
    }

    /// Reads and cleans up a layouts file. Throws when it isn't one.
    static func decode(_ data: Data) throws -> [Layout] {
        let file = try JSONDecoder().decode(LayoutFile.self, from: data)
        return sanitize(file.layouts)
    }

    /// Exactly one layout for everywhere, first; one per app; one to eight buttons each.
    static func sanitize(_ input: [Layout]) -> [Layout] {
        var seen = Set<String>()
        var result: [Layout] = []
        for var layout in input where seen.insert(layout.id).inserted {
            if layout.buttons.isEmpty { layout.buttons = Array(Layouts.everywhere.buttons.prefix(1)) }
            layout.buttons = Array(layout.buttons.prefix(8))
            result.append(layout)
        }
        if let index = result.firstIndex(where: { $0.bundleID == nil }) {
            result.insert(result.remove(at: index), at: 0)
        } else {
            result.insert(Layouts.everywhere, at: 0)
        }
        return result
    }

    /// Built-in layouts added in an update appear for existing users too, unless they were offered before.
    static func addingNewDefaults(to layouts: [Layout], seen: Set<String>, fileExisted: Bool) -> [Layout] {
        guard fileExisted else { return layouts }
        let present = Set(layouts.compactMap(\.bundleID))
        let new = Layouts.defaults.filter { l in l.bundleID.map { !present.contains($0) && !seen.contains($0) } ?? false }
        return layouts + new
    }

    private func save() {
        guard let fileURL else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try exportData().write(to: fileURL, options: .atomic)
        } catch {
            log.error("saving layouts failed: \(error, privacy: .public)")
        }
    }
}

/// On-disk format, versioned so later releases can migrate it.
struct LayoutFile: Codable {
    let version: Int
    let layouts: [Layout]
}

/// The permission that lets Trackpad2 see the trigger key and press buttons. Apple renamed its
/// Privacy & Security pane in macOS 27; the settings link (`Privacy_Accessibility`) stays the same.
enum ControlPermission {
    static var name: String { name(for: ProcessInfo.processInfo.operatingSystemVersion) }

    static func name(for v: OperatingSystemVersion) -> String {
        if v.majorVersion < 27 { return "Accessibility" }
        if v.majorVersion == 27 && v.minorVersion < 3 { return "Device Control and Data Access" }
        return "System & App Protection Override"
    }

    static var instruction: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        if v.majorVersion > 27 || (v.majorVersion == 27 && v.minorVersion >= 3) {
            return "In \(name), choose Control Your Entire Mac and All Apps for Trackpad2, then come back."
        }
        return "Turn on \(name) for Trackpad2, then come back."
    }

    /// Whether Trackpad2 may control every app. From macOS 27.3 people can allow an app for only
    /// some apps, and then the key and pointer events Trackpad2 relies on are withheld elsewhere,
    /// so partial access counts as not granted.
    static var isGranted: Bool { AXIsProcessTrustedWithOptions(options(prompt: false)) }

    /// Shows the system prompt, asking for all apps where macOS supports asking.
    static func request() { _ = AXIsProcessTrustedWithOptions(options(prompt: true)) }

    private static func options(prompt: Bool) -> CFDictionary {
        var options: [CFString: Any] = [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): prompt]
        // macOS 27.3 constants, looked up at run time so older SDKs (CI's) can still build this.
        if let key = axConstant("kAXTrustedCheckOptionTargetBundleIdentifier"),
           let all = axConstant("kAXTrustedCheckTargetAllApplications") {
            options[key] = all
        }
        return options as CFDictionary
    }

    private static func axConstant(_ name: String) -> CFString? {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { return nil } // RTLD_DEFAULT
        return symbol.assumingMemoryBound(to: Unmanaged<CFString>?.self).pointee?.takeUnretainedValue()
    }
}
