import AppKit
import Carbon.HIToolbox
import XCTest
@testable import Trackpad2

final class TriggerKeyTests: XCTestCase {
    func testRightCommandOnly() {
        let t = TriggerKey.rightCommand
        XCTAssertTrue(t.isHeld(0x10 | CGEventFlags.maskCommand.rawValue))
        XCTAssertFalse(t.isHeld(0x08 | CGEventFlags.maskCommand.rawValue), "left ⌘ must not trigger")
        XCTAssertEqual(t.display, "Right ⌘")
    }

    func testEitherSideAndCombinations() {
        let t = TriggerKey(modifiers: [.option: .either, .control: .left], fn: false)
        XCTAssertTrue(t.isHeld(CGEventFlags.maskAlternate.rawValue | 0x01))
        XCTAssertFalse(t.isHeld(CGEventFlags.maskAlternate.rawValue | 0x2000), "right ⌃ is not left ⌃")
        XCTAssertFalse(t.isHeld(CGEventFlags.maskAlternate.rawValue), "both keys must be held")
        XCTAssertEqual(t.display, "⌥ + Left ⌃")
    }

    func testFn() {
        let t = TriggerKey(modifiers: [:], fn: true)
        XCTAssertTrue(t.isHeld(CGEventFlags.maskSecondaryFn.rawValue))
        XCTAssertFalse(t.isHeld(0))
    }

    func testEmptyTriggerNeverFiresAndIsNotLoaded() {
        let empty = TriggerKey(modifiers: [:], fn: false)
        XCTAssertFalse(empty.isHeld(.max))
        let defaults = UserDefaults(suiteName: "tracky-test-\(UUID())")!
        defaults.set(try! JSONEncoder().encode(empty), forKey: "trigger")
        XCTAssertEqual(AppSettings(defaults: defaults).trigger, .rightCommand)
    }

    func testSettingsPersist() {
        let defaults = UserDefaults(suiteName: "tracky-test-\(UUID())")!
        let a = AppSettings(defaults: defaults)
        a.trigger = TriggerKey(modifiers: [.shift: .right], fn: false)
        a.haptics = .light
        let b = AppSettings(defaults: defaults)
        XCTAssertEqual(b.trigger.display, "Right ⇧")
        XCTAssertEqual(b.haptics, .light)
    }

    func testHintsTurnThemselvesOff() {
        let s = AppSettings(defaults: UserDefaults(suiteName: "tracky-test-\(UUID())")!)
        for _ in 0..<6 { XCTAssertTrue(s.showHints); s.padOpened() }
        XCTAssertFalse(s.showHints)
    }

    func testHapticOffPlaysNothing() {
        XCTAssertNil(HapticStrength.off.detent)
        XCTAssertNil(HapticStrength.off.fire)
        XCTAssertNotNil(HapticStrength.strong.fire)
    }
}

