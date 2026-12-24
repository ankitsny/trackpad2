import AppKit
import Carbon.HIToolbox

/// A key press with modifiers, sent to the frontmost app.
struct KeyCombo: Equatable, Codable {
    let key: Int
    let flags: CGEventFlags

    init(_ key: Int, _ flags: CGEventFlags = []) {
        self.key = key
        self.flags = flags
    }

    private enum CodingKeys: String, CodingKey { case key, flags }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(Int.self, forKey: .key)
        flags = CGEventFlags(rawValue: try c.decode(UInt64.self, forKey: .flags))
            .intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift, .maskSecondaryFn])
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(key, forKey: .key)
        try c.encode(flags.rawValue, forKey: .flags)
    }

    /// Like the menus show it, e.g. "⌃⇧⌘T".
    var display: String {
        var text = ""
        if flags.contains(.maskSecondaryFn) { text += "fn" }
        if flags.contains(.maskControl) { text += "⌃" }
        if flags.contains(.maskAlternate) { text += "⌥" }
        if flags.contains(.maskShift) { text += "⇧" }
        if flags.contains(.maskCommand) { text += "⌘" }
        return text + KeyNames.name(key)
    }
}

/// Printable names for virtual key codes, using the current keyboard layout for character keys.
enum KeyNames {
    private static let special: [Int: String] = [
        kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: "Space", kVK_Delete: "⌫", kVK_Escape: "⎋",
        kVK_ForwardDelete: "⌦", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_Home: "↖", kVK_End: "↘",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]

    static func name(_ key: Int) -> String {
        if let name = special[key] { return name }
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return "#\(key)" }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var deadKeys: UInt32 = 0
        var chars = [UniChar](repeating: 0, count: 4)
        var length = 0
        let status = data.withUnsafeBytes { buffer in
            UCKeyTranslate(buffer.bindMemory(to: UCKeyboardLayout.self).baseAddress, UInt16(key), UInt16(kUCKeyActionDisplay),
                           0, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeys, 4, &length, &chars)
        }
        guard status == noErr, length > 0 else { return "#\(key)" }
        return String(utf16CodeUnits: chars, count: length).uppercased()
    }
}

/// Media keys, values from NX_KEYTYPE_* in IOKit/hidsystem/ev_keymap.h.
enum MediaKey: Int, Codable {
    case mute = 7
    case playPause = 16
    case next = 17
    case previous = 18
}

/// Something a button does.
enum Action: Equatable, Codable {
    case media(MediaKey)
    case key(KeyCombo)
    /// AppleScript source, run off the main thread. macOS asks for Automation permission once per target app.
    case appleScript(String)
    /// An app, file or folder, opened with its default app.
    case openApp(path: String, arguments: [String] = [])
    case openURL(String)
    /// Types the text into the frontmost app.
    case typeText(String)
    /// Runs a shortcut from the Shortcuts app by name.
    case runShortcut(String)

    func perform() {
        switch self {
        case .media(let key): SyntheticEvents.postMediaKey(key)
        case .key(let combo): SyntheticEvents.postKey(combo)
        case .appleScript(let source): ScriptRunner.run(source)
        case .openApp(let path, let arguments):
            let config = NSWorkspace.OpenConfiguration()
            config.arguments = arguments
            config.activates = false
            let url = URL(fileURLWithPath: path)
            if url.pathExtension == "app" {
                NSWorkspace.shared.openApplication(at: url, configuration: config)
            } else {
                NSWorkspace.shared.open(url)
            }
        case .openURL(let text):
            // Only web and mail links; a layout file must not be able to open arbitrary URL schemes.
            guard let url = URL(string: text), ["http", "https", "mailto"].contains(url.scheme?.lowercased()) else {
                log.error("refusing to open URL \(text, privacy: .public)")
                return
            }
            NSWorkspace.shared.open(url)
        case .typeText(let text):
            SyntheticEvents.typeText(text)
        case .runShortcut(let name):
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            process.arguments = ["run", name]
            do { try process.run() } catch { log.error("shortcuts run failed: \(error, privacy: .public)") }
        }
    }

    /// Whether running this can do anything the user hasn't seen, so importing it needs their consent.
    var runsCode: Bool {
        switch self {
        case .appleScript, .openApp, .runShortcut: return true
        default: return false
        }
    }

