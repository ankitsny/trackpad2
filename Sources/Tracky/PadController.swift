import AppKit
import Combine
import MTShim

/// Turns one-finger touches into wheel, button, tab, track and drawing actions while the pad is active.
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
    /// Zone labels, for the first few times the pad opens.
    @Published private(set) var showHints = false
    @Published private(set) var triggerName = TriggerKey.rightCommand.display

    // Tab carousel (browser layouts).
    @Published private(set) var tabs: TabList = .loading
    /// Continuous position in `tabs`: whole numbers sit on a tab, fractions are mid-swipe.
    @Published private(set) var tabFocus: Float = 0
    /// Page previews by URL and site icons by host; the version changes whenever one arrives so the view redraws.
    let snapshots = TabSnapshots()
    let favicons = Favicons()
    @Published private(set) var imagesVersion = 0

    // Now playing (music layouts).
    @Published private(set) var nowPlaying: NowPlayingState = .loading
    /// Where a sideways swipe would seek to, while scrubbing.
    @Published private(set) var scrubTarget: Double?
    let player = NowPlaying()
    var nowPlayingArtwork: NSImage? {
        if case .playing(let track) = nowPlaying { return player.artwork(for: track) }
        return nil
    }

    private let settings: AppSettings
    /// Runs a button's action. Tests swap this out so pressing a button has no side effects.
    private let perform: (Action) -> Void
    private var geometry: PadGeometry { PadGeometry(layout: layout) }

    fileprivate struct Tracking {
        let device: Int
        let touchID: Int32
        let zone: Zone
        let start: Touch
        let startValue: Float
        /// Where the finger is now.
        var current: Touch
        var travelled: Float = 0
        /// Rate of change of the tracked value (level or tab position) per second, smoothed.
        var velocity: Float = 0
        var lastValue: Float
        var lastTime: CFTimeInterval
    }
    private var tracking: Tracking?
    /// Two or more fingers belong to the system until every finger lifts.
    private var yieldedToSystem = false
    /// A finger whose touch a click already used; ignored until it lifts.
    private var spentTouchID: Int32?
    /// The last lift, so a tap-to-click arriving just after it is treated like the tap itself.
    private var lastLift: (time: CFTimeInterval, letMacClick: Bool)?
    /// Ignores results that arrive after the pad was reopened for another app.
    private var fetchGeneration = 0
    private var tabsBrowser: Browser?
    private var nowPlayingTimer: Timer?
    private var coast: Coast?

    init(settings: AppSettings = .shared, perform: @escaping (Action) -> Void = { $0.perform() }) {
        self.settings = settings
        self.perform = perform
    }

    func activate(with layout: Layout) {
        stopCoast()
        self.layout = layout
        endTouch(commit: false)
        yieldedToSystem = false
        spentTouchID = nil
        for side in Side.allCases { levels[side] = SystemControls.level(side) }
        triggerName = settings.trigger.display
        showHints = settings.showHints
        settings.padOpened()
        fetchGeneration += 1
        loadTabs()
        startNowPlaying()
        isActive = true
    }

    func deactivate() {
        endTouch(commit: false)
        stopCoast()
        nowPlayingTimer?.invalidate()
        nowPlayingTimer = nil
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

    /// A click (physical, or tap to click) acts on whatever is under the finger now, wherever the touch began
    /// and however far it moved. Returns false when the Mac should get the click instead:
    /// a still tap in the drawing area is the Mac's own click.
    @discardableResult
    func click() -> Bool {
        guard isActive else { return false }
        guard let t = tracking else {
            // Tap to click arrives just after the finger lifts; the lift already did the tap.
            if let lift = lastLift, CACurrentMediaTime() - lift.time < 0.4 { return !lift.letMacClick }
            return true
        }
        tracking = nil
        spentTouchID = t.touchID
        let point = t.current.point
        var used = true
        switch geometry.zone(x: t.current.x, y: t.current.y) {
        case .button(let index):
            fire(button: index, device: t.device, at: point)
        case .center:
            used = tapCenter(atX: t.current.x, device: t.device, at: point)
        case .slider:
            break
        }
        if case .tabs = layout.center, case .loaded = tabs { tabFocus = tabFocus.rounded() }
        stroke = []
        scrubTarget = nil
        activeZone = nil
        touchPoint = nil
        return used
    }

    // MARK: Touch lifecycle

    private func begin(device: Int, touch: Touch) {
        stopCoast()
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
        tracking = Tracking(device: device, touchID: touch.id, zone: zone, start: touch, startValue: startValue,
                            current: touch, lastValue: startValue, lastTime: CACurrentMediaTime())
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
            t.track(value)
            setLevel(side, value, device: t.device)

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
                t.track(focus)
                setTabFocus(focus, device: t.device)
            case .nowPlaying:
                guard case .playing(let track) = nowPlaying, t.travelled > CarouselMath.tapSlop, track.duration > 0 else { break }
                let target = ScrubMath.target(from: track.position(at: Date()), dragX: touch.x - t.start.x, duration: track.duration)
                if let old = scrubTarget, ScrubMath.step(old) != ScrubMath.step(target) { Haptics.detent(device: t.device, settings.haptics) }
                scrubTarget = target
            }
        }
        tracking = t
    }

    /// Lifting the finger: a tap (little movement) acts where it started; a swipe settles, or coasts on if flicked.
    private func endTouch(commit: Bool) {
        guard let t = tracking else { return }
        tracking = nil
        let isTap = t.travelled <= CarouselMath.tapSlop
        // A finger that stopped before lifting has no momentum left.
        let velocity = CACurrentMediaTime() - t.lastTime < 0.06 ? t.velocity : 0
        lastLift = (CACurrentMediaTime(), t.zone == .center && layout.center == .draw && isTap)

        switch t.zone {
        case .slider(let side) where commit:
            startCoast(.level(side), velocity: velocity, device: t.device)

        case .button(let index) where commit && activeZone == t.zone:
            fire(button: index, device: t.device, at: touchPoint ?? t.start.point)

        case .center:
            if commit && isTap {
                _ = tapCenter(atX: t.start.x, device: t.device, at: t.start.point)
            } else if case .tabs = layout.center {
                if commit { startCoast(.tabs, velocity: velocity, device: t.device) } else { tabFocus = tabFocus.rounded() }
            } else if case .nowPlaying(let p) = layout.center, commit, let target = scrubTarget {
                seek(p, to: target, device: t.device)
            }
            // Shape recognition comes in a later milestone; for now the drawing just clears.
            stroke = []
            scrubTarget = nil

        default:
            break
        }
        activeZone = nil
        touchPoint = nil
    }

    /// A tap in the middle. Returns false when it should be the Mac's own click (the drawing area).
    private func tapCenter(atX x: Float, device: Int, at point: CGPoint) -> Bool {
        switch layout.center {
        case .draw:
            return false
        case .tabs:
            if !selectTab(atX: x, device: device, at: point) { requestPermissionIfNeeded(device: device, at: point) }
        case .nowPlaying:
            if case .playing(let track) = nowPlaying {
                perform(.media(.playPause))
                nowPlaying = .playing(Track(title: track.title, artist: track.artist, album: track.album,
                                            duration: track.duration, position: track.position(at: Date()),
                                            playing: !track.playing, readAt: Date(), artworkURL: track.artworkURL))
                Haptics.fire(device: device, settings.haptics)
                ripple(at: point)
            } else {
                requestPermissionIfNeeded(device: device, at: point)
            }
        }
        return true
    }

    private func fire(button index: Int, device: Int, at point: CGPoint) {
        guard layout.buttons.indices.contains(index) else { return }
        perform(layout.buttons[index].action)
        Haptics.fire(device: device, settings.haptics)
        flash(index)
        ripple(at: point)
        // A button may have opened, closed or switched tabs or tracks: read them again once the app has caught up.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, self.isActive else { return }
            self.loadTabs()
            self.refreshNowPlaying()
        }
    }

    private func setLevel(_ side: Side, _ value: Float, device: Int) {
        let old = levels[side] ?? value
        guard abs(value - old) >= 0.002 else { return }
        if SliderMath.detentIndex(value) != SliderMath.detentIndex(old) { Haptics.detent(device: device, settings.haptics) }
        levels[side] = value
        SystemControls.setLevel(side, to: value)
    }

    private func setTabFocus(_ focus: Float, device: Int) {
        if Int(focus.rounded()) != Int(tabFocus.rounded()) { Haptics.detent(device: device, settings.haptics) }
        tabFocus = focus
    }

    // MARK: Momentum

    private enum CoastKind: Equatable {
        case level(Side)
        case tabs
    }

    private struct Coast {
        let kind: CoastKind
        var velocity: Float
        let device: Int
        var lastTime: CFTimeInterval
        let timer: Timer
    }

    /// A flick keeps the wheel or carousel rolling, slowing down like an iOS picker, then settling on a notch.
    private func startCoast(_ kind: CoastKind, velocity: Float, device: Int) {
        stopCoast()
        guard abs(velocity) > Momentum.minimumVelocity(kind == .tabs), isActive else {
            if kind == .tabs { tabFocus = tabFocus.rounded() }
            return
        }
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in self?.stepCoast() }
        RunLoop.main.add(timer, forMode: .common)
        coast = Coast(kind: kind, velocity: velocity, device: device, lastTime: CACurrentMediaTime(), timer: timer)
    }

    private func stepCoast() {
        guard var c = coast else { return }
        let now = CACurrentMediaTime()
        let dt = Float(now - c.lastTime)
        c.lastTime = now
        c.velocity = Momentum.decay(c.velocity, dt: dt, tabs: c.kind == .tabs)
        switch c.kind {
        case .level(let side):
            let value = max(0, min(1, (levels[side] ?? 0) + c.velocity * dt))
            setLevel(side, value, device: c.device)
            if value == 0 || value == 1 || abs(c.velocity) < Momentum.stopVelocity(false) { return stopCoast() }
        case .tabs:
            guard case .loaded(let list, _) = tabs, !list.isEmpty else { return stopCoast() }
            let focus = max(0, min(Float(list.count - 1), tabFocus + c.velocity * dt))
            setTabFocus(focus, device: c.device)
            if focus == 0 || focus == Float(list.count - 1) || abs(c.velocity) < Momentum.stopVelocity(true) {
                return stopCoast()
            }
        }
        coast = c
    }

    private func stopCoast() {
        guard let c = coast else { return }
        c.timer.invalidate()
        coast = nil
        if c.kind == .tabs {
            let settled = tabFocus.rounded()
            if settled != tabFocus { Haptics.fire(device: c.device, settings.haptics) }
            tabFocus = settled
        }
    }

    // MARK: Tabs

    private func loadTabs() {
        guard case .tabs(let browser) = layout.center else { return }
        let generation = fetchGeneration
        // Keep the previous list on screen while refreshing the same browser, so reopening doesn't flicker.
        if browser != tabsBrowser { tabs = .loading }
        tabsBrowser = browser
        BrowserTabs.fetch(browser) { [weak self] result in
            guard let self, generation == self.fetchGeneration else { return }
            let wasMoving = self.tracking != nil || self.coast != nil
            self.tabs = result
            guard case .loaded(let list, let active) = result, !list.isEmpty else { return }
            if !wasMoving { self.tabFocus = Float(active) }
            self.tabFocus = min(self.tabFocus, Float(list.count - 1))
            self.captureSnapshot(browser, url: list[active].url)
            for tab in list { self.favicons.load(host: tab.host) { [weak self] in self?.imagesVersion += 1 } }
        }
    }

    /// Switches the browser to the card under `x`. Returns false when there are no tabs to pick.
    private func selectTab(atX x: Float, device: Int, at point: CGPoint) -> Bool {
        guard case .tabs(let browser) = layout.center, case .loaded(let list, _) = tabs, !list.isEmpty else { return false }
        let index = CarouselMath.tappedIndex(fraction: PadGeometry.centerFraction(x: x), focus: tabFocus, count: list.count)
        tabFocus = Float(index)
        tabs = .loaded(tabs: list, active: index)
        BrowserTabs.select(browser, index: index)
        Haptics.fire(device: device, settings.haptics)
        ripple(at: point)
        // Give the page a moment to draw before taking its preview.
        captureSnapshot(browser, url: list[index].url, after: .milliseconds(700))
        return true
    }

    /// Asks for Automation again; if the user already refused, macOS won't prompt, so open the setting instead.
    private func requestPermissionIfNeeded(device: Int, at point: CGPoint) {
        let target: (id: String, name: String)?
        switch layout.center {
        case .tabs(let b) where tabs == .needsPermission: target = (b.bundleID, b.appName)
        case .nowPlaying(let p) where nowPlaying == .needsPermission: target = (p.bundleID, p.appName)
        default: target = nil
        }
        guard let target else { return }
        Haptics.fire(device: device, settings.haptics)
        ripple(at: point)
        Automation.request(bundleID: target.id, name: target.name) { [weak self] granted in
            if granted {
                self?.loadTabs()
                self?.refreshNowPlaying()
            } else {
                Automation.openSettings()
            }
        }
    }

    private func captureSnapshot(_ browser: Browser, url: String, after delay: Duration = .zero) {
        snapshots.capture(browser, url: url, after: delay) { [weak self] in
            self?.imagesVersion += 1
        }
    }

    // MARK: Now playing

    private func startNowPlaying() {
        nowPlayingTimer?.invalidate()
        nowPlayingTimer = nil
        guard case .nowPlaying = layout.center else { return }
        nowPlaying = .loading
        refreshNowPlaying()
        // The view runs the clock between reads; reading every 2 s keeps it honest.
        nowPlayingTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.refreshNowPlaying() }
    }

    private func refreshNowPlaying() {
        guard case .nowPlaying(let p) = layout.center else { return }
        let generation = fetchGeneration
        player.fetch(p) { [weak self] state in
            guard let self, generation == self.fetchGeneration, self.scrubTarget == nil else { return }
            self.nowPlaying = state
            self.imagesVersion += 1
        }
    }

    private func seek(_ p: Player, to seconds: Double, device: Int) {
        player.seek(p, to: seconds)
        Haptics.fire(device: device, settings.haptics)
        if case .playing(let t) = nowPlaying {
            nowPlaying = .playing(Track(title: t.title, artist: t.artist, album: t.album, duration: t.duration,
                                        position: seconds, playing: t.playing, readAt: Date(), artworkURL: t.artworkURL))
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

private extension PadController.Tracking {
    /// Follows the tracked value, smoothing its speed so a flick's momentum isn't one noisy frame.
    mutating func track(_ value: Float) {
        let now = CACurrentMediaTime()
        let dt = Float(now - lastTime)
        guard dt > 0.001 else { return }
        let instant = (value - lastValue) / dt
        velocity = dt > 0.1 ? instant : 0.6 * instant + 0.4 * velocity
        lastValue = value
        lastTime = now
    }
}

private extension Touch {
    var point: CGPoint { CGPoint(x: CGFloat(x), y: CGFloat(y)) }
}

/// How flicks slow down. Levels are 0...1 per second; tabs count in cards per second.
enum Momentum {
    static func minimumVelocity(_ tabs: Bool) -> Float { tabs ? 4 : 0.8 }
    static func stopVelocity(_ tabs: Bool) -> Float { tabs ? 1.2 : 0.06 }

    /// Exponential friction: about a quarter of a second for wheels, a little longer for the carousel.
    static func decay(_ velocity: Float, dt: Float, tabs: Bool) -> Float {
        velocity * exp(-dt / (tabs ? 0.32 : 0.24))
    }
}

/// Scrubbing through a track by swiping the middle sideways.
enum ScrubMath {
    /// A full trackpad width moves two minutes.
    static let secondsPerWidth: Double = 120
    /// The trackpad ticks every five seconds.
    static let stepSeconds: Double = 5

    static func target(from position: Double, dragX: Float, duration: Double) -> Double {
        max(0, min(duration, position + Double(dragX) * secondsPerWidth))
    }

    static func step(_ seconds: Double) -> Int { Int((seconds / stepSeconds).rounded(.down)) }
}

/// Clicks felt in a Force Touch trackpad, played on the trackpad being touched.
enum Haptics {
    /// One wheel notch, tab passing or scrub step.
    static func detent(device: Int, _ strength: HapticStrength) {
        guard let w = strength.detent else { return }
        play(device: device, w, fallback: .alignment)
    }

    /// A button, tab or track control firing.
    static func fire(device: Int, _ strength: HapticStrength) {
        guard let w = strength.fire else { return }
        play(device: device, w, fallback: .levelChange)
    }

    /// The Taptic Engine through MultitouchSupport; the much weaker public API when that is unavailable.
    static func play(device: Int, _ waveform: (actuation: Int32, intensity: Float),
                     fallback: NSHapticFeedbackManager.FeedbackPattern) {
        if !MTShimActuate(Int32(device), waveform.actuation, waveform.intensity) {
            NSHapticFeedbackManager.defaultPerformer.perform(fallback, performanceTime: .now)
        }
    }
}

#if DEBUG
extension PadController {
    /// Puts the pad in a fixed state, for rendering previews and docs media in tests.
    func preview(layout: Layout, levels: [Side: Float], tabs: TabList = .loading, focus: Float = 0,
                 zone: Zone? = nil, touch: CGPoint? = nil, fired: Int? = nil, stroke: [CGPoint] = [],
                 nowPlaying: NowPlayingState = .loading, hints: Bool = false, active: Bool = true) {
        self.layout = layout
        self.levels = levels
        self.tabs = tabs
        self.tabFocus = focus
        self.activeZone = zone
        self.touchPoint = touch
        self.firedButton = fired
        self.stroke = stroke
        self.nowPlaying = nowPlaying
        self.showHints = hints
        self.isActive = active
    }

    func previewScrub(_ target: Double?) {
        scrubTarget = target
    }

    /// Plays the tap ripple at a point.
    func previewRipple(at point: CGPoint) {
        ripple(at: point)
    }
}
#endif
