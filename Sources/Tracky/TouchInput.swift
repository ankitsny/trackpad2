import Foundation
import MTShim

struct Touch: Equatable {
    let id: Int32
    let x: Float
    let y: Float
}

/// Delivers raw finger positions from every trackpad on the main thread.
enum TouchInput {
    /// Contact state 4 means the finger is on the surface (1–3 approach, 5–7 lift).
    private static let touchingState: Int32 = 4

    private static var handler: ((Int, [Touch]) -> Void)?

    /// Returns the number of trackpads found, or nil if the framework could not be loaded.
    @discardableResult
    static func start(_ onFrame: @escaping (_ device: Int, _ touches: [Touch]) -> Void) -> Int? {
        handler = onFrame
        let count = MTShimStart { device, contacts, count, _ in
            var touches: [Touch] = []
            for i in 0..<Int(count) where contacts![i].state == TouchInput.touchingState {
                let c = contacts![i]
                touches.append(Touch(id: c.identifier, x: c.normalized.position.x, y: c.normalized.position.y))
            }
            DispatchQueue.main.async { TouchInput.handler?(Int(device), touches) }
        }
        return count < 0 ? nil : Int(count)
    }

    static func stop() {
        MTShimStop()
    }

    /// Trackpads stop reporting after sleep and new ones appear when plugged in; re-scan.
    static func restart() {
        guard let handler else { return }
        stop()
        start(handler)
    }
}