    /// One-line description for the settings window.
    var summary: String {
        if let entry = ActionCatalog.entry(for: self) { return entry.name }
        switch self {
        case .media(let key): return "\(key)"
        case .key(let combo): return "Shortcut \(combo.display)"
        case .appleScript: return "AppleScript"
        case .openApp(let path, _): return "Open \(URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent)"
        case .openURL(let url): return "Open \(url)"
        case .typeText(let text): return "Type “\(text.prefix(20))”"
        case .runShortcut(let name): return "Shortcut “\(name)”"
        }
    }
}

// MARK: - Common actions

extension Action {
    static let missionControl = Action.openApp(path: "/System/Applications/Mission Control.app")
    /// Mission Control's launch argument "1" shows the desktop instead.
    static let showDesktop = Action.openApp(path: "/System/Applications/Mission Control.app", arguments: ["1"])
    static let back = Action.key(KeyCombo(kVK_ANSI_LeftBracket, .maskCommand))
    static let forward = Action.key(KeyCombo(kVK_ANSI_RightBracket, .maskCommand))
    static let reload = Action.key(KeyCombo(kVK_ANSI_R, .maskCommand))
    static let newTab = Action.key(KeyCombo(kVK_ANSI_T, .maskCommand))
    static let closeTab = Action.key(KeyCombo(kVK_ANSI_W, .maskCommand))
    static let reopenTab = Action.key(KeyCombo(kVK_ANSI_T, [.maskCommand, .maskShift]))
    static let nextTab = Action.key(KeyCombo(kVK_Tab, .maskControl))
    static let previousTab = Action.key(KeyCombo(kVK_Tab, [.maskControl, .maskShift]))
    static let zoomIn = Action.key(KeyCombo(kVK_ANSI_Equal, .maskCommand))
    static let zoomOut = Action.key(KeyCombo(kVK_ANSI_Minus, .maskCommand))
}

/// Ready-made actions offered in the settings window, grouped like the menus they come from.
enum ActionCatalog {
    struct Entry: Identifiable {
        let name: String
        let symbol: String
        let action: Action
        var id: String { name }
    }

    struct Group: Identifiable {
        let name: String
        let entries: [Entry]
        var id: String { name }
    }

    private static func key(_ code: Int, _ flags: CGEventFlags = []) -> Action { .key(KeyCombo(code, flags)) }

    static let groups: [Group] = [
        Group(name: "Music and sound", entries: [
            Entry(name: "Play/Pause", symbol: "playpause.fill", action: .media(.playPause)),
            Entry(name: "Next Track", symbol: "forward.fill", action: .media(.next)),
            Entry(name: "Previous Track", symbol: "backward.fill", action: .media(.previous)),
            Entry(name: "Mute", symbol: "speaker.slash.fill", action: .media(.mute)),
        ]),
        Group(name: "Screen", entries: [
            Entry(name: "Sleep Display", symbol: "moon.fill", action: .appleScript("do shell script \"pmset displaysleepnow\"")),
            Entry(name: "Lock Screen", symbol: "lock.fill", action: key(kVK_ANSI_Q, [.maskCommand, .maskControl])),
            Entry(name: "Screenshot", symbol: "camera.viewfinder", action: key(kVK_ANSI_5, [.maskCommand, .maskShift])),
        ]),
        Group(name: "Your Mac", entries: [
            Entry(name: "Mission Control", symbol: "rectangle.3.group", action: .missionControl),
            Entry(name: "App Windows", symbol: "rectangle.stack", action: key(kVK_DownArrow, .maskControl)),
            Entry(name: "Show Desktop", symbol: "menubar.dock.rectangle", action: .showDesktop),
            Entry(name: "Spotlight", symbol: "magnifyingglass", action: key(kVK_Space, .maskCommand)),
        ]),
        Group(name: "Editing", entries: [
            Entry(name: "Copy", symbol: "doc.on.doc", action: key(kVK_ANSI_C, .maskCommand)),
            Entry(name: "Paste", symbol: "doc.on.clipboard", action: key(kVK_ANSI_V, .maskCommand)),
            Entry(name: "Cut", symbol: "scissors", action: key(kVK_ANSI_X, .maskCommand)),
            Entry(name: "Undo", symbol: "arrow.uturn.backward", action: key(kVK_ANSI_Z, .maskCommand)),
            Entry(name: "Redo", symbol: "arrow.uturn.forward", action: key(kVK_ANSI_Z, [.maskCommand, .maskShift])),
            Entry(name: "Select All", symbol: "selection.pin.in.out", action: key(kVK_ANSI_A, .maskCommand)),
        ]),
        Group(name: "Tabs and windows", entries: [
            Entry(name: "New Tab", symbol: "plus", action: .newTab),
            Entry(name: "Close Tab", symbol: "xmark", action: .closeTab),
            Entry(name: "Reopen Tab", symbol: "arrow.uturn.backward", action: .reopenTab),
            Entry(name: "Next Tab", symbol: "chevron.right.2", action: .nextTab),
            Entry(name: "Previous Tab", symbol: "chevron.left.2", action: .previousTab),
            Entry(name: "Back", symbol: "chevron.backward", action: .back),
            Entry(name: "Forward", symbol: "chevron.forward", action: .forward),
            Entry(name: "Reload", symbol: "arrow.clockwise", action: .reload),
            Entry(name: "Zoom In", symbol: "plus.magnifyingglass", action: .zoomIn),
            Entry(name: "Zoom Out", symbol: "minus.magnifyingglass", action: .zoomOut),
            Entry(name: "Minimize", symbol: "minus.square", action: key(kVK_ANSI_M, .maskCommand)),
            Entry(name: "Full Screen", symbol: "arrow.up.left.and.arrow.down.right", action: key(kVK_ANSI_F, [.maskCommand, .maskControl])),
            Entry(name: "Switch to Last App", symbol: "arrow.left.arrow.right", action: key(kVK_Tab, .maskCommand)),
        ]),
    ]

