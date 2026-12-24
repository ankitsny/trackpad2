import XCTest
@testable import Trackpad2

/// A physical click acts on what is under the finger now, not where the touch began.
final class ClickTests: XCTestCase {
    /// Buttons that do nothing when pressed (opening an app that doesn't exist).
    private let layout = Layout(name: "Test", bundleID: nil, buttons: (0..<3).map {
        PadButton(title: "B\($0)", symbol: "circle", action: .openApp(path: "/nonexistent/Trackpad2-test-\($0).app"))
    })

    private func touch(_ x: Float, _ y: Float) -> [Touch] { [Touch(id: 1, x: x, y: y)] }

    func testClickAfterSlidingFromMiddleOntoButtonFiresThatButton() {
        let pad = PadController(perform: { _ in })
        pad.preview(layout: layout, levels: [:], zone: nil)
        pad.handle(device: 0, touches: touch(0.5, 0.4))   // down in the middle
        pad.handle(device: 0, touches: touch(0.8, 0.9))   // slide onto the third button
        XCTAssertEqual(pad.activeZone, .button(2), "the button under the finger is highlighted")
        pad.click()
        XCTAssertEqual(pad.firedButton, 2)
    }

    func testClickAfterSlidingAlongRowFiresButtonUnderFinger() {
        let pad = PadController(perform: { _ in })
        pad.preview(layout: layout, levels: [:])
        pad.handle(device: 0, touches: touch(0.2, 0.9))   // first button
        pad.handle(device: 0, touches: touch(0.5, 0.9))   // slide to the second
        XCTAssertEqual(pad.activeZone, .button(1), "hover follows the finger")
        pad.click()
        XCTAssertEqual(pad.firedButton, 1)
    }

    func testLiftAfterSlidingToAnotherButtonFiresNothing() {
        let pad = PadController(perform: { _ in })
        pad.preview(layout: layout, levels: [:])
        pad.handle(device: 0, touches: touch(0.2, 0.9))
        pad.handle(device: 0, touches: touch(0.5, 0.9))
        pad.handle(device: 0, touches: [])
        XCTAssertNil(pad.firedButton)
    }

    func testFingerUsedByClickIsIgnoredUntilLifted() {
        let pad = PadController(perform: { _ in })
        pad.preview(layout: layout, levels: [:])
        pad.handle(device: 0, touches: touch(0.5, 0.9))
        pad.click()
        pad.handle(device: 0, touches: touch(0.5, 0.9))
        XCTAssertNil(pad.activeZone)
    }
}