final class LayoutStoreTests: XCTestCase {
    private func tempFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("tracky-\(UUID()).json")
    }

    func testRoundTripsThroughFile() throws {
        let url = tempFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let defaults = UserDefaults(suiteName: "tracky-test-\(UUID())")!
        let store = LayoutStore(fileURL: url, defaults: defaults)
        store.layouts[0].buttons.append(PadButton(title: "Type", symbol: "keyboard", action: .typeText("hi")))
        store.layouts.append(Layouts.new(forApp: "com.example.app", name: "Example"))
        let reloaded = LayoutStore(fileURL: url, defaults: defaults)
        XCTAssertEqual(reloaded.layouts, store.layouts)
        XCTAssertEqual(reloaded.layout(forApp: "com.example.app").name, "Example")
        XCTAssertEqual(reloaded.layout(forApp: "com.unknown").bundleID, nil)
    }

    func testEveryBuiltInLayoutEncodes() throws {
        let data = try LayoutStore(fileURL: nil).exportData()
        XCTAssertEqual(try LayoutStore.decode(data), Layouts.defaults)
    }

    func testSanitizeFixesBadFiles() {
        var tooMany = Layouts.edge
        tooMany.buttons = Array(repeating: tooMany.buttons[0], count: 12)
        var none = Layouts.music
        none.buttons = []
        let result = LayoutStore.sanitize([tooMany, tooMany, none])
        XCTAssertEqual(result.first?.bundleID, nil, "an Everywhere layout is always first")
        XCTAssertEqual(result.filter { $0.bundleID == Layouts.edge.bundleID }.count, 1, "duplicates dropped")
        XCTAssertEqual(result.first { $0.bundleID == Layouts.edge.bundleID }?.buttons.count, 8)
        XCTAssertEqual(result.first { $0.bundleID == Layouts.music.bundleID }?.buttons.count, 1)
    }

    func testRejectsNonLayoutFiles() {
        XCTAssertThrowsError(try LayoutStore.decode(Data("{\"hello\": 1}".utf8)))
    }

    func testNewBuiltInsAppearOnceForExistingUsers() {
        let old = [Layouts.everywhere, Layouts.edge]
        let added = LayoutStore.addingNewDefaults(to: old, seen: ["com.microsoft.edgemac"], fileExisted: true)
        XCTAssertTrue(added.contains { $0.bundleID == Layouts.zoom.bundleID })
        // Removed by the user after it was offered: stays removed.
        let again = LayoutStore.addingNewDefaults(to: old, seen: Set(Layouts.defaults.compactMap(\.bundleID)), fileExisted: true)
        XCTAssertEqual(again, old)
    }

    func testRiskyActionsAreFlagged() {
        XCTAssertTrue(Action.appleScript("beep").runsCode)
        XCTAssertTrue(Action.runShortcut("x").runsCode)
        XCTAssertFalse(Action.key(KeyCombo(kVK_ANSI_C, .maskCommand)).runsCode)
    }

    func testNewLayoutPicksTheRightMiddle() {
        XCTAssertEqual(Layouts.new(forApp: "com.brave.Browser", name: "Brave").center, .tabs(.brave))
        XCTAssertEqual(Layouts.new(forApp: "com.example.x", name: "X").center, .draw)
    }
}

final class KeyComboTests: XCTestCase {
    func testDisplayAndCoding() throws {
        let combo = KeyCombo(kVK_ANSI_T, [.maskCommand, .maskShift])
        XCTAssertEqual(combo.display, "⇧⌘T")
        XCTAssertEqual(try JSONDecoder().decode(KeyCombo.self, from: JSONEncoder().encode(combo)), combo)
    }

    func testDecodingDropsUnknownFlags() throws {
        let json = Data("{\"key\": 1, \"flags\": \(CGEventFlags.maskCommand.rawValue | 0x10)}".utf8)
        XCTAssertEqual(try JSONDecoder().decode(KeyCombo.self, from: json).flags, .maskCommand)
    }
}

final class UpdaterTests: XCTestCase {
    func testVersionOrdering() {
        XCTAssertTrue(Updater.isNewer("0.1.1", than: "0.1.0"))
        XCTAssertTrue(Updater.isNewer("0.1.10", than: "0.1.9"))
        XCTAssertTrue(Updater.isNewer("1.0", than: "0.9.9"))
        XCTAssertFalse(Updater.isNewer("0.1.0", than: "0.1.0"))
        XCTAssertFalse(Updater.isNewer("0.1.0", than: "0.1.1"))
    }

    func testParsesGitHubRelease() {
        let json = """
        {"tag_name": "v0.2.0", "html_url": "https://github.com/ankitsny/trackpad2/releases/tag/v0.2.0",
         "assets": [{"name": "Trackpad2.dmg", "browser_download_url": "https://github.com/a/b/Trackpad2.dmg"},
                    {"name": "Trackpad2.zip", "browser_download_url": "https://github.com/ankitsny/trackpad2/releases/download/v0.2.0/Trackpad2.zip"}]}
        """
        let release = Updater.parseRelease(Data(json.utf8))
        XCTAssertEqual(release?.version, "0.2.0")
        XCTAssertEqual(release?.zipURL.lastPathComponent, "Trackpad2.zip")
    }

