import Carbon.HIToolbox

/// Built-in layouts: one for everywhere, plus ready-made ones for specific apps.
enum Layouts {
    static func layout(forApp bundleID: String?) -> Layout {
        bundleID.flatMap { byApp[$0] } ?? everywhere
    }

    private static let playback = [
        PadButton(title: "Previous", symbol: "backward.fill", action: .media(.previous)),
        PadButton(title: "Play", symbol: "playpause.fill", action: .media(.playPause)),
        PadButton(title: "Next", symbol: "forward.fill", action: .media(.next)),
    ]

    static let everywhere = Layout(
        name: "Everywhere", bundleID: nil,
        buttons: playback + [
            PadButton(title: "Spaces", symbol: "rectangle.3.group", action: .missionControl),
            PadButton(title: "Desktop", symbol: "menubar.dock.rectangle", action: .showDesktop),
        ])

    // MARK: Browsers

    private static let browserButtons = [
        PadButton(title: "Back", symbol: "chevron.backward", action: .back),
        PadButton(title: "Forward", symbol: "chevron.forward", action: .forward),
        PadButton(title: "Reload", symbol: "arrow.clockwise", action: .reload),
        PadButton(title: "New Tab", symbol: "plus", action: .newTab),
        PadButton(title: "Close", symbol: "xmark", action: .closeTab),
        PadButton(title: "Reopen", symbol: "arrow.uturn.backward", action: .reopenTab),
    ]

    static let safari = Layout(name: "Safari", bundleID: "com.apple.Safari", buttons: browserButtons, center: .tabs(.safari))
    static let edge = Layout(name: "Edge", bundleID: "com.microsoft.edgemac", buttons: browserButtons, center: .tabs(.edge))
    static let chrome = Layout(name: "Chrome", bundleID: "com.google.Chrome", buttons: browserButtons, center: .tabs(.chrome))

    // MARK: Music players

    static let spotify = Layout(
        name: "Spotify", bundleID: "com.spotify.client",
        buttons: playback + [
            PadButton(title: "Like", symbol: "heart", action: .key(KeyCombo(kVK_ANSI_B, [.maskAlternate, .maskShift]))),
            PadButton(title: "Shuffle", symbol: "shuffle",
                      action: .appleScript("tell application \"Spotify\" to set shuffling to not shuffling")),
            PadButton(title: "Repeat", symbol: "repeat",
                      action: .appleScript("tell application \"Spotify\" to set repeating to not repeating")),
        ])

    static let music = Layout(
        name: "Music", bundleID: "com.apple.Music",
        buttons: playback + [
            PadButton(title: "Favorite", symbol: "star",
                      action: .appleScript("tell application \"Music\" to set favorited of current track to not (favorited of current track)")),
            PadButton(title: "Shuffle", symbol: "shuffle",
                      action: .appleScript("tell application \"Music\" to set shuffle enabled to not shuffle enabled")),
        ])

    static let all = [safari, edge, chrome, spotify, music]
    private static let byApp = Dictionary(uniqueKeysWithValues: all.map { ($0.bundleID!, $0) })
}
