import AppKit
import SwiftUI
import XCTest
@testable import Trackpad2

/// Renders the screenshots and video frames used by the README and the website.
/// Skipped unless TRACKY_DOCS_MEDIA names an output folder; run it through `scripts/docs-media.sh`.
/// Draws the real overlay in a real window, so blur and materials look exactly as on screen.
final class DocsMediaTests: XCTestCase {
    private var output: URL!
    private var backdrop: NSWindow!
    private var window: NSWindow!
    private var controller: PadController!

    private let size = OverlayWindow.size
    private let fps = 30.0

    private let tabs = [
        ("Weekly planning", "https://notes.example.com/weekly"),
        ("Design review", "https://design.example.org/review"),
        ("Recipes · Pasta", "https://recipes.example.net/pasta"),
        ("Weather", "https://weather.example.com"),
        ("Trail maps", "https://maps.example.org/trails"),
        ("Photo library", "https://photos.example.com"),
        ("Reading list", "https://read.example.net/list"),
        ("Flight status", "https://travel.example.com/flights"),
    ].map { BrowserTab(title: $0.0, url: $0.1) }

    private let levels: [Side: Float] = [.left: 0.62, .right: 0.4]

    private func track(playing: Bool = true, at position: Double = 74) -> NowPlayingState {
        .playing(Track(title: "Northern Lights", artist: "The Example Ensemble", album: "Field Recordings",
                       duration: 236, position: position, playing: playing, readAt: Date(), artworkURL: ""))
    }

    @MainActor override func setUpWithError() throws {
        guard let path = ProcessInfo.processInfo.environment["TRACKY_DOCS_MEDIA"] else {
            throw XCTSkip("Set TRACKY_DOCS_MEDIA to an output folder to render docs media.")
        }
        output = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        _ = NSApplication.shared

        let frame = NSRect(x: 160, y: 160, width: size.width, height: size.height)
        backdrop = makeWindow(frame: frame, level: .floating)
        backdrop.contentView = NSHostingView(rootView: Backdrop().frame(width: size.width, height: size.height))
        backdrop.orderFrontRegardless()

        controller = PadController()
        window = makeWindow(frame: frame, level: NSWindow.Level(NSWindow.Level.floating.rawValue + 1))
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = NSHostingView(rootView: PadView(controller: controller).frame(width: size.width, height: size.height))
        window.orderFrontRegardless()
        for (i, tab) in tabs.enumerated() { controller.snapshots.insert(Self.fakePage(hue: Double(i) / Double(tabs.count)), for: tab.url) }
    }

    @MainActor override func tearDown() {
        window?.close()
        backdrop?.close()
    }

    // MARK: Screenshots

    @MainActor func testScreenshots() throws {
        let shots: [(String, () -> Void)] = [
            ("everywhere", { self.controller.preview(layout: Layouts.everywhere, levels: self.levels) }),
            ("volume", { self.controller.preview(layout: Layouts.everywhere, levels: [.left: 0.62, .right: 0.55],
                                                  zone: .slider(.right), touch: CGPoint(x: 0.94, y: 0.45)) }),
            ("browser", { self.controller.preview(layout: Layouts.edge, levels: self.levels,
                                                   tabs: .loaded(tabs: self.tabs, active: 3), focus: 3) }),
            ("music", { self.controller.preview(layout: Layouts.music, levels: self.levels, zone: .button(1),
                                                 touch: CGPoint(x: 0.36, y: 0.88), nowPlaying: self.track()) }),
            ("spotify", { self.controller.preview(layout: Layouts.spotify, levels: self.levels, nowPlaying: self.track()) }),
            ("scrub", { self.controller.preview(layout: Layouts.music, levels: self.levels, zone: .center,
                                                 touch: CGPoint(x: 0.6, y: 0.4), nowPlaying: self.track())
                                 self.controller.previewScrub(128) }),
            ("hints", { self.controller.preview(layout: Layouts.everywhere, levels: self.levels, hints: true) }),
            ("zoom", { self.controller.preview(layout: Layouts.zoom, levels: self.levels) }),
            ("vscode", { self.controller.preview(layout: Layouts.vsCode, levels: self.levels) }),
        ]
        for (name, setup) in shots {
            setup()
            settle(0.9)
            try capture().write(to: output.appendingPathComponent("\(name).png"))
        }
    }

