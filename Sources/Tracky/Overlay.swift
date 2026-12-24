import AppKit
import SwiftUI

/// Click-through floating panel that shows the pad while the trigger key is held.
/// The panel stays on screen; the SwiftUI content fades in and out with `PadController.isActive`.
final class OverlayWindow {
    static let size = NSSize(width: 620, height: 440)
    private let panel: NSPanel

    init(controller: PadController) {
        panel = NSPanel(contentRect: NSRect(origin: .zero, size: Self.size),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false // SwiftUI draws the shadow, so it fades with the content
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let host = NSHostingView(rootView: PadView(controller: controller))
        host.sizingOptions = []
        panel.contentView = host
        panel.orderFrontRegardless()
    }

    var windowNumber: Int { panel.windowNumber }

    /// Moves the panel to the bottom of the screen the pointer is on.
    func position() {
        let mouse = NSEvent.mouseLocation
        guard let frame = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame else { return }
        panel.setFrameOrigin(NSPoint(x: frame.midX - Self.size.width / 2, y: frame.minY + 16))
        panel.orderFrontRegardless()
    }
}

// MARK: - Style

private enum Style {
    static let padSize = CGSize(width: 540, height: 338) // a trackpad's 16:10
    static let corner: CGFloat = 32
    static let brightnessTint = Color(red: 1.0, green: 0.74, blue: 0.25)
    static let volumeTint = Color(red: 0.35, green: 0.72, blue: 1.0)
    static let accent = Color(red: 0.62, green: 0.52, blue: 1.0)
    static let spring = Animation.spring(response: 0.3, dampingFraction: 0.86)

    static func tint(_ side: Side) -> Color { side == .left ? brightnessTint : volumeTint }
}

// MARK: - Pad

struct PadView: View {
    @ObservedObject var controller: PadController

    var body: some View {
        VStack(spacing: 12) {
            Spacer(minLength: 0)
            Header(layout: controller.layout)
            ZStack {
                PadBackground()
                TouchGlow(point: controller.touchPoint, tint: glowTint)
                content
                RippleLayer(ripple: controller.ripple)
            }
            .frame(width: Style.padSize.width, height: Style.padSize.height)
            .clipShape(RoundedRectangle(cornerRadius: Style.corner, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Style.corner, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.06)],
                                             startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .shadow(color: .black.opacity(0.45), radius: 30, y: 14)
        }
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.colorScheme, .dark)
        .opacity(controller.isActive ? 1 : 0)
        .scaleEffect(controller.isActive ? 1 : 0.92, anchor: .bottom)
        .offset(y: controller.isActive ? 0 : 16)
        .blur(radius: controller.isActive ? 0 : 6)
        .animation(.spring(response: 0.32, dampingFraction: 0.8), value: controller.isActive)
    }

    private var glowTint: Color {
        if case .slider(let side) = controller.activeZone { return Style.tint(side) }
        return Style.accent
    }

    private var content: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let edge = CGFloat(PadGeometry.edgeWidth) * w
            let rowHeight = CGFloat(1 - PadGeometry.buttonRowBottom) * h

            ZStack(alignment: .topLeading) {
                ForEach(Side.allCases, id: \.self) { side in
                    LevelWheel(side: side, value: controller.levels[side],
                               active: controller.activeZone == .slider(side))
                        .frame(width: edge, height: h)
                        .offset(x: side == .left ? 0 : w - edge)
                }

                ButtonRow(buttons: controller.layout.buttons, activeZone: controller.activeZone,
                          fired: controller.firedButton)
                    .frame(width: w - 2 * edge, height: rowHeight)
                    .offset(x: edge)

                Group {
                    switch controller.layout.center {
                    case .draw:
                        DrawArea(stroke: controller.stroke, active: controller.activeZone == .center)
                    case .tabs(let browser):
                        TabCarousel(list: controller.tabs, focus: controller.tabFocus, browser: browser,
                                    active: controller.activeZone == .center,
                                    snapshots: controller.snapshots, snapshotsVersion: controller.snapshotsVersion)
                    }
                }
                .frame(width: w - 2 * edge, height: h - rowHeight)
                .offset(x: edge, y: rowHeight)
            }
        }
    }
}

