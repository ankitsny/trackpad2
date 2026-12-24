import AppKit
import ApplicationServices
import Combine
import os

let log = Logger(subsystem: "app.tracky", category: "pad")

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let controller = PadController()
    private let interceptor = EventInterceptor()
    private lazy var overlay = OverlayWindow(controller: controller)
    private var statusItem: NSStatusItem!
    private var permissionTimer: Timer?
    private let settings = AppSettings.shared
    private let store = LayoutStore.shared
    private let updater = Updater()
    private let windows = Windows()
    private let bridge = WebBridge()
    /// The trackpad touched last, which the website's haptics play on.
    private var lastDevice = 0
    private var observers: [AnyCancellable] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        setUpStatusItem()
        interceptor.trigger = settings.trigger
        observers.append(settings.$trigger.sink { [weak self] trigger in
            self?.interceptor.trigger = trigger
            self?.rebuildMenu()
        })
        updater.onChange = { [weak self] _ in self?.rebuildMenu() }

        guard let devices = TouchInput.start({ [weak self, controller] device, touches in
            if !touches.isEmpty { self?.lastDevice = device }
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
                let layout = store.layout(forApp: app)
                log.info("layout \(layout.name, privacy: .public) for \(app ?? "-", privacy: .public)")
                overlay.position()
                controller.activate(with: layout)
            } else {
                controller.deactivate()
            }
        }

        bridge.onHaptic = { [weak self] kind in
            guard let self else { return }
            switch kind {
            case .detent: Haptics.detent(device: lastDevice, settings.haptics)
            case .fire: Haptics.fire(device: lastDevice, settings.haptics)
            }
        }
        bridge.onDemoHeartbeat = { [weak self] in
            self?.interceptor.pausedUntil = Date().addingTimeInterval(WebBridge.pauseWindow)
        }
        observers.append(settings.$webHaptics.sink { [weak self] on in
            guard let self else { return }
            if on { bridge.start() } else { bridge.stop(); interceptor.pausedUntil = .distantPast }
        })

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
            ExternalDisplays.reset()
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { _ in ExternalDisplays.reset() }

        if !settings.onboarded { showOnboarding() }
        updater.checkIfDue(settings)
        Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.updater.checkIfDue(self.settings)
        }
    }

    private func startInterceptor() -> Bool {
        let ok = interceptor.start()
        log.info("event tap \(ok ? "running" : "waiting for Accessibility permission", privacy: .public)")
        rebuildMenu()
        return ok
    }

    func applicationWillTerminate(_ notification: Notification) {
        bridge.stop()
        interceptor.shutdown()
        TouchInput.stop()
    }

    // MARK: Menu bar

    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "hand.point.up.left", accessibilityDescription: "Trackpad2")
        rebuildMenu()
    }

    private func rebuildMenu() {
        let menu = NSMenu()
        if interceptor.isRunning {
            menu.addItem(disabled("Hold \(settings.trigger.display) to use the pad"))
        } else {
            menu.addItem(disabled("Needs \(ControlPermission.name) permission"))
            menu.addItem(item("Open Privacy & Security…", #selector(openPrivacySettings)))
        }
        if case .available(let release) = updater.state {
            menu.addItem(item("Install Trackpad2 \(release.version)…", #selector(installUpdate)))
        }
        menu.addItem(.separator())
        menu.addItem(item("Settings…", #selector(showSettings), key: ","))
        let login = item("Launch at Login", #selector(toggleLoginItem))
        login.state = LoginItem.isEnabled ? .on : .off
        menu.addItem(login)
        menu.addItem(item("Check for Updates…", #selector(checkForUpdates)))
        menu.addItem(item("Welcome & Permissions…", #selector(showOnboarding)))
        menu.addItem(.separator())
        menu.addItem(item("About Trackpad2 \(Updater.currentVersion)", #selector(openWebsite)))
        menu.addItem(NSMenuItem(title: "Quit Trackpad2", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func showSettings() {
        windows.show("settings", title: "Trackpad2 Settings", size: NSSize(width: 720, height: 560)) {
            SettingsView(settings: settings, store: store, updater: updater)
        }
    }

    @objc private func showOnboarding() {
        windows.show("onboarding", title: "Welcome to Trackpad2", size: NSSize(width: 520, height: 420)) {
            OnboardingView(settings: settings) { [weak self] in
                self?.settings.onboarded = true
                self?.windows.close("onboarding")
            }
        }
    }

    @objc private func toggleLoginItem() {
        if let error = LoginItem.set(!LoginItem.isEnabled) {
            let alert = NSAlert()
            alert.messageText = "Couldn't change Launch at Login"
            alert.informativeText = error
            alert.runModal()
        }
        rebuildMenu()
    }

    @objc private func checkForUpdates() {
        updater.check()
        showSettings()
    }

    @objc private func installUpdate() {
        if case .available(let release) = updater.state { updater.install(release) }
    }

    @objc private func openWebsite() {
        NSWorkspace.shared.open(URL(string: "https://ankitsny.github.io/trackpad2/")!)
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
        alert.messageText = "Trackpad2 can't start"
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
