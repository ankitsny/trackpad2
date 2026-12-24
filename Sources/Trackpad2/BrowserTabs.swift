import AppKit
import Carbon

struct BrowserTab: Equatable {
    let title: String
    let url: String

    var host: String {
        let host = URL(string: url)?.host ?? ""
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

/// A scriptable browser and the AppleScript dialect it speaks.
struct Browser: Hashable, Codable {
    enum Dialect: String, Codable, Hashable { case chromium, safari }

    /// Name used in `tell application "…"`.
    let appName: String
    let bundleID: String
    let dialect: Dialect

    static let safari = Browser(appName: "Safari", bundleID: "com.apple.Safari", dialect: .safari)
    static let edge = Browser(appName: "Microsoft Edge", bundleID: "com.microsoft.edgemac", dialect: .chromium)
    static let chrome = Browser(appName: "Google Chrome", bundleID: "com.google.Chrome", dialect: .chromium)
    static let brave = Browser(appName: "Brave Browser", bundleID: "com.brave.Browser", dialect: .chromium)

    static let all = [safari, edge, chrome, brave]
    static func forApp(_ bundleID: String) -> Browser? { all.first { $0.bundleID == bundleID } }

    /// Returns {titles, urls, activeIndex} for the front window, or {{}, {}, 0} without one.
    var listScript: String {
        let (titles, current) = dialect == .safari
            ? ("name of every tab of w", "index of current tab of w")
            : ("title of every tab of w", "active tab index of w")
        return """
        tell application "\(appName)"
            if (count of windows) = 0 then return {{}, {}, 0}
            set w to front window
            return {\(titles), URL of every tab of w, \(current)}
        end tell
        """
    }

    /// Switches the front window to the tab at `index` (1-based).
    func selectScript(index: Int) -> String {
        dialect == .safari
            ? "tell application \"\(appName)\" to set current tab of front window to tab \(index) of front window"
            : "tell application \"\(appName)\" to set active tab index of front window to \(index)"
    }
}

/// Result of reading a browser's tabs.
enum TabList: Equatable {
    case loading
    /// Tabs of the front window and the index (0-based) of the one showing.
    case loaded(tabs: [BrowserTab], active: Int)
    /// macOS has not allowed Trackpad2 to control this browser yet.
    case needsPermission
    case failed
}

enum BrowserTabs {

    /// Reads the front window's tabs. The first time a browser refuses, asks macOS to show
    /// its Automation prompt and retries once the user answers, so every browser behaves the same.
    static func fetch(_ browser: Browser, completion: @escaping (TabList) -> Void) {
        ScriptRunner.run(browser.listScript) { result in
            switch result {
            case .success(let descriptor):
                completion(parse(descriptor))
            case .failure(let error) where error.code == Automation.notPermitted:
                completion(.needsPermission)
                requestPermission(browser) { granted in
                    if granted { fetch(browser, completion: completion) }
                }
            case .failure:
                completion(.failed)
            }
        }
    }

    static func requestPermission(_ browser: Browser, completion: @escaping (Bool) -> Void) {
        Automation.request(bundleID: browser.bundleID, name: browser.appName, completion: completion)
    }

    static func openAutomationSettings() { Automation.openSettings() }

    static func select(_ browser: Browser, index: Int) {
        ScriptRunner.run(browser.selectScript(index: index + 1))
    }

    static func parse(_ descriptor: NSAppleEventDescriptor) -> TabList {
        guard descriptor.numberOfItems == 3,
              let titles = descriptor.atIndex(1), let urls = descriptor.atIndex(2),
              let active = descriptor.atIndex(3) else { return .failed }
        let count = min(titles.numberOfItems, urls.numberOfItems)
        let tabs = (0..<count).map { i in
            BrowserTab(title: titles.atIndex(i + 1)?.stringValue ?? "",
                       url: urls.atIndex(i + 1)?.stringValue ?? "")
        }
        return .loaded(tabs: tabs, active: max(0, min(Int(active.int32Value) - 1, tabs.count - 1)))
    }
}

/// macOS's Automation permission: whether Trackpad2 may send Apple events to another app.
enum Automation {
    /// errAEEventNotPermitted: the user hasn't allowed (or has refused) Automation for this app.
    static let notPermitted = -1743
    private static let queue = DispatchQueue(label: "app.trackpad2.automation-permission")

    /// Shows macOS's "Trackpad2 wants to control …" prompt if it hasn't been answered yet.
    /// Blocks until the user answers, so it runs on its own queue; `completion` runs on the main thread.
    static func request(bundleID: String, name: String, ask: Bool = true, completion: @escaping (Bool) -> Void) {
        queue.async {
            let status = determine(bundleID: bundleID, ask: ask)
            log.info("automation permission for \(name, privacy: .public): \(status)")
            DispatchQueue.main.async { completion(status == noErr) }
        }
    }

    /// noErr when allowed; errAEEventWouldRequireUserConsent when not asked yet; -1743 when refused;
    /// procNotFound when the app isn't running (macOS can only answer for running apps).
    static func determine(bundleID: String, ask: Bool) -> OSStatus {
        var target = AEAddressDesc()
        return bundleID.withCString { id in
            guard AECreateDesc(DescType(typeApplicationBundleID), id, strlen(id), &target) == noErr else { return OSStatus(paramErr) }
            defer { AEDisposeDesc(&target) }
            return AEDeterminePermissionToAutomateTarget(&target, AEEventClass(typeWildCard), AEEventID(typeWildCard), ask)
        }
    }

    /// Where the user turns Automation back on after refusing it.
    static func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
    }
}