/// Dark, softly lit surface that reads the same over any wallpaper.
private struct PadBackground: View {
    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            LinearGradient(colors: [Color(white: 0.09).opacity(0.78), Color(white: 0.03).opacity(0.9)],
                           startPoint: .top, endPoint: .bottom)
            // Ambient colour, like light behind frosted glass.
            Circle().fill(Style.brightnessTint.opacity(0.22)).frame(width: 260).blur(radius: 70).offset(x: -220, y: 120)
            Circle().fill(Style.volumeTint.opacity(0.22)).frame(width: 260).blur(radius: 70).offset(x: 220, y: 120)
            Circle().fill(Style.accent.opacity(0.2)).frame(width: 320).blur(radius: 80).offset(y: -170)
        }
    }
}

private struct Header: View {
    let layout: Layout

    var body: some View {
        HStack(spacing: 8) {
            if let icon = appIcon {
                Image(nsImage: icon).resizable().frame(width: 20, height: 20)
            } else {
                Image(systemName: "sparkles").font(.system(size: 12, weight: .semibold)).foregroundStyle(Style.accent)
            }
            Text(layout.name).font(.system(size: 13, weight: .semibold))
            Text("Right ⌘")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
                .padding(.horizontal, 7).padding(.vertical, 2.5)
                .background(Capsule().fill(.white.opacity(0.1)))
        }
        .foregroundStyle(.white)
        .padding(.leading, 10).padding(.trailing, 8)
        .padding(.vertical, 7)
        .background(Capsule().fill(.ultraThinMaterial))
        .background(Capsule().fill(Color(white: 0.06).opacity(0.75)))
        .overlay(Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
    }

    private var appIcon: NSImage? {
        guard let id = layout.bundleID,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}

// MARK: - Touch feedback

/// Soft light under the finger.
private struct TouchGlow: View {
    let point: CGPoint?
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            if let point {
                Circle()
                    .fill(RadialGradient(colors: [tint.opacity(0.45), tint.opacity(0.12), .clear],
                                         center: .center, startRadius: 0, endRadius: 90))
                    .frame(width: 180, height: 180)
                    .position(x: point.x * geo.size.width, y: (1 - point.y) * geo.size.height)
                    .blendMode(.plusLighter)
                    .transition(.opacity.combined(with: .scale(scale: 0.6)))
                    .animation(.interactiveSpring(response: 0.12, dampingFraction: 0.9), value: point)
            }
        }
        .animation(.easeOut(duration: 0.2), value: point == nil)
        .allowsHitTesting(false)
    }
}

/// A ring that spreads out from each tap.
private struct RippleLayer: View {
    let ripple: (point: CGPoint, count: Int)?

    var body: some View {
        GeometryReader { geo in
            if let ripple {
                Ring()
                    .id(ripple.count)
                    .position(x: ripple.point.x * geo.size.width, y: (1 - ripple.point.y) * geo.size.height)
            }
        }
        .allowsHitTesting(false)
    }

    private struct Ring: View {
        @State private var expanded = false

        var body: some View {
            Circle()
                .strokeBorder(.white.opacity(expanded ? 0 : 0.7), lineWidth: expanded ? 1 : 3)
                .background(Circle().fill(.white.opacity(expanded ? 0 : 0.18)))
                .frame(width: 26, height: 26)
                .scaleEffect(expanded ? 5 : 1)
                .blendMode(.plusLighter)
                .onAppear { withAnimation(.easeOut(duration: 0.5)) { expanded = true } }
        }
    }
}

// MARK: - Edge wheels

/// A drum of numbers that rolls with the level, like an iOS picker wheel.
/// The exact value sits in the selection band; the drum's rows pass behind it.
private struct LevelWheel: View {
    let side: Side
    let value: Float?
    let active: Bool

    /// One row per haptic detent.
    private static let row = SliderMath.detent
    /// Level range visible between the centre and either rim of the drum.
    private static let visibleRange: Float = 0.28

