import AppKit

/// Checks GitHub for a newer release and installs it in place.
///
/// Every release is signed with the same certificate, and the download must be signed by it too
/// (checked against this app's own designated requirement) before it replaces the running app,
/// so permissions carry over and a tampered download is refused.
final class Updater {
    static let repo = "ankitsny/trackpad2"

    struct Release: Equatable {
        let version: String
        let notesURL: URL
        let zipURL: URL
    }

    enum State: Equatable {
        case idle, checking, upToDate, available(Release), installing, failed(String)
    }

    private(set) var state: State = .idle {
        didSet { onChange?(state) }
    }
    var onChange: ((State) -> Void)?

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0-dev"
    }

    /// Background check at most once a day. Development builds never check.
    func checkIfDue(_ settings: AppSettings) {
        guard settings.checkForUpdates, !Self.currentVersion.hasSuffix("-dev"),
              Date().timeIntervalSince(settings.lastUpdateCheck ?? .distantPast) > 86_400 else { return }
        settings.lastUpdateCheck = Date()
        check()
    }

    func check() {
        state = .checking
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repo)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: request) { [weak self] data, _, error in
            let result: State
            if let data, let release = Self.parseRelease(data) {
                result = Self.isNewer(release.version, than: Self.currentVersion) ? .available(release) : .upToDate
            } else {
                result = .failed(error?.localizedDescription ?? "Couldn't read the latest release.")
            }
            DispatchQueue.main.async { self?.state = result }
        }.resume()
    }

    static func parseRelease(_ data: Data) -> Release? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let page = (json["html_url"] as? String).flatMap(URL.init(string:)),
              let assets = json["assets"] as? [[String: Any]],
              let zip = assets.first(where: { $0["name"] as? String == "Trackpad2.zip" })?["browser_download_url"] as? String,
              let zipURL = URL(string: zip), zipURL.host == "github.com" else { return nil }
        return Release(version: tag.hasPrefix("v") ? String(tag.dropFirst()) : tag, notesURL: page, zipURL: zipURL)
    }

    /// Numeric comparison of dotted versions: 0.1.10 is newer than 0.1.9.
    static func isNewer(_ a: String, than b: String) -> Bool {
        let parse = { (v: String) in v.split(separator: "-")[0].split(separator: ".").map { Int($0) ?? 0 } }
        let x = parse(a), y = parse(b)
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    /// Downloads, verifies and swaps in the new version, then relaunches.
    func install(_ release: Release) {
        let current = Bundle.main.bundleURL
        guard current.pathExtension == "app" else { return fail("Updates install into Trackpad2.app; this copy isn't one.") }
        state = .installing
        URLSession.shared.downloadTask(with: release.zipURL) { [weak self] file, _, error in
            guard let self else { return }
            guard let file else { return self.fail(error?.localizedDescription ?? "Download failed.") }
            do {
                let staging = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                                          appropriateFor: current, create: true)
                try Self.run("/usr/bin/ditto", ["-x", "-k", file.path, staging.path])
                let downloaded = staging.appendingPathComponent("Trackpad2.app")
                try Self.verifySameSigner(downloaded, as: current)
                _ = try FileManager.default.replaceItemAt(current, withItemAt: downloaded)
                DispatchQueue.main.async { Self.relaunch(current) }
            } catch {
                self.fail(error.localizedDescription)
            }
        }.resume()
    }

    private func fail(_ message: String) {
        log.error("update failed: \(message, privacy: .public)")
        DispatchQueue.main.async { self.state = .failed(message) }
    }

    /// The download must satisfy this app's own designated requirement: same bundle ID, same certificate.
    static func verifySameSigner(_ candidate: URL, as current: URL) throws {
        var currentCode: SecStaticCode?, candidateCode: SecStaticCode?, requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(current as CFURL, [], &currentCode) == errSecSuccess, let currentCode,
              SecCodeCopyDesignatedRequirement(currentCode, [], &requirement) == errSecSuccess, let requirement,
              SecStaticCodeCreateWithPath(candidate as CFURL, [], &candidateCode) == errSecSuccess, let candidateCode
        else { throw UpdateError("Couldn't read code signatures.") }
        let status = SecStaticCodeCheckValidity(candidateCode, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate),
                                                requirement)
        guard status == errSecSuccess else { throw UpdateError("The download isn't signed by Trackpad2's certificate (\(status)).") }
    }

    private static func run(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw UpdateError("\(tool) failed (\(process.terminationStatus)).") }
    }

    private static func relaunch(_ app: URL) {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: app, configuration: config) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}

struct UpdateError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
