import AppKit
import ApplicationServices

struct WindowOwner: Equatable {
    let pid: pid_t
    let name: String
    let appURL: URL?

    @MainActor
    static func running() -> [WindowOwner] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, !app.isTerminated,
                  app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
            return WindowOwner(pid: app.processIdentifier, name: app.localizedName ?? "App", appURL: app.bundleURL)
        }
    }
}

struct MinimizedWindow: Identifiable, Equatable {
    let id: UUID
    let owner: WindowOwner
    let title: String
}

enum WindowError: LocalizedError {
    case closed, refused
    var errorDescription: String? {
        switch self {
        case .closed: "That window is no longer minimized."
        case .refused: "The app didn’t restore this window. Try opening it from the app’s Window menu."
        }
    }
}

protocol WindowAccess {
    associatedtype Element: Equatable
    func windows(of pid: pid_t) -> [Element]
    func isMinimized(_ element: Element) -> Bool
    func title(_ element: Element) -> String?
    func restore(_ element: Element) throws
}

struct AccessibilityWindows: WindowAccess {
    private func read<T>(_ name: String, from element: AXUIElement) -> T? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &result) == .success else { return nil }
        return result as? T
    }

    func windows(of pid: pid_t) -> [AXUIElement] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        let elements: [AXUIElement] = read(kAXWindowsAttribute, from: app) ?? []
        for element in elements { AXUIElementSetMessagingTimeout(element, 0.25) }
        return elements
    }

    func isMinimized(_ element: AXUIElement) -> Bool {
        read(kAXMinimizedAttribute, from: element) ?? false
    }

    func title(_ element: AXUIElement) -> String? {
        read(kAXTitleAttribute, from: element)
    }

    func restore(_ element: AXUIElement) throws {
        let result = AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        guard result == .success else { throw WindowError.refused }
        // Some apps allow unminimizing but don't implement AXRaise.
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
    }
}

// AX reads can block while another app is busy. Keep both reads and element
// handles off the main actor. Two windows can have the very same title.
actor WindowService<Access: WindowAccess> {
    private let access: Access
    private var elements: [(window: MinimizedWindow, handle: Access.Element)] = []

    init(_ access: Access) { self.access = access }

    func scan(_ owners: [WindowOwner]) -> [MinimizedWindow] {
        var next: [(window: MinimizedWindow, handle: Access.Element)] = []
        for owner in owners {
            for handle in access.windows(of: owner.pid) where access.isMinimized(handle) {
                if next.contains(where: { $0.window.owner.pid == owner.pid && $0.handle == handle }) { continue }
                let previous = elements.first { $0.window.owner.pid == owner.pid && $0.handle == handle }
                let title = access.title(handle)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let window = MinimizedWindow(id: previous?.window.id ?? UUID(), owner: owner,
                                             title: title.isEmpty ? "Untitled window" : title)
                next.append((window, handle))
            }
        }
        let ranks = Dictionary(uniqueKeysWithValues: elements.enumerated().map { ($1.window.id, $0) })
        next.sort { (ranks[$0.window.id] ?? -1) < (ranks[$1.window.id] ?? -1) }
        elements = next
        return next.map(\.window)
    }

    func restore(_ id: UUID) throws -> WindowOwner {
        guard let entry = elements.first(where: { $0.window.id == id }),
              access.isMinimized(entry.handle) else { throw WindowError.closed }
        try access.restore(entry.handle)
        elements.removeAll { $0.window.id == id }
        return entry.window.owner
    }
}