    /// The settings window, with the Layouts pane's sample data (built-in layouts, not the user's).
    @MainActor func testSettingsScreenshot() throws {
        // Tests run outside the app bundle, so give the Welcome window the real icon.
        let icon = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Resources/Trackpad2.icns")
        NSApp.applicationIconImage = NSImage(contentsOf: icon)
        let defaults = UserDefaults(suiteName: "tracky-docs-\(UUID())")!
        let settings = AppSettings(defaults: defaults)
        let panes: [(String, AnyView)] = [
            ("settings", AnyView(SettingsView(settings: settings, store: LayoutStore(fileURL: nil, defaults: defaults), updater: Updater()))),
            ("onboarding", AnyView(OnboardingView(settings: settings, onDone: {}))),
        ]
        for (name, view) in panes {
            let w = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 720, height: 560),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.title = name == "settings" ? "Trackpad2 Settings" : "Welcome to Trackpad2"
            w.contentView = NSHostingView(rootView: view)
            if name == "onboarding" { w.setContentSize(w.contentView!.fittingSize) }
            w.level = .floating
            w.orderFrontRegardless()
            settle(1.2)
            let image = try XCTUnwrap(CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(w.windowNumber),
                                                              [.bestResolution]))
            try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                .write(to: output.appendingPathComponent("\(name).png"))
            w.close()
        }
    }

    /// Scrubbing through a track, then tapping to pause.
    @MainActor func testVideoNowPlaying() throws {
        try record("nowplaying", seconds: 5) { t in
            let dragging = t > 0.6 && t < 3.2
            let progress = max(0, min(1, (t - 0.6) / 2.6))
            let x = 0.35 + 0.35 * progress
            self.controller.preview(layout: Layouts.music, levels: self.levels,
                                    zone: dragging ? .center : nil,
                                    touch: dragging ? CGPoint(x: x, y: 0.4) : nil,
                                    nowPlaying: self.track(playing: t < 4, at: t < 3.2 ? 74 : 74 + 0.35 * 120))
            if dragging { self.controller.previewScrub(74 + Double(x - 0.35) * 120) } else { self.controller.previewScrub(nil) }
        }
    }

    // MARK: Videos (frame sequences; scripts/docs-media.sh encodes them)

    /// Rolling the volume wheel, then the brightness wheel.
    @MainActor func testVideoWheels() throws {
        try record("wheels", seconds: 5.5) { t in
            var levels = self.levels
            if t < 2.8 {
                let p = Self.ease(min(1, t / 2.4))
                let y = 0.25 + 0.5 * sin(p * .pi * 1.5) * 0.6 + 0.2
                levels[.right] = Float(0.2 + 0.6 * sin(p * .pi * 0.75))
                self.controller.preview(layout: Layouts.everywhere, levels: levels, zone: .slider(.right),
                                        touch: CGPoint(x: 0.94, y: y))
            } else {
                levels[.right] = Float(0.2 + 0.6 * sin(.pi * 0.75))
                let p = Self.ease(min(1, (t - 2.8) / 2.2))
                levels[.left] = Float(0.62 - 0.4 * sin(p * .pi))
                self.controller.preview(layout: Layouts.everywhere, levels: levels, zone: .slider(.left),
                                        touch: CGPoint(x: 0.06, y: 0.55 - 0.3 * sin(p * .pi)))
            }
        }
    }

    /// Swiping through browser tabs and tapping one.
    @MainActor func testVideoTabs() throws {
        let list = TabList.loaded(tabs: tabs, active: 1)
        var tapped = false
        try record("tabs", seconds: 6) { t in
            switch t {
            case ..<0.6:
                self.controller.preview(layout: Layouts.edge, levels: self.levels, tabs: list, focus: 1)
            case ..<3.4:
                let p = Self.ease((t - 0.6) / 2.8)
                let focus = Float(1 + 5 * p)
                self.controller.preview(layout: Layouts.edge, levels: self.levels, tabs: list, focus: focus,
                                        zone: .center, touch: CGPoint(x: 0.72 - 0.4 * p, y: 0.42))
            case ..<3.9:
                self.controller.preview(layout: Layouts.edge, levels: self.levels, tabs: list, focus: 6)
            default:
                self.controller.preview(layout: Layouts.edge, levels: self.levels,
                                        tabs: .loaded(tabs: self.tabs, active: 6), focus: 6,
                                        zone: t < 4.15 ? .center : nil, touch: t < 4.15 ? CGPoint(x: 0.5, y: 0.42) : nil)
                if !tapped { tapped = true; self.controller.previewRipple(at: CGPoint(x: 0.5, y: 0.42)) }
            }
        }
    }

    /// Pressing playback buttons.
    @MainActor func testVideoButtons() throws {
        let presses: [(start: Double, index: Int, x: CGFloat)] = [(0.5, 1, 0.37), (1.9, 2, 0.55), (3.3, 0, 0.2)]
        var rippled = Set<Int>()
        try record("buttons", seconds: 4.8) { t in
            var zone: Zone?
            var touch: CGPoint?
            var fired: Int?
            for press in presses where t >= press.start && t < press.start + 1.1 {
                let local = t - press.start
                if local < 0.25 {
                    zone = .button(press.index)
                    touch = CGPoint(x: press.x, y: 0.88)
                } else {
                    fired = press.index
                    if !rippled.contains(press.index) {
                        rippled.insert(press.index)
                        self.controller.previewRipple(at: CGPoint(x: press.x, y: 0.88))
                    }
                }
            }
            self.controller.preview(layout: Layouts.music, levels: self.levels, zone: zone, touch: touch, fired: fired)
        }
    }

    /// The pad following the app in front.
    @MainActor func testVideoApps() throws {
        let order = [Layouts.everywhere, Layouts.edge, Layouts.music, Layouts.spotify]
        try record("apps", seconds: 7.2) { t in
            let slot = min(order.count - 1, Int(t / 1.8))
            let local = t - Double(slot) * 1.8
            let layout = order[slot]
            let tabs: TabList = layout.center == .draw ? .loading : .loaded(tabs: self.tabs, active: 3)
            self.controller.preview(layout: layout, levels: self.levels, tabs: tabs, focus: 3,
                                    active: local > 0.25 && local < 1.6)
        }
    }

    // MARK: Helpers

    @MainActor private func record(_ name: String, seconds: Double, scene: (Double) -> Void) throws {
        let folder = output.appendingPathComponent("frames-\(name)")
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        scene(0)
        settle(0.8)
        let count = Int(seconds * fps)
        for frame in 0..<count {
            scene(Double(frame) / fps)
            settle(1 / fps)
            try capture().write(to: folder.appendingPathComponent(String(format: "%04d.png", frame)))
        }
    }

    @MainActor private func settle(_ seconds: Double) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    /// The pad window and everything under it, as the screen composites it.
    @MainActor private func capture() throws -> Data {
        let f = window.frame
        let rect = CGRect(x: f.minX, y: NSScreen.screens[0].frame.height - f.maxY, width: f.width, height: f.height)
        let image = try XCTUnwrap(CGWindowListCreateImage(rect, [.optionOnScreenBelowWindow, .optionIncludingWindow],
                                                          CGWindowID(window.windowNumber), [.bestResolution]))
        return try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    }

    @MainActor private func makeWindow(frame: NSRect, level: NSWindow.Level) -> NSWindow {
        let w = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.level = level
        return w
    }

    private static func ease(_ t: Double) -> Double {
        t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }

    /// A made-up web page: header, text lines and an image block.
    private static func fakePage(hue: Double) -> NSImage {
        NSImage(size: NSSize(width: 640, height: 400), flipped: true) { r in
            NSColor.white.setFill(); r.fill()
            NSColor(hue: hue, saturation: 0.65, brightness: 0.85, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: 640, height: 64).fill()
            NSColor(white: 1, alpha: 0.85).setFill()
            NSBezierPath(roundedRect: NSRect(x: 36, y: 22, width: 160, height: 20), xRadius: 10, yRadius: 10).fill()
            NSColor(white: 0.86, alpha: 1).setFill()
            for i in 0..<8 { NSBezierPath(roundedRect: NSRect(x: 36, y: 100 + i * 32, width: i % 3 == 2 ? 240 : 330, height: 12), xRadius: 6, yRadius: 6).fill() }
            NSColor(hue: hue, saturation: 0.35, brightness: 0.95, alpha: 1).setFill()
            NSBezierPath(roundedRect: NSRect(x: 400, y: 96, width: 204, height: 150), xRadius: 14, yRadius: 14).fill()
            return true
        }
    }
}

/// Colourful stand-in desktop behind the pad.
private struct Backdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.98, green: 0.55, blue: 0.3), Color(red: 0.85, green: 0.25, blue: 0.55),
                                    Color(red: 0.45, green: 0.3, blue: 0.85), Color(red: 0.2, green: 0.5, blue: 0.95)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(Color(red: 1, green: 0.85, blue: 0.4).opacity(0.7)).frame(width: 300).blur(radius: 60).offset(x: -220, y: -150)
            Circle().fill(Color(red: 0.3, green: 0.9, blue: 0.9).opacity(0.5)).frame(width: 340).blur(radius: 70).offset(x: 240, y: 160)
        }
    }
}