    func testRefusesDownloadsFromElsewhere() {
        let json = """
        {"tag_name": "v9", "html_url": "https://github.com/x", "assets": [{"name": "Trackpad2.zip", "browser_download_url": "https://evil.example/Trackpad2.zip"}]}
        """
        XCTAssertNil(Updater.parseRelease(Data(json.utf8)))
    }
}

final class MotionTests: XCTestCase {
    func testMomentumSlowsDown() {
        var v: Float = 3
        for _ in 0..<120 { v = Momentum.decay(v, dt: 1.0 / 120, tabs: false) }
        XCTAssertLessThan(v, Momentum.stopVelocity(false) * 10)
        XCTAssertGreaterThan(Momentum.decay(10, dt: 0.01, tabs: true), Momentum.decay(10, dt: 0.01, tabs: false),
                             "the carousel coasts a little longer")
    }

    func testScrubClampsToTrack() {
        XCTAssertEqual(ScrubMath.target(from: 30, dragX: 0.25, duration: 200), 60)
        XCTAssertEqual(ScrubMath.target(from: 30, dragX: -1, duration: 200), 0)
        XCTAssertEqual(ScrubMath.target(from: 190, dragX: 1, duration: 200), 200)
        XCTAssertEqual(ScrubMath.step(14.9), 2)
    }
}

final class NowPlayingTests: XCTestCase {
    func testParsesTrack() {
        let d = NSAppleEventDescriptor.list()
        for (i, v) in ["Song", "Artist", "Album"].enumerated() { d.insert(NSAppleEventDescriptor(string: v), at: i + 1) }
        d.insert(NSAppleEventDescriptor(double: 12.5), at: 4)
        d.insert(NSAppleEventDescriptor(double: 180), at: 5)
        d.insert(NSAppleEventDescriptor(boolean: true), at: 6)
        d.insert(NSAppleEventDescriptor(string: ""), at: 7)
        guard case .playing(let t) = NowPlaying.parse(d) else { return XCTFail() }
        XCTAssertEqual(t.title, "Song")
        XCTAssertEqual(t.duration, 180)
        XCTAssertTrue(t.playing)
        XCTAssertEqual(t.position(at: t.readAt.addingTimeInterval(2)), 14.5, accuracy: 0.01)
    }

    func testStoppedIsNothing() {
        let d = NSAppleEventDescriptor.list()
        for i in 1...7 { d.insert(NSAppleEventDescriptor(string: ""), at: i) }
        XCTAssertEqual(NowPlaying.parse(d), .nothing)
    }

    func testScriptsCompile() {
        for player in Player.all where NSWorkspace.shared.urlForApplication(withBundleIdentifier: player.bundleID) != nil {
            for source in [player.stateScript, player.seekScript(to: 10)] + [player.artworkScript].compactMap({ $0 }) {
                var error: NSDictionary?
                XCTAssertTrue(NSAppleScript(source: source)!.compileAndReturnError(&error), "\(player.appName): \(String(describing: error))")
            }
        }
    }
}

final class FaviconTests: XCTestCase {
    func testOnlyPublicHosts() {
        XCTAssertTrue(Favicons.isPublic("github.com"))
        XCTAssertTrue(Favicons.isPublic("8.8.8.8"))
        for host in ["localhost", "router.local", "192.168.1.1", "10.0.0.2", "172.20.1.1", "intranet", "127.0.0.1"] {
            XCTAssertFalse(Favicons.isPublic(host), host)
        }
    }
}

/// The middle of the drawing layout leaves a still tap or click to the Mac.
final class MiddleClickTests: XCTestCase {
    private let layout = Layout(name: "Test", bundleID: nil, buttons: [
        PadButton(title: "B", symbol: "circle", action: .openApp(path: "/nonexistent/Trackpad2-test.app")),
    ])

    func testStillClickInDrawAreaGoesToMac() {
        let pad = PadController(perform: { _ in })
        pad.preview(layout: layout, levels: [:])
        pad.handle(device: 0, touches: [Touch(id: 1, x: 0.5, y: 0.4)])
        XCTAssertFalse(pad.click())
    }

