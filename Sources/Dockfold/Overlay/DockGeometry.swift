import AppKit

// Measurements use a local axis: left to right for a bottom Dock and top to
// bottom for a side Dock. Depth is the exposed distance from the screen edge.
enum DockEdge: String {
    case bottom, left, right

    func length(_ screen: CGRect) -> CGFloat {
        self == .bottom ? screen.width : screen.height
    }

    func point(_ screen: CGRect, along: CGFloat, depth: CGFloat) -> CGPoint {
        switch self {
        case .bottom: CGPoint(x: screen.minX + along, y: screen.minY + depth)
        case .left: CGPoint(x: screen.minX + depth, y: screen.maxY - along)
        case .right: CGPoint(x: screen.maxX - depth, y: screen.maxY - along)
        }
    }

    func along(_ location: CGPoint, in screen: CGRect) -> CGFloat {
        self == .bottom ? location.x - screen.minX : screen.maxY - location.y
    }

    func distance(_ location: CGPoint, from screen: CGRect) -> CGFloat {
        switch self {
        case .bottom: location.y - screen.minY
        case .left: location.x - screen.minX
        case .right: screen.maxX - location.x
        }
    }
}

struct DockCell: Equatable {
    let path: String?
    let start: CGFloat
    let length: CGFloat
}

struct OutlineSpan {
    let start: CGFloat
    let end: CGFloat
    let pitch: CGFloat
    let tint: Tint
    let name: String
}

struct DockBand: Equatable {
    let screen: CGRect
    let edge: DockEdge
    let start: CGFloat
    let length: CGFloat
    var depth: CGFloat

    func outlines(cells: [DockCell], groups: [AppGroup]) -> [OutlineRect] {
        outlines(spans: Self.spans(cells: cells, groups: groups))
    }

    // Membership and tile positions are independent of auto-hide depth.
    static func spans(cells: [DockCell], groups: [AppGroup]) -> [OutlineSpan] {
        var owners: [String: Int] = [:]
        for (index, group) in groups.enumerated() {
            for app in group.apps where owners[app.url.standardizedFileURL.path] == nil {
                owners[app.url.standardizedFileURL.path] = index
            }
        }
        var result: [OutlineSpan] = []
        var i = 0
        while i < cells.count {
            let first = cells[i]
            guard let path = first.path, let owner = owners[path] else { i += 1; continue }
            i += 1
            while i < cells.count, let next = cells[i].path, owners[next] == owner { i += 1 }
            let last = cells[i - 1]
            result.append(OutlineSpan(start: first.start, end: last.start + last.length,
                                      pitch: first.length, tint: groups[owner].tint, name: groups[owner].name))
        }
        return result
    }

    func outlines(spans: [OutlineSpan]) -> [OutlineRect] {
        // The hit region extends 9 pt past the icon square on the inner
        // edge. Center on the square and leave the running dots unobscured.
        let iconEdge = depth - 9
        let inset: CGFloat = 1
        guard iconEdge > inset else { return [] }
        return spans.compactMap { span in
            let p = edge.point(screen, along: start + span.start + inset, depth: iconEdge - span.pitch + inset)
            let q = edge.point(screen, along: start + span.end - inset, depth: iconEdge - inset)
            let frame = CGRect(x: min(p.x, q.x), y: min(p.y, q.y),
                               width: abs(p.x - q.x), height: abs(p.y - q.y))
            let visible = frame.intersection(screen)
            guard !visible.isEmpty else { return nil }
            return OutlineRect(frame: frame, visible: visible, tint: span.tint, edge: edge)
        }
    }

    /// The group whose tiles the pointer is over, while it is inside the Dock.
    func span(at location: CGPoint, in spans: [OutlineSpan]) -> OutlineSpan? {
        guard screen.contains(location), edge.distance(location, from: screen) <= depth else { return nil }
        let along = edge.along(location, in: screen) - start
        return spans.first { along >= $0.start && along < $0.end }
    }

    /// Above a bottom Dock the name clears the Dock's own app label. Beside
    /// a side Dock it sits level with the gap before the group.
    func nameAnchor(_ span: OutlineSpan) -> CGPoint {
        switch edge {
        case .bottom: edge.point(screen, along: start + (span.start + span.end) / 2, depth: depth + 44)
        case .left, .right: edge.point(screen, along: start + span.start - 4, depth: depth + 10)
        }
    }
}

struct OutlineRect: Equatable {
    let frame: CGRect
    let visible: CGRect
    let tint: Tint
    var edge = DockEdge.bottom
}

struct DockPinLayout: Equatable {
    struct Pin: Equatable {
        let path: String?
        let units: CGFloat
    }
    let pins: [Pin]
    let trailingUnits: CGFloat
    let preferredSize: CGFloat
    let recentApps: Bool
    /// Running apps without a pin. Handoff can add a tile without a process.
    var unpinned: Int?

    // Without Accessibility we only infer the pinned part. Finder occupies
    // the first slot. Running apps, folders and Trash affect the pitch but
    // cannot change the order of this prefix.
    func estimatedCells(width: CGFloat, fullDepth: CGFloat) -> [DockCell] {
        guard width > 0, preferredSize > 0 else { return [] }
        let leading: CGFloat = 0.14
        let separator: CGFloat = 0.45
        let fixed = 1 + pins.reduce(0) { $0 + $1.units } + trailingUnits + 1 + separator + 2*leading
        let estimate = min(preferredSize, fullDepth > 34 ? fullDepth - 21 : preferredSize)
        let extra = max(0, width / estimate - fixed)
        let recentSeparator = recentApps && extra > 1.25 ? separator : 0
        var tiles = max(0, (extra - recentSeparator).rounded())
        if let unpinned {
            // The Dock adds 4 pt to the requested icon size, then shrinks
            // tiles to fit. Once exposed, its depth also bounds the pitch
            // (about 21.5 pt of padding, allowing 2 pt for measurement error).
            let maxPitch = min(preferredSize + 4, fullDepth > 34 ? fullDepth - 21.5 + 2 : .infinity)
            let running = CGFloat(unpinned)
            // Prefer the process count. If that would stretch the tiles,
            // try one extra Handoff tile before falling back to estimation.
            if width / (fixed + running) <= maxPitch {
                tiles = running
            } else if width / (fixed + running + 1) <= maxPitch {
                tiles = running + 1
            }
        }
        let units = fixed + recentSeparator + tiles
        let pitch = width / units
        guard (12...160).contains(pitch) else { return [] }
        var offset = 1 + leading
        return pins.map { pin in
            defer { offset += pin.units }
            return DockCell(path: pin.path, start: offset * pitch, length: pin.units * pitch)
        }
    }
}