    var body: some View {
        let level = value ?? 0
        let tint = Style.tint(side)
        VStack(spacing: 8) {
            Image(systemName: symbol(for: level))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(active ? tint : .white.opacity(0.65))
                .contentTransition(.symbolEffect(.replace))
                .frame(height: 18)

            GeometryReader { geo in
                let mid = geo.size.height / 2
                let radius = geo.size.height / 2 - 4
                ZStack {
                    ForEach(0...Int((1 / Self.row).rounded()), id: \.self) { i in
                        let v = Float(i) * Self.row
                        let angle = Double((v - level) / Self.visibleRange) * .pi / 2
                        if abs(angle) < .pi / 2 {
                            row(index: i, depth: cos(angle), clearance: abs(v - level))
                                .position(x: geo.size.width / 2, y: mid - radius * CGFloat(sin(angle)))
                        }
                    }

                    // Selection band carrying the exact value, like the highlighted row of a picker.
                    Text(value.map { "\(Int(($0 * 100).rounded()))" } ?? "–")
                        .font(.system(size: 14, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(active ? .white : .white.opacity(0.9))
                        .contentTransition(.numericText(value: Double(level)))
                        .frame(width: geo.size.width - 12, height: 26)
                        .background(Capsule().fill(active ? AnyShapeStyle(tint.opacity(0.55).gradient)
                                                          : AnyShapeStyle(.white.opacity(0.12))))
                        .overlay(Capsule().strokeBorder(active ? tint : .white.opacity(0.18), lineWidth: active ? 1 : 0.75))
                        .shadow(color: active ? tint.opacity(0.7) : .clear, radius: 12)
                        .position(x: geo.size.width / 2, y: mid)
                }
            }
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.25),
                                         .init(color: .black, location: 0.75), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
        }
        .padding(.top, 14)
        .padding(.bottom, 20)
        .scaleEffect(active ? 1.05 : 1)
        .animation(Style.spring, value: active)
        .animation(.interactiveSpring(response: 0.18, dampingFraction: 0.9), value: level)
        .accessibilityElement()
        .accessibilityLabel(side.title)
        .accessibilityValue(value.map { "\(Int(($0 * 100).rounded())) percent" } ?? "unknown")
    }

    /// Every other row carries its percentage (0, 10, 20…); the rest are short ticks.
    /// Rows next to the band fade out so they never clash with the exact value in it.
    @ViewBuilder
    private func row(index: Int, depth: Double, clearance: Float) -> some View {
        let fade = Double(min(1, max(0, (clearance - 0.03) / 0.05)))
        Group {
            if index % 2 == 0 {
                Text("\(index * 5)")
                    .font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.7))
            } else {
                Capsule().fill(.white.opacity(0.45)).frame(width: 10, height: 2)
            }
        }
        .scaleEffect(x: 1, y: max(depth, 0.05))
        .opacity(pow(depth, 1.5) * fade)
    }

    private func symbol(for level: Float) -> String {
        switch side {
        case .left:
            return level < 0.5 ? "sun.min.fill" : "sun.max.fill"
        case .right:
            if level <= 0.001 { return "speaker.slash.fill" }
            return level < 0.34 ? "speaker.wave.1.fill" : level < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        }
    }
}

// MARK: - Buttons

private struct ButtonRow: View {
    let buttons: [PadButton]
    let activeZone: Zone?
    let fired: Int?

