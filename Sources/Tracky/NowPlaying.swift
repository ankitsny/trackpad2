import AppKit

/// A scriptable music player.
struct Player: Hashable, Codable {
    enum Kind: String, Codable { case music, spotify }

    let appName: String
    let bundleID: String
    let kind: Kind

    static let music = Player(appName: "Music", bundleID: "com.apple.Music", kind: .music)
    static let spotify = Player(appName: "Spotify", bundleID: "com.spotify.client", kind: .spotify)

    static let all = [music, spotify]
    static func forApp(_ bundleID: String) -> Player? { all.first { $0.bundleID == bundleID } }

    /// {title, artist, album, position (s), duration (s), playing, artwork URL or ""}, or empty strings when stopped.
    var stateScript: String {
        let duration = kind == .spotify ? "(duration of t) / 1000" : "duration of t"
        let artwork = kind == .spotify ? "artwork url of t" : "\"\""
        return """
        tell application "\(appName)"
            if player state is stopped then return {"", "", "", 0, 0, false, ""}
            set t to current track
            return {name of t, artist of t, album of t, player position, \(duration), (player state is playing), \(artwork)}
        end tell
        """
    }

    /// Music hands out artwork as image data; Spotify gives a URL instead (see `stateScript`).
    var artworkScript: String? {
        kind == .music ? "tell application \"Music\" to try\nreturn raw data of artwork 1 of current track\nend try" : nil
    }

    func seekScript(to seconds: Double) -> String {
        "tell application \"\(appName)\" to set player position to \(String(format: "%.1f", max(0, seconds)))"
    }
}

struct Track: Equatable {
    let title: String
    let artist: String
    let album: String
    let duration: Double
    /// Position when this state was read, and when that was, so the view can run the clock in between.
    let position: Double
    let playing: Bool
    let readAt: Date
    let artworkURL: String

    func position(at date: Date) -> Double {
        guard playing else { return position }
        return min(duration, position + date.timeIntervalSince(readAt))
    }
}

enum NowPlayingState: Equatable {
    case loading
    case nothing
    case playing(Track)
    case needsPermission
    case failed
}

/// Reads and controls what a player is playing, with artwork cached by track.
final class NowPlaying {
    private var artwork: (key: String, image: NSImage?)?

    func artwork(for track: Track) -> NSImage? {
        artwork?.key == Self.key(track) ? artwork?.image : nil
    }

    func fetch(_ player: Player, completion: @escaping (NowPlayingState) -> Void) {
        ScriptRunner.run(player.stateScript) { [weak self] result in
            switch result {
            case .success(let descriptor):
                let state = Self.parse(descriptor)
                completion(state)
                if case .playing(let track) = state { self?.loadArtwork(player, track: track, completion: { completion(state) }) }
            case .failure(let error) where error.code == Automation.notPermitted:
                completion(.needsPermission)
                Automation.request(bundleID: player.bundleID, name: player.appName) { [weak self] granted in
                    if granted { self?.fetch(player, completion: completion) }
                }
            case .failure:
                completion(.failed)
            }
        }
    }

    func seek(_ player: Player, to seconds: Double) {
        ScriptRunner.run(player.seekScript(to: seconds))
    }

    static func parse(_ d: NSAppleEventDescriptor) -> NowPlayingState {
        guard d.numberOfItems == 7 else { return .failed }
        let title = d.atIndex(1)?.stringValue ?? ""
        guard !title.isEmpty else { return .nothing }
        return .playing(Track(title: title,
                              artist: d.atIndex(2)?.stringValue ?? "",
                              album: d.atIndex(3)?.stringValue ?? "",
                              duration: max(0, d.atIndex(5)?.doubleValue ?? 0),
                              position: max(0, d.atIndex(4)?.doubleValue ?? 0),
                              playing: d.atIndex(6)?.booleanValue ?? false,
                              readAt: Date(),
                              artworkURL: d.atIndex(7)?.stringValue ?? ""))
    }

    private static func key(_ track: Track) -> String { "\(track.title)\u{1}\(track.artist)\u{1}\(track.album)" }

    /// Loads artwork once per track; `completion` runs on the main thread when a new image arrives.
    private func loadArtwork(_ player: Player, track: Track, completion: @escaping () -> Void) {
        let key = Self.key(track)
        guard artwork?.key != key else { return }
        artwork = (key, nil)
        if let script = player.artworkScript {
            ScriptRunner.run(script) { [weak self] result in
                guard case .success(let d) = result, self?.artwork?.key == key, let image = NSImage(data: d.data) else { return }
                self?.artwork = (key, image)
                completion()
            }
        } else if let url = URL(string: track.artworkURL), url.scheme == "https" {
            URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
                guard let data, let image = NSImage(data: data) else { return }
                DispatchQueue.main.async {
                    guard self?.artwork?.key == key else { return }
                    self?.artwork = (key, image)
                    completion()
                }
            }.resume()
        }
    }
}
