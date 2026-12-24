import Foundation

struct PadButton: Equatable, Codable, Identifiable {
    var id = UUID()
    var title: String
    var symbol: String
    var action: Action

    init(title: String, symbol: String, action: Action) {
        self.title = title
        self.symbol = symbol
        self.action = action
    }

    // The id only lives in memory, for lists in the settings window; equal buttons compare equal.
    private enum CodingKeys: String, CodingKey { case title, symbol, action }
    static func == (a: PadButton, b: PadButton) -> Bool {
        a.title == b.title && a.symbol == b.symbol && a.action == b.action
    }
}

/// The two edges are always system levels: brightness on the left, volume on the right.
enum Side: CaseIterable {
    case left, right

    var title: String { self == .left ? "Brightness" : "Volume" }
}

/// What the middle of the pad does.
enum Center: Hashable, Codable {
    /// Free drawing, for shapes. A still tap there is a normal click.
    case draw
    /// The front browser window's tabs, shown as a carousel.
    case tabs(Browser)
    /// The current track: tap to play or pause, swipe sideways to scrub.
    case nowPlaying(Player)
}

/// Which buttons sit along the top and what the middle does.
struct Layout: Equatable, Codable, Identifiable {
    var name: String
    /// App this layout belongs to; nil for the layout used everywhere else.
    var bundleID: String?
    /// One to eight buttons along the top.
    var buttons: [PadButton]
    var center: Center = .draw

    /// The layout used for apps without their own has no bundle ID.
    var id: String { bundleID ?? "" }
}

enum Zone: Equatable {
    case slider(Side)
    case button(Int)
    case center
}

/// Maps normalized trackpad coordinates (0...1, origin bottom-left) to pad zones.
struct PadGeometry {
    static let edgeWidth: Float = 0.12
    static let buttonRowBottom: Float = 0.78

    let layout: Layout

    func zone(x: Float, y: Float) -> Zone {
        if x < Self.edgeWidth { return .slider(.left) }
        if x > 1 - Self.edgeWidth { return .slider(.right) }
        if y > Self.buttonRowBottom, !layout.buttons.isEmpty {
            let fraction = (x - Self.edgeWidth) / (1 - 2 * Self.edgeWidth)
            let index = Int(fraction * Float(layout.buttons.count))
            return .button(max(0, min(index, layout.buttons.count - 1)))
        }
        return .center
    }

    /// Horizontal position inside the middle area: 0 at its left edge, 1 at its right.
    static func centerFraction(x: Float) -> Float {
        (x - edgeWidth) / (1 - 2 * edgeWidth)
    }
}

enum SliderMath {
    /// Full pad height changes a level by this much.
    static let gain: Float = 1.25
    /// The wheel clicks once per 5%, one drum row.
    static let detent: Float = 0.05

    /// Relative level: moves with the finger from wherever it started, so touching never jumps it.
    static func value(start: Float, touchStartY: Float, touchY: Float) -> Float {
        max(0, min(1, start + (touchY - touchStartY) * gain))
    }

    static func detentIndex(_ value: Float) -> Int {
        Int((value / detent).rounded())
    }
}

/// Cover Flow geometry for the tab carousel, in fractions of the middle area's width.
/// Shared by the view (to place cards) and the controller (to find the card under a tap).
enum CarouselMath {
    /// Distance from the centre to the first card on each side.
    static let firstOffset: Float = 0.4
    /// Distance between the stacked side cards.
    static let sideSpacing: Float = 0.035
    /// Width of the focused card.
    static let cardWidth: Float = 0.6
    /// Finger travel (fraction of trackpad width) that moves the carousel by one tab.
    static let dragPerTab: Float = 0.09
    /// Lifting a finger that moved less than this counts as a tap.
    static let tapSlop: Float = 0.025

    /// Horizontal offset of a card `distance` tabs from the focused one.
    static func offset(distance d: Float) -> Float {
        let magnitude = abs(d)
        let x = magnitude <= 1 ? magnitude * firstOffset : firstOffset + (magnitude - 1) * sideSpacing
        return d < 0 ? -x : x
    }

    /// Inverse of `offset`: which tab distance sits at `offset` from the centre.
    static func distance(atOffset x: Float) -> Float {
        let magnitude = abs(x)
        let d = magnitude <= firstOffset ? magnitude / firstOffset : 1 + (magnitude - firstOffset) / sideSpacing
        return x < 0 ? -d : d
    }

    /// Tab under a tap at `fraction` of the middle area, given the focused position.
    static func tappedIndex(fraction: Float, focus: Float, count: Int) -> Int {
        let x = fraction - 0.5
        // The focused card's body chooses it; outside it, the nearest side card (at least one away).
        let step: Float = abs(x) <= cardWidth / 2 ? 0 : max(1, abs(distance(atOffset: x)).rounded()) * (x < 0 ? -1 : 1)
        return max(0, min(count - 1, Int(focus.rounded() + step)))
    }

    static func focus(start: Float, dragX: Float, count: Int) -> Float {
        max(0, min(Float(max(count - 1, 0)), start - dragX / dragPerTab))
    }
}
