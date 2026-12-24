import Carbon.HIToolbox

/// Built-in layouts: one for everywhere, plus ready-made ones for specific apps.
/// These are the starting point; the user's edited copy lives in `LayoutStore`.
enum Layouts {
    static func layout(forApp bundleID: String?) -> Layout {
        bundleID.flatMap { byApp[$0] } ?? everywhere
    }

    private static func b(_ title: String, _ symbol: String, _ action: Action) -> PadButton {
        PadButton(title: title, symbol: symbol, action: action)
    }

    private static func key(_ code: Int, _ flags: CGEventFlags = []) -> Action { .key(KeyCombo(code, flags)) }

    private static let playback = [
        b("Previous", "backward.fill", .media(.previous)),
        b("Play", "playpause.fill", .media(.playPause)),
        b("Next", "forward.fill", .media(.next)),
    ]

    static let everywhere = Layout(
        name: "Everywhere", bundleID: nil,
        buttons: playback + [
            b("Spaces", "rectangle.3.group", .missionControl),
            b("Desktop", "menubar.dock.rectangle", .showDesktop),
        ])

    // MARK: Browsers

    private static let browserButtons = [
        b("Back", "chevron.backward", .back),
        b("Forward", "chevron.forward", .forward),
        b("Reload", "arrow.clockwise", .reload),
        b("New Tab", "plus", .newTab),
        b("Close", "xmark", .closeTab),
        b("Reopen", "arrow.uturn.backward", .reopenTab),
    ]

    static func browser(_ name: String, _ browser: Browser) -> Layout {
        Layout(name: name, bundleID: browser.bundleID, buttons: browserButtons, center: .tabs(browser))
    }

    static let safari = browser("Safari", .safari)
    static let edge = browser("Edge", .edge)
    static let chrome = browser("Chrome", .chrome)
    static let brave = browser("Brave", .brave)

    // MARK: Music players

    static let spotify = Layout(
        name: "Spotify", bundleID: Player.spotify.bundleID,
        buttons: playback + [
            b("Like", "heart", key(kVK_ANSI_B, [.maskAlternate, .maskShift])),
            b("Shuffle", "shuffle", .appleScript("tell application \"Spotify\" to set shuffling to not shuffling")),
            b("Repeat", "repeat", .appleScript("tell application \"Spotify\" to set repeating to not repeating")),
        ],
        center: .nowPlaying(.spotify))

    static let music = Layout(
        name: "Music", bundleID: Player.music.bundleID,
        buttons: playback + [
            b("Favorite", "star",
              .appleScript("tell application \"Music\" to set favorited of current track to not (favorited of current track)")),
            b("Shuffle", "shuffle", .appleScript("tell application \"Music\" to set shuffle enabled to not shuffle enabled")),
        ],
        center: .nowPlaying(.music))

    // MARK: Work apps

    static let zoom = Layout(name: "Zoom", bundleID: "us.zoom.xos", buttons: [
        b("Mute", "mic.slash.fill", key(kVK_ANSI_A, [.maskCommand, .maskShift])),
        b("Video", "video.slash.fill", key(kVK_ANSI_V, [.maskCommand, .maskShift])),
        b("Share", "rectangle.on.rectangle", key(kVK_ANSI_S, [.maskCommand, .maskShift])),
        b("Chat", "bubble.left.fill", key(kVK_ANSI_H, [.maskCommand, .maskShift])),
        b("Leave", "phone.down.fill", key(kVK_ANSI_W, .maskCommand)),
    ])

    static let teams = Layout(name: "Teams", bundleID: "com.microsoft.teams2", buttons: [
        b("Mute", "mic.slash.fill", key(kVK_ANSI_M, [.maskCommand, .maskShift])),
        b("Video", "video.slash.fill", key(kVK_ANSI_O, [.maskCommand, .maskShift])),
        b("Raise Hand", "hand.raised.fill", key(kVK_ANSI_K, [.maskCommand, .maskShift])),
        b("Leave", "phone.down.fill", key(kVK_ANSI_H, [.maskCommand, .maskShift])),
    ])

    static let slack = Layout(name: "Slack", bundleID: "com.tinyspeck.slackmacgap", buttons: [
        b("Back", "chevron.backward", .back),
        b("Forward", "chevron.forward", .forward),
        b("Jump", "magnifyingglass", key(kVK_ANSI_K, .maskCommand)),
        b("Unreads", "tray.full", key(kVK_ANSI_A, [.maskCommand, .maskShift])),
        b("Threads", "bubble.left.and.bubble.right", key(kVK_ANSI_T, [.maskCommand, .maskShift])),
        b("Mentions", "at", key(kVK_ANSI_M, [.maskCommand, .maskShift])),
    ])

