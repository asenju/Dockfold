import AppKit
import ApplicationServices
import Observation

@MainActor @Observable
final class WindowStack {
    var windows: [MinimizedWindow] = []
    var authorized = AXIsProcessTrusted()
    var refreshing = false
    var restoring: UUID?
    var problem: String?
    var compactDock = false

    private let service = WindowService(AccessibilityWindows())
    private var timer: Timer?

    func start() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.authorized || NSApp.isActive else { return }
                self.refresh()
            }
        }
        timer?.tolerance = 0.4
    }

    func refresh() {
        guard !refreshing, restoring == nil else { return }
        compactDock = CFPreferencesGetAppBooleanValue(
            "minimize-to-application" as CFString, "com.apple.dock" as CFString, nil
        )
        authorized = AXIsProcessTrusted()
        guard authorized else {
            if !windows.isEmpty {
                display([])
                Task { _ = await service.scan([]) }
            }
            return
        }
        refreshing = true
        Task {
            let result = await service.scan(WindowOwner.running())
            display(AXIsProcessTrusted() ? result : [])
            refreshing = false
        }
    }

    private func display(_ result: [MinimizedWindow]) {
        guard windows != result else { return }
        windows = result
        NSApp.dockTile.badgeLabel = result.isEmpty ? nil : String(result.count)
    }

    func restore(_ window: MinimizedWindow) {
        guard restoring == nil else { return }
        restoring = window.id
        Task {
            defer { restoring = nil; refresh() }
            do {
                let owner = try await service.restore(window.id)
                guard let app = NSRunningApplication(processIdentifier: owner.pid) else { throw WindowError.closed }
                if app.isHidden { app.unhide() }
                NSApp.yieldActivation(to: app)
                if !app.activate(from: .current) { app.activate() }
                display(windows.filter { $0.id != window.id })
                NSApp.mainWindow?.orderOut(nil)
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    func requestAccess() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        if !AXIsProcessTrustedWithOptions([key: true] as CFDictionary) {
            openSettings("com.apple.preference.security?Privacy_Accessibility")
        } else {
            refresh()
        }
    }

    func openDockSettings() {
        openSettings("com.apple.Desktop-Settings.extension")
    }

    private func openSettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:" + pane), !NSWorkspace.shared.open(url) {
            problem = "Open System Settings from the Apple menu to change this setting."
        }
    }
}
