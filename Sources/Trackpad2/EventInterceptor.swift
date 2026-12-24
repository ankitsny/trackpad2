import AppKit

/// Watches the trigger key and, while the pad is active, keeps one-finger pointer motion and clicks
/// away from other apps. Scrolling, pinching and swipes are never touched.
final class EventInterceptor {
    /// The key, or keys held together, that turn the pad on.
    var trigger = TriggerKey.rightCommand

    /// Called on the main thread when the pad turns on or off.
    var onActiveChange: ((Bool) -> Void)?
    /// Called on the main thread when the trackpad clicks (physically, or by tap to click) while the pad is active.
    /// Return true when the pad used the click; false lets the Mac's own click through.
    var onClick: (() -> Bool)?

    /// Until then the trigger is ignored: the website's demo page is using the key itself.
    var pausedUntil = Date.distantPast

    private(set) var isActive = false
    private var keyHeld = false
    /// Set when another key is pressed with the trigger (for example Right ⌘+C): the user is typing a shortcut.
    private var cancelled = false
    private var anchor = CGPoint.zero
    /// Clicks swallowed while active, so their matching mouse-up is swallowed too and nothing else is.
    private var swallowedButtons = Set<CGEventType.RawValue>()
    private var tap: CFMachPort?

    var isRunning: Bool { tap != nil }

    /// Fails when the app lacks Accessibility permission.
    func start() -> Bool {
        guard tap == nil else { return true }
        let types: [CGEventType] = [.flagsChanged, .keyDown, .mouseMoved,
                                    .leftMouseDown, .leftMouseUp, .leftMouseDragged,
                                    .rightMouseDown, .rightMouseUp, .rightMouseDragged]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                          options: .defaultTap, eventsOfInterest: mask,
                                          callback: { _, type, event, refcon in
                                              let me = Unmanaged<EventInterceptor>.fromOpaque(refcon!).takeUnretainedValue()
                                              return me.handle(type, event)
                                          }, userInfo: refcon) else { return false }
        self.tap = tap
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    /// Always called on the main run loop.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        // Shortcuts the pad itself sends must reach the app and must not count as the user typing.
        if SyntheticEvents.isSynthetic(event) { return pass }
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return pass

        case .flagsChanged:
            var held = trigger.isHeld(event.flags.rawValue)
            if held && !keyHeld && Date() < pausedUntil { held = false }
            if held != keyHeld {
                keyHeld = held
                cancelled = false
                update()
            }
            return pass

        case .keyDown:
            if keyHeld && !cancelled {
                cancelled = true
                update()
            }
            return pass

        case .mouseMoved, .leftMouseDragged, .rightMouseDragged:
            guard isActive else { return pass }
            // Backup for the pointer detach in update(): put the cursor back if it moved anyway.
            if hypot(event.location.x - anchor.x, event.location.y - anchor.y) > 0.5 {
                CGWarpMouseCursorPosition(anchor)
            }
            return nil

        case .leftMouseDown, .rightMouseDown:
            guard isActive else { return pass }
            if type == .leftMouseDown, onClick?() == false { return pass }
            swallowedButtons.insert(type.rawValue)
            return nil

        case .leftMouseUp, .rightMouseUp:
            let down: CGEventType = type == .leftMouseUp ? .leftMouseDown : .rightMouseDown
            return swallowedButtons.remove(down.rawValue) != nil ? nil : pass

        default:
            return pass
        }
    }

    private func update() {
        let active = keyHeld && !cancelled
        guard active != isActive else { return }
        isActive = active
        if active {
            anchor = CGEvent(source: nil)?.location ?? .zero
        }
        // Detach the pointer from the trackpad while the pad is active, and hide it: it can't move
        // and would only sit on top of the pad.
        CGAssociateMouseAndMouseCursorPosition(active ? 0 : 1)
        Pointer.setHidden(active)
        onActiveChange?(active)
    }

    /// Restores normal pointer behaviour; call before quitting.
    func shutdown() {
        if isActive { CGAssociateMouseAndMouseCursorPosition(1) }
        Pointer.setHidden(false)
        isActive = false
    }
}

/// Hides the pointer while Trackpad2 is in the background. macOS only lets the frontmost app hide
/// it unless the app's window-server connection sets the private "SetsCursorInBackground" property.
enum Pointer {
    private static var hidden = false

    private typealias DefaultConnection = @convention(c) () -> Int32
    private typealias SetProperty = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32

    private static let allowInBackground: Void = {
        let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
        guard let c = dlsym(rtldDefault, "_CGSDefaultConnection"), let p = dlsym(rtldDefault, "CGSSetConnectionProperty") else {
            log.error("can't hide the pointer in the background on this macOS")
            return
        }
        let connection = unsafeBitCast(c, to: DefaultConnection.self)()
        _ = unsafeBitCast(p, to: SetProperty.self)(connection, connection, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
    }()

    /// Hide and show are counted by macOS, so this keeps exactly one hide outstanding at most.
    static func setHidden(_ hide: Bool) {
        guard hide != hidden else { return }
        _ = allowInBackground
        hidden = hide
        if hide { CGDisplayHideCursor(CGMainDisplayID()) } else { CGDisplayShowCursor(CGMainDisplayID()) }
    }
}