    static let vsCode = Layout(name: "VS Code", bundleID: "com.microsoft.VSCode", buttons: [
        b("Commands", "command", key(kVK_ANSI_P, [.maskCommand, .maskShift])),
        b("Open File", "doc.text.magnifyingglass", key(kVK_ANSI_P, .maskCommand)),
        b("Terminal", "terminal", key(kVK_ANSI_Grave, .maskControl)),
        b("Sidebar", "sidebar.left", key(kVK_ANSI_B, .maskCommand)),
        b("Back", "chevron.backward", key(kVK_ANSI_Minus, .maskControl)),
        b("Forward", "chevron.forward", key(kVK_ANSI_Minus, [.maskControl, .maskShift])),
    ])

    static let xcode = Layout(name: "Xcode", bundleID: "com.apple.dt.Xcode", buttons: [
        b("Run", "play.fill", key(kVK_ANSI_R, .maskCommand)),
        b("Stop", "stop.fill", key(kVK_ANSI_Period, .maskCommand)),
        b("Build", "hammer.fill", key(kVK_ANSI_B, .maskCommand)),
        b("Test", "checkmark.diamond", key(kVK_ANSI_U, .maskCommand)),
        b("Clean", "trash", key(kVK_ANSI_K, [.maskCommand, .maskShift])),
        b("Open Quickly", "magnifyingglass", key(kVK_ANSI_O, [.maskCommand, .maskShift])),
    ])

    static let terminal = Layout(name: "Terminal", bundleID: "com.apple.Terminal", buttons: [
        b("New Tab", "plus", key(kVK_ANSI_T, .maskCommand)),
        b("Previous", "chevron.left.2", key(kVK_ANSI_LeftBracket, [.maskCommand, .maskShift])),
        b("Next", "chevron.right.2", key(kVK_ANSI_RightBracket, [.maskCommand, .maskShift])),
        b("Clear", "clear", key(kVK_ANSI_K, .maskCommand)),
        b("Interrupt", "xmark.octagon", key(kVK_ANSI_C, .maskControl)),
        b("Close", "xmark", key(kVK_ANSI_W, .maskCommand)),
    ])

    // MARK: Apple apps

    static let finder = Layout(name: "Finder", bundleID: "com.apple.finder", buttons: [
        b("Back", "chevron.backward", .back),
        b("Forward", "chevron.forward", .forward),
        b("Up", "arrow.up", key(kVK_UpArrow, .maskCommand)),
        b("New Folder", "folder.badge.plus", key(kVK_ANSI_N, [.maskCommand, .maskShift])),
        b("Quick Look", "eye", key(kVK_Space)),
        b("Info", "info.circle", key(kVK_ANSI_I, .maskCommand)),
    ])

    static let preview = Layout(name: "Preview", bundleID: "com.apple.Preview", buttons: [
        b("Previous", "chevron.up", key(kVK_PageUp)),
        b("Next", "chevron.down", key(kVK_PageDown)),
        b("Zoom In", "plus.magnifyingglass", .zoomIn),
        b("Zoom Out", "minus.magnifyingglass", .zoomOut),
        b("Actual Size", "1.magnifyingglass", key(kVK_ANSI_0, .maskCommand)),
        b("Rotate", "rotate.right", key(kVK_ANSI_R, .maskCommand)),
    ])

    /// Every built-in app layout, in the order the settings window lists them.
    static let all = [safari, edge, chrome, brave, spotify, music, zoom, teams, slack, vsCode, xcode, terminal, finder, preview]
    static let defaults = [everywhere] + all
    private static let byApp = Dictionary(uniqueKeysWithValues: all.map { ($0.bundleID!, $0) })

    /// A starting point for an app without a built-in layout.
    static func new(forApp bundleID: String, name: String) -> Layout {
        if let built = byApp[bundleID] { return built }
        let center: Center = Browser.forApp(bundleID).map { .tabs($0) } ?? Player.forApp(bundleID).map { .nowPlaying($0) } ?? .draw
        return Layout(name: name, bundleID: bundleID, buttons: everywhere.buttons, center: center)
    }
}
