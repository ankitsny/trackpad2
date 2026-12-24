import AppKit
import Carbon.HIToolbox

/// A key press with modifiers, sent to the frontmost app.
struct KeyCombo: Equatable {
    let key: Int
    let flags: CGEventFlags

    init(_ key: Int, _ flags: CGEventFlags = []) {
        self.key = key
        self.flags = flags
    }
}

/// Media keys, values from NX_KEYTYPE_* in IOKit/hidsystem/ev_keymap.h.
enum MediaKey: Int {
    case mute = 7
    case playPause = 16
    case next = 17
    case previous = 18
}

/// Something a button or slider step does.
enum Action: Equatable {
    case media(MediaKey)
    case key(KeyCombo)
    /// AppleScript source, run off the main thread. macOS asks for Automation permission once per target app.
    case appleScript(String)
    case openApp(path: String, arguments: [String] = [])

    func perform() {
        switch self {
        case .media(let key): SyntheticEvents.postMediaKey(key)
        case .key(let combo): SyntheticEvents.postKey(combo)
        case .appleScript(let source): ScriptRunner.run(source)
        case .openApp(let path, let arguments):
            let config = NSWorkspace.OpenConfiguration()
            config.arguments = arguments
            config.activates = false
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: config)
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
    private static let queue = DispatchQueue(label: "app.tracky.applescript")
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