    var body: some View {
        HStack(spacing: 7) {
            ForEach(Array(buttons.enumerated()), id: \.offset) { index, button in
                ButtonTile(button: button, pressed: activeZone == .button(index), fired: fired == index)
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }
}

private struct ButtonTile: View {
    let button: PadButton
    let pressed: Bool
    let fired: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        VStack(spacing: 5) {
            Image(systemName: button.symbol)
                .font(.system(size: 17, weight: .semibold))
                .symbolEffect(.bounce, value: fired)
            Text(button.title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(pressed || fired ? 0.95 : 0.6))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            shape.fill(fired ? AnyShapeStyle(Style.accent.gradient)
                             : AnyShapeStyle(.white.opacity(pressed ? 0.18 : 0.07))))
        .overlay(shape.strokeBorder(.white.opacity(pressed ? 0.45 : 0.1), lineWidth: pressed ? 1 : 0.75))
        .shadow(color: pressed || fired ? Style.accent.opacity(0.7) : .clear, radius: 12)
        .scaleEffect(pressed ? 0.93 : 1)
        .animation(.spring(response: 0.2, dampingFraction: 0.65), value: pressed)
        .animation(.easeOut(duration: 0.3), value: fired)
        .accessibilityLabel(button.title)
    }
}

// MARK: - Middle: drawing

private struct DrawArea: View {
    let stroke: [CGPoint]
    let active: Bool

    var body: some View {
        GeometryReader { geo in
            // Map the trackpad's middle region (between the edges, below the button row) onto this view.
            let edge = CGFloat(PadGeometry.edgeWidth), top = CGFloat(PadGeometry.buttonRowBottom)
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(.white.opacity(active ? 0.05 : 0.025))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(.white.opacity(active ? 0.25 : 0.1), style: StrokeStyle(lineWidth: 1, dash: [5, 6])))
                if stroke.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "scribble.variable").font(.system(size: 22, weight: .medium))
                        Text("Draw a shape").font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(.white.opacity(0.35))
                }
                Path { path in
                    let points = stroke.map {
                        CGPoint(x: ($0.x - edge) / (1 - 2 * edge) * geo.size.width,
                                y: (1 - $0.y / top) * geo.size.height)
                    }
                    guard let first = points.first else { return }
                    path.move(to: first)
                    points.dropFirst().forEach { path.addLine(to: $0) }
                }
                .stroke(LinearGradient(colors: [Style.accent, Style.volumeTint], startPoint: .leading, endPoint: .trailing),
                        style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                .shadow(color: Style.accent.opacity(0.8), radius: 8)
            }
            .animation(.easeOut(duration: 0.2), value: active)
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 14)
        .padding(.top, 4)
    }
}

// MARK: - Middle: browser tabs

/// The front window's tabs as a Cover Flow: swipe sideways to browse, tap to switch.
private struct TabCarousel: View {
    let list: TabList
    let focus: Float
    let browser: Browser
    let active: Bool
    let snapshots: TabSnapshots
    /// Not read directly: a new value makes SwiftUI redraw when a preview arrives.
    let snapshotsVersion: Int

    var body: some View {
        Group {
            switch list {
            case .loading:
                ProgressView().controlSize(.small)
            case .needsPermission:
                message("lock.fill", "Tap to let Tracky see \(browser.appName)'s tabs",
                        "macOS asks once for each browser")
            case .failed:
                message("exclamationmark.triangle.fill", "Couldn't read \(browser.appName)'s tabs", nil)
            case .loaded(let tabs, _) where tabs.isEmpty:
                message("square.dashed", "No open tabs", nil)
            case .loaded(let tabs, let showing):
                carousel(tabs: tabs, showing: showing)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func carousel(tabs: [BrowserTab], showing: Int) -> some View {
        GeometryReader { geo in
            let w = geo.size.width
            let cardWidth = CGFloat(CarouselMath.cardWidth) * w
            let cardHeight = cardWidth * 0.62
            let centerY = geo.size.height * 0.42
            let focused = max(0, min(tabs.count - 1, Int(focus.rounded())))

            ZStack {
                ForEach(visibleRange(count: tabs.count), id: \.self) { i in
                    let d = Float(i) - focus
                    let lean = Double(max(-1, min(1, d)))
                    TabCard(tab: tabs[i], snapshot: snapshots.image(for: tabs[i].url),
                            focused: i == focused, showing: i == showing, highlighted: active && i == focused)
                        .frame(width: cardWidth, height: cardHeight)
                        .reflection(height: cardHeight)
                        .rotation3DEffect(.degrees(-lean * 58), axis: (0, 1, 0), anchor: .center, perspective: 0.55)
                        // The focused card is full size; the stacks behind it are a third smaller.
                        .scaleEffect(1 - CGFloat(min(abs(d), 1)) * 0.42)
                        .opacity(Double(max(0, min(1, 3.6 - abs(d)))))
                        .zIndex(-Double(abs(d)))
                        .position(x: w / 2 + CGFloat(CarouselMath.offset(distance: d)) * w, y: centerY)
                }

                VStack(spacing: 2) {
                    Text(tabs[focused].title.isEmpty ? tabs[focused].host : tabs[focused].title)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    Text("\(focused + 1) of \(tabs.count)" + (focused == showing ? " · showing" : " · tap to open"))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                        .contentTransition(.numericText())
                }
                .foregroundStyle(.white)
                .frame(width: w * 0.8)
                .position(x: w / 2, y: geo.size.height - 22)
            }
            .animation(.interactiveSpring(response: 0.32, dampingFraction: 0.84), value: focus)
        }
        .clipped() // keep tilted side cards off the wheels
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.1),
                                     .init(color: .black, location: 0.9), .init(color: .clear, location: 1)],
                             startPoint: .leading, endPoint: .trailing))
    }

    private func visibleRange(count: Int) -> [Int] {
        let center = Int(focus.rounded())
        return Array(max(0, center - 4)...min(count - 1, center + 4))
    }

    private func message(_ symbol: String, _ title: String, _ detail: String?) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 20, weight: .medium)).foregroundStyle(Style.accent)
            Text(title).font(.system(size: 12, weight: .semibold))
            if let detail { Text(detail).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.5)) }
        }
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
    }
}

