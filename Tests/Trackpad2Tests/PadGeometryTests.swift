import AppKit
import XCTest
@testable import Trackpad2

final class PadGeometryTests: XCTestCase {
    let geometry = PadGeometry(layout: Layout(name: "Test", bundleID: nil,
                                              buttons: Array(Layouts.everywhere.buttons.prefix(3))))

    func testEdgesAreAlwaysLevels() {
        XCTAssertEqual(geometry.zone(x: 0.05, y: 0.5), .slider(.left))
        XCTAssertEqual(geometry.zone(x: 0.95, y: 0.5), .slider(.right))
        // Edges win over the button row in the corners.
        XCTAssertEqual(geometry.zone(x: 0.05, y: 0.95), .slider(.left))
        XCTAssertEqual(PadGeometry(layout: Layouts.edge).zone(x: 0.95, y: 0.2), .slider(.right))
    }

    func testTopRowSplitsIntoButtons() {
        XCTAssertEqual(geometry.zone(x: 0.15, y: 0.9), .button(0))
        XCTAssertEqual(geometry.zone(x: 0.50, y: 0.9), .button(1))
        XCTAssertEqual(geometry.zone(x: 0.85, y: 0.9), .button(2))
    }

    func testMiddleIsCenter() {
        XCTAssertEqual(geometry.zone(x: 0.5, y: 0.4), .center)
    }

    func testLevelIsRelativeAndClamped() {
        XCTAssertEqual(SliderMath.value(start: 0.5, touchStartY: 0.3, touchY: 0.3), 0.5)
        XCTAssertEqual(SliderMath.value(start: 0.5, touchStartY: 0.3, touchY: 0.5), 0.75, accuracy: 0.0001)
        XCTAssertEqual(SliderMath.value(start: 0.9, touchStartY: 0.1, touchY: 0.9), 1)
        XCTAssertEqual(SliderMath.value(start: 0.1, touchStartY: 0.9, touchY: 0.1), 0)
    }

    func testWheelClicksEveryFivePercent() {
        XCTAssertEqual(SliderMath.detentIndex(0), 0)
        XCTAssertEqual(SliderMath.detentIndex(1), 20)
        XCTAssertEqual(SliderMath.detentIndex(0.5), 10)
    }
}

final class CarouselMathTests: XCTestCase {
    func testOffsetAndDistanceAreInverse() {
        for d: Float in [-4, -1.5, -1, -0.3, 0, 0.6, 1, 2, 5] {
            XCTAssertEqual(CarouselMath.distance(atOffset: CarouselMath.offset(distance: d)), d, accuracy: 0.0001)
        }
    }

    func testTapPicksCardUnderFinger() {
        // Centre picks the focused tab.
        XCTAssertEqual(CarouselMath.tappedIndex(fraction: 0.5, focus: 3, count: 8), 3)
        // Just outside the focused card picks a neighbour, never the focused tab.
        XCTAssertEqual(CarouselMath.tappedIndex(fraction: 0.5 + CarouselMath.cardWidth / 2 + 0.01, focus: 3, count: 8), 4)
        XCTAssertEqual(CarouselMath.tappedIndex(fraction: 0.5 - CarouselMath.cardWidth / 2 - 0.01, focus: 3, count: 8), 2)
        // The far edge reaches deeper into the stack, clamped to the list.
        XCTAssertGreaterThan(CarouselMath.tappedIndex(fraction: 0.99, focus: 3, count: 8), 4)
        XCTAssertEqual(CarouselMath.tappedIndex(fraction: 0.99, focus: 3, count: 5), 4)
        XCTAssertEqual(CarouselMath.tappedIndex(fraction: 0.01, focus: 0, count: 5), 0)
    }

    func testDragMovesFocusAndClamps() {
        XCTAssertEqual(CarouselMath.focus(start: 2, dragX: -CarouselMath.dragPerTab, count: 5), 3, accuracy: 0.0001)
        XCTAssertEqual(CarouselMath.focus(start: 2, dragX: 1, count: 5), 0)
        XCTAssertEqual(CarouselMath.focus(start: 2, dragX: -1, count: 5), 4)
    }
}

final class LayoutsTests: XCTestCase {
    func testAppsGetTheirOwnLayout() {
        XCTAssertEqual(Layouts.layout(forApp: "com.microsoft.edgemac").name, "Edge")
        XCTAssertEqual(Layouts.layout(forApp: "com.spotify.client").name, "Spotify")
        XCTAssertEqual(Layouts.layout(forApp: "com.apple.Music").name, "Music")
        XCTAssertEqual(Layouts.layout(forApp: "com.apple.Safari").name, "Safari")
        XCTAssertEqual(Layouts.layout(forApp: "com.google.Chrome").name, "Chrome")
    }

    func testBrowsersShowTabs() {
        XCTAssertEqual(Layouts.edge.center, .tabs(.edge))
        XCTAssertEqual(Layouts.everywhere.center, .draw)
    }

    func testOtherAppsFallBackToEverywhere() {
        XCTAssertEqual(Layouts.layout(forApp: "com.example.unknown"), Layouts.everywhere)
        XCTAssertEqual(Layouts.layout(forApp: nil), Layouts.everywhere)
    }

    func testEveryLayoutHasOneToEightButtons() {
        for layout in Layouts.all + [Layouts.everywhere] {
            XCTAssert((1...8).contains(layout.buttons.count), layout.name)
        }
    }

    func testAppleScriptsCompile() {
        // AppleScript needs the target app's dictionary, so only installed apps can be checked.
        for layout in Layouts.all where NSWorkspace.shared.urlForApplication(withBundleIdentifier: layout.bundleID!) != nil {
            var sources = layout.buttons.compactMap { button -> String? in
                if case .appleScript(let source) = button.action { return source }
                return nil
            }
            if case .tabs(let browser) = layout.center { sources += [browser.listScript, browser.selectScript(index: 1)] }
            for source in sources {
                var error: NSDictionary?
                XCTAssertTrue(NSAppleScript(source: source)!.compileAndReturnError(&error), "\(layout.name): \(source) \(String(describing: error))")
            }
        }
    }
}

final class BrowserTabsTests: XCTestCase {
    func testParsesTabList() {
        let list = NSAppleEventDescriptor.list()
        let titles = NSAppleEventDescriptor.list()
        titles.insert(NSAppleEventDescriptor(string: "Inbox"), at: 1)
        titles.insert(NSAppleEventDescriptor(string: "Docs"), at: 2)
        let urls = NSAppleEventDescriptor.list()
        urls.insert(NSAppleEventDescriptor(string: "https://mail.example.com/u/0"), at: 1)
        urls.insert(NSAppleEventDescriptor(string: "https://www.docs.example.org"), at: 2)
        list.insert(titles, at: 1)
        list.insert(urls, at: 2)
        list.insert(NSAppleEventDescriptor(int32: 2), at: 3)

        guard case .loaded(let tabs, let active) = BrowserTabs.parse(list) else { return XCTFail() }
        XCTAssertEqual(tabs.map(\.title), ["Inbox", "Docs"])
        XCTAssertEqual(tabs.map(\.host), ["mail.example.com", "docs.example.org"])
        XCTAssertEqual(active, 1)
    }
}