    static func entry(for action: Action) -> Entry? {
        groups.lazy.flatMap(\.entries).first { $0.action == action }
    }
}

// MARK: - Event posting

/// Posts keyboard and media events, tagged so our own event tap can tell them from real key presses.
enum SyntheticEvents {
    static let marker: Int64 = 0x7472_6163_6B79 // "tracky"

    static func isSynthetic(_ event: CGEvent) -> Bool {
        event.getIntegerValueField(.eventSourceUserData) == marker
    }

    static func postKey(_ combo: KeyCombo) {
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(combo.key), keyDown: down) else { continue }
            // Explicit flags: the physically held trigger key must not leak into the shortcut.
            event.flags = combo.flags
            event.setIntegerValueField(.eventSourceUserData, value: marker)
            event.post(tap: .cghidEventTap)
        }
    }

    /// Types `text` as Unicode, independent of the keyboard layout.
    static func typeText(_ text: String) {
        let source = CGEventSource(stateID: .privateState)
        for chunk in Array(text.utf16).chunked(20) {
            for down in [true, false] {
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else { continue }
                event.flags = []
                chunk.withUnsafeBufferPointer { event.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: $0.baseAddress) }
                event.setIntegerValueField(.eventSourceUserData, value: marker)
                event.post(tap: .cghidEventTap)
            }
        }
    }

    static func postMediaKey(_ key: MediaKey) {
        for down in [true, false] {
            let state = down ? 0xA : 0xB
            let event = NSEvent.otherEvent(with: .systemDefined, location: .zero,
                                           modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state) << 8),
                                           timestamp: 0, windowNumber: 0, context: nil,
                                           subtype: 8, data1: (key.rawValue << 16) | (state << 8), data2: -1)
            guard let cgEvent = event?.cgEvent else { continue }
            cgEvent.setIntegerValueField(.eventSourceUserData, value: marker)
            cgEvent.post(tap: .cghidEventTap)
        }
    }
}

/// Runs AppleScript on one background queue, compiling each script once.
enum ScriptRunner {
    private static let queue = DispatchQueue(label: "app.trackpad2.applescript")
    private static var compiled: [String: NSAppleScript] = [:]

    /// Runs `source`; `completion` gets the result, or the AppleScript error number, on the main thread.
    static func run(_ source: String, completion: ((Result<NSAppleEventDescriptor, ScriptError>) -> Void)? = nil) {
        queue.async {
            let script = compiled[source] ?? {
                let s = NSAppleScript(source: source)!
                compiled[source] = s
                return s
            }()
            var error: NSDictionary?
            let output = script.executeAndReturnError(&error)
            let result: Result<NSAppleEventDescriptor, ScriptError>
            if let error {
                log.error("AppleScript failed: \(error, privacy: .public)")
                result = .failure(ScriptError(code: error[NSAppleScript.errorNumber] as? Int ?? 0))
            } else {
                result = .success(output)
            }
            if let completion { DispatchQueue.main.async { completion(result) } }
        }
    }
}

struct ScriptError: Error, Equatable {
    let code: Int
}

private extension Array {
    func chunked(_ size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}
