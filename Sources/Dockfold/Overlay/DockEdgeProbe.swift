import AppKit

enum DockEdgeProbe {
    // Accessibility can return fully exposed frames even with auto-hide on.
    // Measure the Dock window's actual mouse region instead of using its
    // full-screen WindowServer bounds. Never synthesize or intercept clicks.
    static func measure(screen: CGRect, edge: DockEdge, previous: DockBand?,
                        hits: (CGPoint) -> Bool) -> DockBand? {
        let width = edge.length(screen)
        let mid = floor(width / 2)
        func contains(_ along: CGFloat, _ depth: CGFloat) -> Bool {
            hits(edge.point(screen, along: along, depth: depth))
        }
        guard contains(mid, 3) else { return nil }
        let last = previous.flatMap { $0.screen == screen && $0.edge == edge ? $0 : nil }
        func extent(_ known: CGFloat?, max: CGFloat, inside: (CGFloat) -> Bool) -> CGFloat {
            if let known, inside(known-1), !inside(known) { return known }
            var lo: CGFloat = 0
            var hi = max
            while hi - lo > 1 {
                let test = floor((lo+hi)/2)
                if inside(test) { lo = test } else { hi = test }
            }
            return hi
        }
        let depth = extent(last?.depth, max: 320) { contains(mid, $0) }
        guard depth > 3, depth < 320 else { return nil }
        let cross = min(25, max(3, floor(depth/2)))
        let left = extent(last.map { mid-$0.start+1 }, max: mid+1) { contains(mid-$0, cross) }
        let right = extent(last.map { $0.start+$0.length-mid }, max: width-mid) { contains(mid+$0, cross) }
        guard left + right > 80 else { return nil }
        return DockBand(screen: screen, edge: edge, start: mid-left+1, length: left+right-1, depth: depth)
    }
}
