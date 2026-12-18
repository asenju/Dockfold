import Foundation

/// The Dock can be a frame further along by the time WindowServer presents
/// our panels. Compensate for that delay using only recent changes in depth.
struct DockMotion {
    private var lastDepth: CGFloat?
    private var lastChange: TimeInterval = 0
    private var lead: CGFloat = 0

    mutating func position(depth: CGFloat, at time: TimeInterval, fullDepth: CGFloat) -> CGFloat {
        guard depth > 3 else {
            self = DockMotion()
            return 0
        }
        let elapsed = time - lastChange
        if depth != lastDepth {
            if let lastDepth, elapsed > 0, elapsed < 0.05 {
                let step = depth - lastDepth
                let velocity = step / max(elapsed, 1.0 / 120)
                // Allow about one display frame for sampling and composition.
                let prediction = min(9, max(-9, (velocity * 0.014).rounded()))
                // As the Dock slows, shrinking the lead must not make the
                // outline move backwards while the Dock still moves forward.
                lead = step > 0 ? max(prediction, lead - step) : min(prediction, lead - step)
            } else {
                lead = 0
            }
            lastChange = time
            lastDepth = depth
        } else if elapsed > 0.025 {
            // A repeated reading is common between display refreshes.
            // A stationary Dock must settle exactly on the measured edge.
            lead = 0
        }
        let limit = max(depth, fullDepth)
        return min(limit, max(0, depth + lead))
    }
}
