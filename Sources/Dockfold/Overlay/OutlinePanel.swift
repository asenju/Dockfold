import AppKit

/// How outlines are drawn, as chosen in Settings.
struct OutlineLook: Equatable {
    enum Style: String, CaseIterable { case box, underline }
    enum Weight: String, CaseIterable {
        case thin, regular, bold

        var width: CGFloat {
            switch self {
            case .thin: 1.5
            case .regular: 2.5
            case .bold: 4
            }
        }
    }

    static let stylePreference = "outlineStyle"
    static let weightPreference = "outlineWeight"

    var style = Style.box
    var weight = Weight.regular

    static var current: OutlineLook {
        let defaults = UserDefaults.standard
        return OutlineLook(style: defaults.string(forKey: stylePreference).flatMap(Style.init) ?? .box,
                           weight: defaults.string(forKey: weightPreference).flatMap(Weight.init) ?? .regular)
    }
}

/// A click-through window that floats over the Dock on every Space.
@MainActor
class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(content: NSView) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        isExcludedFromWindowsMenu = true
        animationBehavior = .none
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        isMovable = false
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        setAccessibilityElement(false)
        contentView = content
    }
}

@MainActor
final class OutlinePanel: OverlayPanel {
    private let stroke = OutlineView()
    private var current: OutlineRect?
    private var look = OutlineLook()

    init() { super.init(content: stroke) }

    /// Pay AppKit's drawing and ordering costs before a slide after idle.
    /// The whole window stays below every connected display during this pass.
    func prepare(tint: Tint, look: OutlineLook = .init(), screens: [CGRect]) {
        guard !isVisible, let bottom = screens.map(\.minY).min() else { return }
        let size = current?.frame.size ?? CGSize(width: 120, height: 60)
        let rect = CGRect(origin: CGPoint(x: 0, y: bottom - size.height - 20), size: size)
        present(OutlineRect(frame: rect, visible: rect, tint: tint), look: look, screens: screens)
        displayIfNeeded()
        orderOut(nil)
    }

    func present(_ outline: OutlineRect, look: OutlineLook = .init(), screens: [CGRect]? = nil) {
        guard current != outline || self.look != look || !isVisible else { return }
        // Let the screen edge clip the shape. Resizing a buffered window
        // on every sample forces a redraw during the slide. Only crop the
        // window itself if the hidden portion would land on another screen.
        var bounds = outline.frame.integral
        if outline.frame != outline.visible {
            for screen in screens ?? NSScreen.screens.map(\.frame) {
                let drawn = screen.intersection(outline.frame)
                if !drawn.isEmpty && !outline.visible.contains(drawn) {
                    bounds = outline.visible.integral
                    break
                }
            }
        }
        let rect = outline.frame.offsetBy(dx: -bounds.minX, dy: -bounds.minY)
        if current?.tint == outline.tint, current?.edge == outline.edge, self.look == look,
           stroke.shape == rect, frame.size == bounds.size {
            setFrameOrigin(bounds.origin)
        } else {
            stroke.update(frame: rect, color: NSColor(outline.tint.color), look: look, edge: outline.edge)
            setFrame(bounds, display: true, animate: false)
        }
        current = outline
        self.look = look
        if !isVisible { orderFrontRegardless() }
    }
}

private final class OutlineView: NSView {
    private(set) var shape = CGRect.zero
    private var color = NSColor.clear
    private var look = OutlineLook()
    private var edge = DockEdge.bottom

    func update(frame: CGRect, color: NSColor, look: OutlineLook, edge: DockEdge) {
        shape = frame
        self.color = color
        self.look = look
        self.edge = edge
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        dirtyRect.fill(using: .copy)
        let width = look.weight.width
        let shadow = width + 1.25
        // Keep the whole stroke, shadow included, inside the window.
        let rect = shape.insetBy(dx: shadow / 2 + 0.125, dy: shadow / 2 + 0.125)
        let path: NSBezierPath
        switch look.style {
        case .box:
            let radius = min(17, min(rect.width, rect.height) * 0.32)
            path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        case .underline:
            // One line along the side that faces the screen edge.
            path = NSBezierPath()
            path.lineCapStyle = .round
            switch edge {
            case .bottom:
                path.move(to: CGPoint(x: rect.minX + shadow / 2, y: rect.minY))
                path.line(to: CGPoint(x: rect.maxX - shadow / 2, y: rect.minY))
            case .left, .right:
                let x = edge == .left ? rect.minX : rect.maxX
                path.move(to: CGPoint(x: x, y: rect.minY + shadow / 2))
                path.line(to: CGPoint(x: x, y: rect.maxY - shadow / 2))
            }
        }
        path.lineWidth = shadow
        NSColor.black.withAlphaComponent(0.20).setStroke()
        path.stroke()
        path.lineWidth = width
        (color.blended(withFraction: 0.16, of: .white) ?? color).setStroke()
        path.stroke()
    }
}

/// A group's name in its color, shown while the pointer is over the group.
@MainActor
final class NameTag: OverlayPanel {
    private let badge = BadgeView()
    private var shown: (name: String, tint: Tint, anchor: CGPoint)?

    init() { super.init(content: badge) }

    /// The anchor is the tag's bottom center over a bottom Dock, and its
    /// bottom corner nearest the Dock beside a side Dock.
    func present(_ name: String, tint: Tint, anchor: CGPoint, edge: DockEdge, screen: CGRect) {
        if let shown, shown == (name, tint, anchor), isVisible { return }
        let size = badge.fit(name, color: NSColor(tint.color))
        var origin = anchor
        switch edge {
        case .bottom: origin.x -= size.width / 2
        case .right: origin.x -= size.width
        case .left: break
        }
        origin.x = min(max(origin.x, screen.minX + 4), screen.maxX - size.width - 4)
        setFrame(CGRect(origin: origin, size: size).integral, display: true, animate: false)
        shown = (name, tint, anchor)
        if !isVisible { orderFrontRegardless() }
    }

    func dismiss() {
        if isVisible { orderOut(nil) }
    }
}

private final class BadgeView: NSView {
    private var text = NSAttributedString()
    private var fill = NSColor.clear

    func fit(_ name: String, color: NSColor) -> CGSize {
        // Dark text on light colors, white on the rest.
        let rgb = color.usingColorSpace(.sRGB) ?? color
        let light = 0.299 * rgb.redComponent + 0.587 * rgb.greenComponent + 0.114 * rgb.blueComponent > 0.62
        text = NSAttributedString(string: name, attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: light ? NSColor.black : NSColor.white
        ])
        fill = color
        needsDisplay = true
        let size = text.size()
        return CGSize(width: ceil(size.width) + 20, height: ceil(size.height) + 8)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        dirtyRect.fill(using: .copy)
        fill.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
        let size = text.size()
        text.draw(at: CGPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
    }
}
