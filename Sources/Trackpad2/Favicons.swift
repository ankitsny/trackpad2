import AppKit

/// Site icons for tab cards, fetched from each site's own /favicon.ico. Memory only. Main thread only.
final class Favicons {
    private let cache = NSCache<NSString, NSImage>()
    private var requested: Set<String> = []

    func image(for host: String) -> NSImage? {
        cache.object(forKey: host as NSString)
    }

    /// Loads once per host per session; `completion` runs on the main thread when an icon arrives.
    func load(host: String, completion: @escaping () -> Void) {
        guard !host.isEmpty, !requested.contains(host), Self.isPublic(host),
              let url = URL(string: "https://\(host)/favicon.ico") else { return }
        requested.insert(host)
        var request = URLRequest(url: url, timeoutInterval: 4)
        request.setValue("Trackpad2", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { [weak self] data, response, _ in
            guard let data, data.count < 512_000, (response as? HTTPURLResponse)?.statusCode == 200,
                  let image = NSImage(data: data), image.isValid else { return }
            DispatchQueue.main.async {
                self?.cache.setObject(image, forKey: host as NSString)
                completion()
            }
        }.resume()
    }

    /// Skips local and private hosts, so opening the pad never pokes at your own network.
    static func isPublic(_ host: String) -> Bool {
        let h = host.lowercased()
        if h == "localhost" || h.hasSuffix(".local") || h.hasSuffix(".internal") || !h.contains(".") { return false }
        let parts = h.split(separator: ".").compactMap { Int($0) }
        if parts.count == 4 {
            // An IP address: only public ranges.
            switch (parts[0], parts[1]) {
            case (10, _), (127, _), (169, 254), (192, 168), (0, _): return false
            case (172, 16...31): return false
            default: return true
            }
        }
        return !h.contains(":")
    }
}