private struct TabCard: View {
    let tab: BrowserTab
    /// A capture of the page, if this tab has been on screen since Tracky started.
    let snapshot: NSImage?
    let focused: Bool
    let showing: Bool
    let highlighted: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let hue = Self.hue(for: tab.host)
        ZStack(alignment: .bottomLeading) {
            if let snapshot {
                Color.white
                Image(nsImage: snapshot)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .clipped()
            } else {
                shape.fill(LinearGradient(colors: [Color(hue: hue, saturation: 0.6, brightness: 0.75),
                                                   Color(hue: hue + 0.08, saturation: 0.75, brightness: 0.35)],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
                Text(Self.monogram(tab))
                    .font(.system(size: 50, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white.opacity(0.9))
                    .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .offset(y: -12)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(tab.title.isEmpty ? tab.host : tab.title)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                Text(tab.host).font(.system(size: 9, weight: .medium)).opacity(0.7).lineLimit(1)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10).padding(.top, 14).padding(.bottom, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom))
            if showing {
                Circle().fill(.white).frame(width: 7, height: 7)
                    .overlay(Circle().strokeBorder(.black.opacity(0.25), lineWidth: 0.5))
                    .shadow(color: .white, radius: 4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(9)
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(focused ? (highlighted ? 0.95 : 0.6) : 0.15), lineWidth: focused ? 1.5 : 0.75))
        .shadow(color: focused ? Color(hue: hue, saturation: 0.7, brightness: 1).opacity(highlighted ? 0.8 : 0.45) : .black.opacity(0.4),
                radius: focused ? 18 : 6)
    }

    private static func monogram(_ tab: BrowserTab) -> String {
        let source = tab.host.isEmpty ? tab.title : tab.host
        return source.first.map { String($0).uppercased() } ?? "•"
    }

    /// Stable colour per site (String.hashValue is randomized per launch).
    private static func hue(for host: String) -> Double {
        let sum = host.unicodeScalars.reduce(UInt32(7)) { ($0 &* 31) &+ $1.value }
        return Double(sum % 360) / 360
    }
}

private extension View {
    /// The mirrored, fading copy under each card, as in Cover Flow.
    func reflection(height: CGFloat) -> some View {
        overlay(alignment: .top) {
            self.scaleEffect(x: 1, y: -1)
                .mask(LinearGradient(colors: [.black.opacity(0.28), .clear], startPoint: .top, endPoint: .center))
                .offset(y: height + 3)
                .allowsHitTesting(false)
        }
    }
}
