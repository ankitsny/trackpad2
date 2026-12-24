import AppKit
import Combine
import MTShim

/// Turns one-finger touches into wheel, button, tab and drawing actions while the pad is active.
/// Also the state the overlay draws. Main thread only.
final class PadController: ObservableObject {
    @Published private(set) var isActive = false
    @Published private(set) var layout = Layouts.everywhere
    @Published private(set) var levels: [Side: Float] = [:]
    @Published private(set) var activeZone: Zone?
    @Published private(set) var firedButton: Int?
    /// The finger, in normalized trackpad coordinates (origin bottom-left), while it is down.
    @Published private(set) var touchPoint: CGPoint?
    /// Where the last tap landed; `count` changes on every tap so the view can replay its ripple.
    @Published private(set) var ripple: (point: CGPoint, count: Int)?
    /// Current drawing in normalized trackpad coordinates.
    @Published private(set) var stroke: [CGPoint] = []

    // Tab carousel (browser layouts).
    @Published private(set) var tabs: TabList = .loading
    /// Continuous position in `tabs`: whole numbers sit on a tab, fractions are mid-swipe.
    @Published private(set) var tabFocus: Float = 0
    /// Page previews by URL; `snapshotsVersion` changes whenever one is added so the view redraws.
    let snapshots = TabSnapshots()
    @Published private(set) var snapshotsVersion = 0

    private var geometry: PadGeometry { PadGeometry(layout: layout) }

    private struct Tracking {
        let device: Int
        let touchID: Int32
        let zone: Zone
        let start: Touch
        let startValue: Float
        /// Where the finger is now.
        var current: Touch
        var travelled: Float = 0
    }
    private var tracking: Tracking?
    /// Two or more fingers belong to the system until every finger lifts.
    private var yieldedToSystem = false
    /// A finger whose touch a physical click already used; ignored until it lifts.
    private var spentTouchID: Int32?
    /// Ignores tab lists that arrive after the pad was reopened for another app.
    private var fetchGeneration = 0
    private var tabsBrowser: Browser?

    func activate(with layout: Layout) {
        self.layout = layout
        endTouch(commit: false)
        yieldedToSystem = false
        for side in Side.allCases { levels[side] = SystemControls.level(side) }
        loadTabs()
        isActive = true
    }

    func deactivate() {
        endTouch(commit: false)
        isActive = false
    }

    func handle(device: Int, touches: [Touch]) {
        guard isActive else { return }
        if let tracking, tracking.device != device { return }

        if touches.count >= 2 {
            endTouch(commit: false)
            yieldedToSystem = true
            return
        }
        guard let touch = touches.first else {
            endTouch(commit: !yieldedToSystem)
            yieldedToSystem = false
            spentTouchID = nil
            return
        }
        guard !yieldedToSystem, touch.id != spentTouchID else { return }

        if let tracking, tracking.touchID == touch.id {
            move(to: touch)
        } else {
            endTouch(commit: true)
            begin(device: device, touch: touch)
        }
    }

    /// A physical click acts on whatever is under the finger now, wherever the touch began
    /// and however far it moved: the button there, or the tab card there.
    func click() {
        guard isActive, let t = tracking else { return }
        tracking = nil
        spentTouchID = t.touchID
        let point = t.current.point
        switch geometry.zone(x: t.current.x, y: t.current.y) {
        case .button(let index):
            fire(button: index, device: t.device, at: point)
        case .center:
            if case .tabs = layout.center {
                if !selectTab(atX: t.current.x, device: t.device, at: point) { requestTabsPermissionIfNeeded(device: t.device, at: point) }
            }
            if case .tabs = layout.center, tabs != .needsPermission { tabFocus = tabFocus.rounded() }
        case .slider:
            break
        }
        stroke = []
        activeZone = nil
        touchPoint = nil
    }

    private func fire(button index: Int, device: Int, at point: CGPoint) {
        layout.buttons[index].action.perform()
        Haptics.fire(device: device)
        flash(index)
        ripple(at: point)
    }

    /// Switches the browser to the card under `x`. Returns false when there are no tabs to pick.
    @discardableResult
    private func selectTab(atX x: Float, device: Int, at point: CGPoint) -> Bool {
        guard case .tabs(let browser) = layout.center, case .loaded(let list, _) = tabs, !list.isEmpty else { return false }
        let index = CarouselMath.tappedIndex(fraction: PadGeometry.centerFraction(x: x), focus: tabFocus, count: list.count)
        tabFocus = Float(index)
        tabs = .loaded(tabs: list, active: index)
        BrowserTabs.select(browser, index: index)
        Haptics.fire(device: device)
        ripple(at: point)
        // Give the page a moment to draw before taking its preview.
        captureSnapshot(browser, url: list[index].url, after: .milliseconds(700))
        return true
    }

    /// Asks for Automation again; if the user already refused, macOS won't prompt, so open the setting instead.
    private func requestTabsPermissionIfNeeded(device: Int, at point: CGPoint) {
        guard case .tabs(let browser) = layout.center, tabs == .needsPermission else { return }
        Haptics.fire(device: device)
        ripple(at: point)
        BrowserTabs.requestPermission(browser) { granted in
            if !granted { BrowserTabs.openAutomationSettings() }
        }
    }

    // MARK: Touch lifecycle

    private func begin(device: Int, touch: Touch) {
        let zone = geometry.zone(x: touch.x, y: touch.y)
        var startValue: Float = 0
        switch zone {
        case .slider(let side):
            startValue = SystemControls.level(side) ?? levels[side] ?? 0
            levels[side] = startValue
        case .center:
            startValue = tabFocus
            if case .draw = layout.center { stroke = [touch.point] }
        case .button:
            break
        }
        tracking = Tracking(device: device, touchID: touch.id, zone: zone, start: touch, startValue: startValue, current: touch)
        activeZone = zone
        touchPoint = touch.point
    }

