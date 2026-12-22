import SwiftUI

@main
struct DockfoldApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("Dockfold", id: "stack") {
            StackView(stack: delegate.stack, library: delegate.library)
                .background(WindowSetup { connect(); delegate.attach($0) })
                .onAppear(perform: connect)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 536, height: 816)
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { openWindow(id: "settings") }
                    .keyboardShortcut(",")
            }
            CommandGroup(replacing: .newItem) {
                Button("Show Dockfold") { openWindow(id: "stack"); delegate.show() }
                    .keyboardShortcut("1")
                Button("Refresh Windows") { delegate.stack.refresh() }
                    .keyboardShortcut("r")
            }
        }
        Window("Dockfold Settings", id: "settings") {
            SettingsView(library: delegate.library) { delegate.updatePresence() }
                .onAppear(perform: connect)
        }
        .windowResizability(.contentSize)
    }

    private func connect() {
        delegate.reopen = { openWindow(id: "stack") }
        delegate.openSettings = { openWindow(id: "settings") }
    }
}

private struct WindowSetup: NSViewRepresentable {
    let attach: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            window.isMovableByWindowBackground = true
            window.styleMask.remove(.miniaturizable)
            window.standardWindowButton(.zoomButton)?.isEnabled = false
            window.collectionBehavior = [.moveToActiveSpace, .fullScreenNone]
            attach(window)
        }
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    nonisolated static let hideDockIcon = "hideDockIcon"

    let stack = WindowStack()
    lazy var library = GroupStore()
    private lazy var outlines = DockOutlines { [weak self] in self?.library.groups ?? [] }
    var reopen: (() -> Void)?
    var openSettings: (() -> Void)?
    weak var panel: NSWindow?
    private var statusItem: NSStatusItem?
    private var quiet = false
    private var observer: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        updatePresence()
        trackCount()
        library.changed = { [weak self] in
            self?.outlines.wake()
            self?.arrangeAfterEdit()
        }
        stack.start()
        outlines.start()
        quiet = Self.launchedAtLogin(NSAppleEventManager.shared().currentAppleEvent)
        if quiet {
            // SwiftUI shows the window before attach can close it. Keep it invisible until then.
            observer = NotificationCenter.default.addObserver(
                forName: NSWindow.didUpdateNotification, object: nil, queue: .main
            ) { note in
                MainActor.assumeIsolated {
                    if let window = note.object as? NSWindow, window.styleMask.contains(.titled) { window.alphaValue = 0 }
                }
            }
        } else {
            NSApp.activate()
        }
    }

    /// loginwindow marks the launch event of a login item.
    nonisolated static func launchedAtLogin(_ event: NSAppleEventDescriptor?) -> Bool {
        event?.eventID == kAEOpenApplication &&
            event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    /// A login launch stays in the background, so its window closes as soon as it exists.
    func attach(_ window: NSWindow) {
        panel = window
        guard quiet else { return }
        quiet = false
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        for open in NSApp.windows where open.styleMask.contains(.titled) {
            open.close()
            open.alphaValue = 1
        }
    }

    private func arrangeAfterEdit() {
        guard UserDefaults.standard.bool(forKey: DockArrangement.autoPreference), !library.groups.isEmpty else { return }
        do { try DockArrangement.planned(for: library.groups).apply() }
        catch { library.problem = error.localizedDescription }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationDidBecomeActive(_ notification: Notification) { stack.refresh() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard panel != nil else { return true }
        show()
        return false
    }

    func show() {
        stack.refresh()
        if let panel { panel.makeKeyAndOrderFront(nil) } else { reopen?() }
        NSApp.activate()
    }

    /// Without a Dock icon, a menu bar icon carries the count and the menu.
    func updatePresence() {
        if hidesDockIcon, statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.button?.image = NSImage(systemSymbolName: "rectangle.stack", accessibilityDescription: "Dockfold")
            item.button?.imagePosition = .imageLeading
            item.menu = NSMenu()
            item.menu?.delegate = self
            statusItem = item
            showCount()
        } else if !hidesDockIcon, let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
        }
        setPolicy(hidesDockIcon ? .accessory : .regular, wasActive: NSApp.isActive)
    }

    private var hidesDockIcon: Bool { UserDefaults.standard.bool(forKey: Self.hideDockIcon) }

    /// macOS deactivates an app that leaves the Dock, and for a second or so
    /// refuses to let it back in. Check that the switch held, then return to
    /// the window the setting was changed in.
    private func setPolicy(_ policy: NSApplication.ActivationPolicy, wasActive: Bool, tries: Int = 6) {
        NSApp.setActivationPolicy(policy)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, policy == (self.hidesDockIcon ? .accessory : .regular) else { return }
            if NSApp.activationPolicy() != policy, tries > 0 {
                self.setPolicy(policy, wasActive: wasActive, tries: tries - 1)
            } else if wasActive, !NSApp.isActive {
                NSApp.activate(ignoringOtherApps: true)
            }
        }
    }

    private func showCount() {
        statusItem?.button?.title = stack.windows.isEmpty ? "" : "\(stack.windows.count)"
    }

    private func trackCount() {
        withObservationTracking { showCount() } onChange: { [weak self] in
            Task { @MainActor in self?.trackCount() }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        fill(menu)
        menu.addItem(.separator())
        menu.addItem(item("Settings…", action: #selector(settings)))
        menu.addItem(withTitle: "Quit Dockfold", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        fill(menu)
        return menu
    }

    private func fill(_ menu: NSMenu) {
        menu.addItem(item("Show Dockfold", action: #selector(present)))
        if !stack.windows.isEmpty {
            menu.addItem(.separator())
            for window in stack.windows {
                let title = "\(window.owner.name)  ·  \(window.title)"
                let option = item(title.count > 68 ? String(title.prefix(67)) + "…" : title, action: #selector(restore(_:)))
                option.representedObject = window
                option.image = icon(window.owner.appURL)
                menu.addItem(option)
            }
        }
        if !library.groups.isEmpty { menu.addItem(.separator()) }
        for group in library.groups {
            let row = NSMenuItem(title: group.name, action: nil, keyEquivalent: "")
            let apps = NSMenu()
            for link in group.apps {
                let option = item(link.name, action: #selector(launch(_:)))
                option.representedObject = link
                option.image = icon(link.url)
                apps.addItem(option)
            }
            row.submenu = apps
            menu.addItem(row)
        }
    }

    private func item(_ title: String, action: Selector) -> NSMenuItem {
        let row = NSMenuItem(title: title, action: action, keyEquivalent: "")
        row.target = self
        return row
    }

    private func icon(_ url: URL?) -> NSImage? {
        guard let url, let image = NSWorkspace.shared.icon(forFile: url.path).copy() as? NSImage else { return nil }
        image.size = NSSize(width: 17, height: 17)
        return image
    }

    @objc private func present() { show() }
    @objc private func settings() {
        openSettings?()
        NSApp.activate()
    }
    @objc private func restore(_ sender: NSMenuItem) {
        if let window = sender.representedObject as? MinimizedWindow { stack.restore(window) }
    }
    @objc private func launch(_ sender: NSMenuItem) {
        if let app = sender.representedObject as? AppLink { library.open(app) }
    }
}
