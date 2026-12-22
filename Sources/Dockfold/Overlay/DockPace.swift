import Foundation

/// How long the outlines wait before looking at the Dock again. A Dock at rest
/// needs few looks, because the pointer monitor and `wake` report what moves it.
struct DockPace {
    private var alertUntil: TimeInterval = 0

    /// Something happened that can change the Dock within the next few seconds.
    mutating func wake(at now: TimeInterval) { alertUntil = now + 3 }

    /// `unseen` covers what nothing reports: pointer movement over Dockfold's
    /// own window, and a Dock that is still starting.
    func interval(at now: TimeInterval, moving: Bool, nearby: Bool, unseen: Bool,
                  visible: Bool, autohide: Bool) -> TimeInterval {
        if moving { return 1.0 / 120 }
        if nearby { return 1.0 / 60 }
        // An auto-hiding Dock that is still out can leave at any moment.
        if now < alertUntil || unseen || (autohide && visible) { return 0.08 }
        return autohide ? 1 : 2
    }
}
