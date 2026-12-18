import SwiftUI

extension Tint {
    var color: Color { Color(red: rgb.red, green: rgb.green, blue: rgb.blue) }
}

@MainActor
enum GroupIcon {
    static func render(_ group: AppGroup) -> NSImage {
        let color = NSColor(group.tint.color)
        let icons = group.apps.prefix(4).map { NSWorkspace.shared.icon(forFile: $0.url.path) }
        return NSImage(size: NSSize(width: 512, height: 512), flipped: false) { _ in
            let shape = NSBezierPath(roundedRect: NSRect(x: 38, y: 38, width: 436, height: 436),
                                     xRadius: 110, yRadius: 110)
            let top = color.blended(withFraction: 0.36, of: .white) ?? color
            let base = color.blended(withFraction: 0.16, of: .black) ?? color
            NSGradient(starting: top, ending: base)?.draw(in: shape, angle: -90)
            NSColor.white.withAlphaComponent(0.45).setStroke()
            shape.lineWidth = 5
            shape.stroke()
            let size: CGFloat = icons.count == 1 ? 360 : 205
            for (i, icon) in icons.enumerated() {
                let x: CGFloat = icons.count == 1 || (icons.count == 3 && i == 2) ? 256 : (i % 2 == 0 ? 158 : 354)
                let y: CGFloat = icons.count <= 2 ? 256 : (i < 2 ? 353 : 159)
                icon.draw(in: NSRect(x: x - size/2, y: y - size/2, width: size, height: size))
            }
            return true
        }
    }
}
