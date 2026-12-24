import AppKit
import ApplicationServices
import os

let log = Logger(subsystem: "app.tracky", category: "pad")

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let controller = PadController()
    private let interceptor = EventInterceptor()
    private lazy var overlay = OverlayWindow(controller: controller)
    private var statusItem: NSStatusItem!
    private var permissionTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setUpStatusItem()

        guard let devices = TouchInput.start({ [controller] device, touches in
            controller.handle(device: device, touches: touches)
        }) else {
            fail("MultitouchSupport could not be loaded on this macOS version.")
            return
        }
        log.info("trackpads found: \(devices)")

        interceptor.onClick = { [controller] in controller.click() }
        interceptor.onActiveChange = { [weak self] active in
            guard let self else { return }
            log.info("pad \(active ? "on" : "off", privacy: .public)")
            if active {
                let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
                let layout = Layouts.layout(forApp: app)
                log.info("layout \(layout.name, privacy: .public) for \(app ?? "-", privacy: .public)")
                overlay.position()
                controller.activate(with: layout)
            } else {
                controller.deactivate()
            }
        }

        if !startInterceptor() {
            // Ask macOS to show its permission prompt, then retry until the user allows it.
            AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
            permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
                if self?.startInterceptor() == true { timer.invalidate() }
            }
        }

        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
                                                          object: nil, queue: .main) { _ in
            TouchInput.restart()
        }
    }

    private func startInterceptor() -> Bool {
        let ok = interceptor.start()
        log.info("event tap \(ok ? "running" : "waiting for Accessibility permission", privacy: .public)")
        rebuildMenu()
        return ok
    }

    func applicationWillTerminate(_ notification: Notification) {
        interceptor.shutdown()
        TouchInput.stop()
    }

    // MARK: Menu bar

    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "hand.point.up.left", accessibilityDescription: "Tracky")
        rebuildMenu()
    }

    private func rebuildMenu() {
        let menu = NSMenu()
        if interceptor.isRunning {
            menu.addItem(disabled("Hold Right ⌘ to use the pad"))
        } else {
            menu.addItem(disabled("Needs Accessibility permission"))
            menu.addItem(NSMenuItem(title: "Open Privacy & Security…", action: #selector(openPrivacySettings), keyEquivalent: ""))
        }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Tracky", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        menu.items.forEach { if $0.action == #selector(openPrivacySettings) { $0.target = self } }
        statusItem.menu = menu
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    @objc private func openPrivacySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    private func fail(_ message: String) {
        log.error("\(message, privacy: .public)")
        let alert = NSAlert()
        alert.messageText = "Tracky can't start"
        alert.informativeText = message
        alert.runModal()
        NSApp.terminate(nil)
    }
}

// Restore normal pointer behaviour if the process is stopped while the pad is active.
for sig in [SIGINT, SIGTERM] {
    signal(sig) { _ in
        CGAssociateMouseAndMouseCursorPosition(1)
        exit(0)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory) // menu bar only, no Dock icon
app.run()