    func testTapToClickAfterLiftInDrawAreaGoesToMac() {
        let pad = PadController(perform: { _ in })
        pad.preview(layout: layout, levels: [:])
        pad.handle(device: 0, touches: [Touch(id: 1, x: 0.5, y: 0.4)])
        pad.handle(device: 0, touches: [])
        XCTAssertFalse(pad.click(), "the click macOS sends for a tap must reach the app")
    }

    func testTapToClickAfterButtonTapIsSwallowed() {
        let pad = PadController(perform: { _ in })
        pad.preview(layout: layout, levels: [:])
        pad.handle(device: 0, touches: [Touch(id: 1, x: 0.5, y: 0.9)])
        pad.handle(device: 0, touches: [])
        XCTAssertEqual(pad.firedButton, 0)
        XCTAssertTrue(pad.click(), "the button already fired; the Mac must not also click")
    }

    func testClickOnButtonIsSwallowed() {
        let pad = PadController(perform: { _ in })
        pad.preview(layout: layout, levels: [:])
        pad.handle(device: 0, touches: [Touch(id: 1, x: 0.5, y: 0.9)])
        XCTAssertTrue(pad.click())
    }
}

final class ControlPermissionTests: XCTestCase {
    func testPaneNameFollowsMacOSVersion() {
        let v = { OperatingSystemVersion(majorVersion: $0, minorVersion: $1, patchVersion: 0) }
        XCTAssertEqual(ControlPermission.name(for: v(15, 4)), "Accessibility")
        XCTAssertEqual(ControlPermission.name(for: v(26, 1)), "Accessibility")
        XCTAssertEqual(ControlPermission.name(for: v(27, 2)), "Device Control and Data Access")
        XCTAssertEqual(ControlPermission.name(for: v(27, 3)), "System & App Protection Override")
        XCTAssertEqual(ControlPermission.name(for: v(28, 0)), "System & App Protection Override")
    }
}

final class LegacySettingsTests: XCTestCase {
    /// removePersistentDomain empties a domain but leaves its file behind, so delete that too.
    private static func removeDomain(_ name: String) {
        UserDefaults.standard.removePersistentDomain(forName: name)
        let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Preferences/\(name).plist")
        try? FileManager.default.removeItem(at: file)
    }

    func testImportsOldDomainOnceAndNeverOverwrites() {
        let legacy = "trackpad2.tests.legacy.\(UUID().uuidString)", fresh = "trackpad2.tests.fresh.\(UUID().uuidString)"
        defer { [legacy, fresh].forEach(Self.removeDomain) }
        UserDefaults.standard.setPersistentDomain(["onboarded": true, "showHints": false], forName: legacy)
        let defaults = UserDefaults(suiteName: fresh)!
        AppSettings.importLegacySettings(into: defaults, from: legacy)
        XCTAssertEqual(defaults.object(forKey: "onboarded") as? Bool, true)
        XCTAssertEqual(defaults.object(forKey: "showHints") as? Bool, false)
        defaults.set(true, forKey: "showHints")
        AppSettings.importLegacySettings(into: defaults, from: legacy)
        XCTAssertEqual(defaults.object(forKey: "showHints") as? Bool, true)
    }

    func testSkipsWhenAlreadySetUp() {
        let fresh = "trackpad2.tests.fresh.\(UUID().uuidString)"
        defer { Self.removeDomain(fresh) }
        let defaults = UserDefaults(suiteName: fresh)!
        defaults.set(false, forKey: "onboarded")
        AppSettings.importLegacySettings(into: defaults, from: "no.such.domain.\(UUID().uuidString)")
        XCTAssertEqual(defaults.object(forKey: "onboarded") as? Bool, false)
    }
}

final class ControlPermissionLookupTests: XCTestCase {
    func testAllAppsCheckIsAvailableOnThisMac() throws {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        guard v.majorVersion > 27 || (v.majorVersion == 27 && v.minorVersion >= 3) else { throw XCTSkip("needs macOS 27.3") }
        XCTAssertNotNil(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "kAXTrustedCheckTargetAllApplications"))
    }
}