    private func move(to touch: Touch) {
        guard var t = tracking else { return }
        t.travelled = max(t.travelled, hypot(touch.x - t.start.x, touch.y - t.start.y))
        t.current = touch
        touchPoint = touch.point

        switch t.zone {
        case .slider(let side):
            let value = SliderMath.value(start: t.startValue, touchStartY: t.start.y, touchY: touch.y)
            let old = levels[side] ?? value
            guard abs(value - old) >= 0.002 else { break }
            if SliderMath.detentIndex(value) != SliderMath.detentIndex(old) { Haptics.detent(device: t.device) }
            levels[side] = value
            SystemControls.setLevel(side, to: value)

        case .button:
            // Highlight whichever button is under the finger, so a click there presses it.
            // Lifting still fires only the button the touch started on.
            let here = geometry.zone(x: touch.x, y: touch.y)
            if case .button = here { activeZone = here } else { activeZone = nil }

        case .center:
            // Over the button row, highlight the button a click would press.
            let here = geometry.zone(x: touch.x, y: touch.y)
            if case .button = here { activeZone = here } else { activeZone = .center }
            switch layout.center {
            case .draw:
                stroke.append(touch.point)
            case .tabs:
                guard case .loaded(let list, _) = tabs, t.travelled > CarouselMath.tapSlop else { break }
                let focus = CarouselMath.focus(start: t.startValue, dragX: touch.x - t.start.x, count: list.count)
                if Int(focus.rounded()) != Int(tabFocus.rounded()) { Haptics.detent(device: t.device) }
                tabFocus = focus
            }
        }
        tracking = t
    }

    /// Lifting the finger: a tap (little movement) acts where it started; a swipe just settles the carousel.
    private func endTouch(commit: Bool) {
        guard let t = tracking else { return }
        tracking = nil
        let isTap = t.travelled <= CarouselMath.tapSlop

        switch t.zone {
        case .button(let index) where commit && activeZone == t.zone:
            fire(button: index, device: t.device, at: touchPoint ?? t.start.point)

        case .center:
            if commit && isTap {
                if !selectTab(atX: t.start.x, device: t.device, at: t.start.point) {
                    requestTabsPermissionIfNeeded(device: t.device, at: t.start.point)
                }
            } else if case .tabs = layout.center {
                tabFocus = tabFocus.rounded() // settle on the nearest card
            }
            // Shape recognition comes in a later milestone; for now the drawing just clears.
            stroke = []

        default:
            break
        }
        activeZone = nil
        touchPoint = nil
    }

    // MARK: Tabs

    private func loadTabs() {
        fetchGeneration += 1
        guard case .tabs(let browser) = layout.center else { return }
        let generation = fetchGeneration
        // Keep the previous list on screen while refreshing the same browser, so reopening doesn't flicker.
        if browser != tabsBrowser { tabs = .loading }
        tabsBrowser = browser
        BrowserTabs.fetch(browser) { [weak self] result in
            guard let self, generation == self.fetchGeneration else { return }
            self.tabs = result
            if case .loaded(let list, let active) = result, !list.isEmpty {
                self.tabFocus = Float(active)
                self.captureSnapshot(browser, url: list[active].url)
            }
        }
    }

    private func captureSnapshot(_ browser: Browser, url: String, after delay: Duration = .zero) {
        snapshots.capture(browser, url: url, after: delay) { [weak self] in
            self?.snapshotsVersion += 1
        }
    }

    // MARK: Feedback

    private func flash(_ index: Int) {
        firedButton = index
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            if self?.firedButton == index { self?.firedButton = nil }
        }
    }

    private func ripple(at point: CGPoint) {
        ripple = (point, (ripple?.count ?? 0) + 1)
    }
}

private extension Touch {
    var point: CGPoint { CGPoint(x: CGFloat(x), y: CGFloat(y)) }
}

/// Clicks felt in a Force Touch trackpad, played on the trackpad being touched.
enum Haptics {
    /// One wheel notch or tab passing: the firmest short tick.
    static func detent(device: Int) {
        play(device: device, actuation: 6, intensity: 2.0, fallback: .alignment)
    }

    /// A button or tab firing: the strongest waveform, a full click.
    static func fire(device: Int) {
        play(device: device, actuation: 16, intensity: 2.0, fallback: .levelChange)
    }

    /// The Taptic Engine through MultitouchSupport; the much weaker public API when that is unavailable.
    private static func play(device: Int, actuation: Int32, intensity: Float,
                             fallback: NSHapticFeedbackManager.FeedbackPattern) {
        if !MTShimActuate(Int32(device), actuation, intensity) {
            NSHapticFeedbackManager.defaultPerformer.perform(fallback, performanceTime: .now)
        }
    }
}

#if DEBUG
extension PadController {
    /// Puts the pad in a fixed state, for rendering previews and docs media in tests.
    func preview(layout: Layout, levels: [Side: Float], tabs: TabList = .loading, focus: Float = 0,
                 zone: Zone? = nil, touch: CGPoint? = nil, fired: Int? = nil, stroke: [CGPoint] = [],
                 active: Bool = true) {
        self.layout = layout
        self.levels = levels
        self.tabs = tabs
        self.tabFocus = focus
        self.activeZone = zone
        self.touchPoint = touch
        self.firedButton = fired
        self.stroke = stroke
        self.isActive = active
    }

    /// Plays the tap ripple at a point.
    func previewRipple(at point: CGPoint) {
        ripple(at: point)
    }
}
#endif
