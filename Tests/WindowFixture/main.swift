import AppKit

// Standalone process for the optional cross-app Accessibility test.
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let window = NSWindow(
    contentRect: .init(x: 80, y: 80, width: 250, height: 120),
    styleMask: [.titled, .miniaturizable, .closable], backing: .buffered, defer: false
)
window.title = "Dockfold window test"
window.orderFront(nil)
DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { window.miniaturize(nil) }
let observer = NotificationCenter.default.addObserver(
    forName: NSWindow.didDeminiaturizeNotification, object: window, queue: .main
) { _ in
    NSApp.terminate(nil)
}
DispatchQueue.main.asyncAfter(deadline: .now() + 25) { NSApp.terminate(nil) }
app.run()
