import AppKit
import ScreenCaptureKit

/// Page previews for the tab carousel.
///
/// Browsers only draw the tab that is showing, so a tab's preview is captured while it is on screen
/// (when the pad opens, and just after the pad switches to it) and kept for the rest of the session.
/// Previews stay in memory only and are never written to disk.
/// Needs the Screen Recording permission; without it, cards show their monogram instead. Main thread only.
final class TabSnapshots {
    private let cache = NSCache<NSString, NSImage>()
    private var inFlight: Set<String> = []

    init() {
        cache.countLimit = 60
    }

    func image(for url: String) -> NSImage? {
        cache.object(forKey: url as NSString)
    }

    /// Captures the browser's front window, which is showing `url`, and calls `completion` with the preview.
    func capture(_ browser: Browser, url: String, after delay: Duration = .zero,
                 completion: @escaping () -> Void) {
        guard !url.isEmpty, CGPreflightScreenCaptureAccess(), !inFlight.contains(url),
              let pid = NSRunningApplication.runningApplications(withBundleIdentifier: browser.bundleID).first?.processIdentifier
        else { return }
        inFlight.insert(url)
        Task { @MainActor in
            defer { self.inFlight.remove(url) }
            try? await Task.sleep(for: delay)
            guard let image = await Self.captureFrontWindow(pid: pid, toolbarHeight: browser.toolbarHeight) else { return }
            self.cache.setObject(image, forKey: url as NSString)
            completion()
        }
    }

    /// The process's frontmost normal window, without its toolbar, at preview size.
    private static func captureFrontWindow(pid: pid_t, toolbarHeight: CGFloat) async -> NSImage? {
        // CGWindowList is ordered front to back, which ScreenCaptureKit's list is not.
        let infos = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        guard let frontID = infos.first(where: {
            ($0[kCGWindowOwnerPID as String] as? pid_t) == pid && ($0[kCGWindowLayer as String] as? Int) == 0
        })?[kCGWindowNumber as String] as? CGWindowID,
              let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true),
              let window = content.windows.first(where: { $0.windowID == frontID }),
              window.frame.height > toolbarHeight + 50 else { return nil }

        let config = SCStreamConfiguration()
        let scale: CGFloat = 640 / window.frame.width
        // Capture only the page, below the tab strip and toolbar.
        config.sourceRect = CGRect(x: 0, y: toolbarHeight, width: window.frame.width, height: window.frame.height - toolbarHeight)
        config.width = Int(window.frame.width * scale)
        config.height = Int((window.frame.height - toolbarHeight) * scale)
        config.showsCursor = false
        guard let cgImage = try? await SCScreenshotManager.captureImage(
            contentFilter: SCContentFilter(desktopIndependentWindow: window), configuration: config) else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }
}

private extension Browser {
    /// Height of the tab strip and toolbar above the page, in points, for a default window.
    var toolbarHeight: CGFloat {
        switch dialect {
        case .chromium: return 86
        case .safari: return 52
        }
    }
}

#if DEBUG
extension TabSnapshots {
    /// Stores a preview directly, for rendering tests.
    func insert(_ image: NSImage, for url: String) {
        cache.setObject(image, forKey: url as NSString)
    }

    /// Captures without caching, for tests.
    static func testCapture(_ browser: Browser) async -> NSImage? {
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: browser.bundleID).first?.processIdentifier
        else { return nil }
        return await captureFrontWindow(pid: pid, toolbarHeight: browser.toolbarHeight)
    }
}
#endif
