import XCTest
@testable import Trackpad2

final class WebBridgeTests: XCTestCase {
    private let site = "https://ankitsny.github.io"

    private func request(_ line: String, origin: String? = "https://ankitsny.github.io") -> WebBridge.Request {
        var text = "\(line) HTTP/1.1\r\nHost: 127.0.0.1:47821\r\n"
        if let origin { text += "Origin: \(origin)\r\n" }
        return WebBridge.Request(Data((text + "\r\n").utf8))!
    }

    func testParsesRequestLineQueryAndOrigin() {
        let r = request("POST /v1/haptic?kind=detent")
        XCTAssertEqual(r.method, "POST")
        XCTAssertEqual(r.path, "/v1/haptic")
        XCTAssertEqual(r.query["kind"], "detent")
        XCTAssertEqual(r.origin, site)
    }

    func testIncompleteHeadersAreNotARequestYet() {
        XCTAssertNil(WebBridge.Request(Data("GET /v1/hello HTTP/1.1\r\nOrigin: x".utf8)))
    }

    func testRejectsOtherOriginsAndMissingOrigin() {
        var played: [WebBridge.Haptic] = []
        let bridge = WebBridge()
        bridge.onHaptic = { played.append($0) }
        XCTAssertEqual(bridge.handle(request("POST /v1/haptic?kind=fire", origin: "https://evil.example")).status, 403)
        XCTAssertEqual(bridge.handle(request("POST /v1/haptic?kind=fire", origin: nil)).status, 403)
        XCTAssertTrue(played.isEmpty)
    }

    func testPlaysHapticsWithCORSAndDropsFloods() {
        var played: [WebBridge.Haptic] = []
        let bridge = WebBridge()
        bridge.onHaptic = { played.append($0) }
        let t = Date()
        let r = bridge.handle(request("POST /v1/haptic?kind=detent"), now: t)
        XCTAssertEqual(r.status, 204)
        XCTAssertTrue(r.headers.contains { $0 == ("Access-Control-Allow-Origin", site) })
        _ = bridge.handle(request("POST /v1/haptic?kind=fire"), now: t.addingTimeInterval(0.002))
        _ = bridge.handle(request("POST /v1/haptic?kind=fire"), now: t.addingTimeInterval(0.02))
        XCTAssertEqual(played, [.detent, .fire])
        XCTAssertEqual(bridge.handle(request("POST /v1/haptic?kind=boom")).status, 400)
    }

    func testPreflightAllowsPrivateNetworkAccess() {
        let r = WebBridge().handle(request("OPTIONS /v1/haptic?kind=detent"))
        XCTAssertEqual(r.status, 204)
        XCTAssertTrue(r.headers.contains { $0 == ("Access-Control-Allow-Private-Network", "true") })
    }

    func testHelloAndDemoHeartbeat() {
        var beats = 0
        let bridge = WebBridge()
        bridge.onDemoHeartbeat = { beats += 1 }
        let hello = bridge.handle(request("GET /v1/hello"))
        XCTAssertEqual(hello.status, 200)
        XCTAssertTrue(hello.body.contains(#""app":"Trackpad2""#))
        XCTAssertEqual(bridge.handle(request("POST /v1/demo")).status, 204)
        XCTAssertEqual(beats, 1)
        XCTAssertEqual(bridge.handle(request("GET /v1/demo")).status, 404)
    }
}

/// Serves the real listener for a while so a browser can drive the website's demo against it.
/// Skipped unless TRACKY_BRIDGE_SERVE is set to a number of seconds.
final class WebBridgeLiveTests: XCTestCase {
    func testServeForBrowser() throws {
        guard let seconds = ProcessInfo.processInfo.environment["TRACKY_BRIDGE_SERVE"].flatMap(Double.init) else {
            throw XCTSkip("set TRACKY_BRIDGE_SERVE to run")
        }
        var detents = 0, fires = 0, beats = 0
        let bridge = WebBridge()
        bridge.onHaptic = { $0 == .detent ? (detents += 1) : (fires += 1) }
        bridge.onDemoHeartbeat = { beats += 1 }
        bridge.start()
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        bridge.stop()
        print("BRIDGE detents=\(detents) fires=\(fires) beats=\(beats)")
        XCTAssertGreaterThan(detents + fires, 0)
    }
}
