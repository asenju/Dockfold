import AppKit
import XCTest
@testable import Dockfold

final class DockMenuTests: XCTestCase {
    @MainActor
    func testMenuTargetsEachWindowAndApp() async throws {
        let delegate = AppDelegate()
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        delegate.library = GroupStore(root: root)
        var tools = AppGroup(name: "Tools", tint: .mint, apps: [])
        tools.add([URL(fileURLWithPath: "/System/Applications/Calculator.app")])
        try delegate.library.save(tools)
        let owner = WindowOwner(pid: 10, name: "Editor", appURL: nil)
        let first = MinimizedWindow(id: UUID(), owner: owner, title: "Document")
        let second = MinimizedWindow(id: UUID(), owner: owner, title: "Document")
        delegate.stack.windows = [first, second]
        let menu = try XCTUnwrap(delegate.applicationDockMenu(NSApplication.shared))
        let targets = menu.items.compactMap { $0.representedObject as? MinimizedWindow }
        XCTAssertEqual(targets, [first, second])
        let menus = menu.items.compactMap(\.submenu)
        XCTAssertEqual(menus.count, delegate.library.groups.count)
        for (submenu, group) in zip(menus, delegate.library.groups) {
            XCTAssertEqual(submenu.items.compactMap { $0.representedObject as? AppLink }, group.apps)
        }
        for item in menu.items + menus.flatMap(\.items) where !item.isSeparatorItem && item.submenu == nil {
            XCTAssertNotNil(item.action)
            XCTAssertTrue(item.target === delegate)
        }
    }

    @MainActor
    func testMenuBarMenuRebuildsWithSettingsAndQuit() {
        let delegate = AppDelegate()
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        delegate.library = GroupStore(root: root)
        let menu = NSMenu()
        menu.addItem(withTitle: "Stale", action: nil, keyEquivalent: "")
        delegate.menuNeedsUpdate(menu)
        delegate.menuNeedsUpdate(menu)
        XCTAssertEqual(menu.items.map(\.title).filter { $0 == "Show Dockfold" }.count, 1)
        XCTAssertEqual(menu.items.suffix(2).map(\.title), ["Settings…", "Quit Dockfold"])
        XCTAssertFalse(menu.items.contains { $0.title == "Stale" })
    }

    func testOnlyALoginItemLaunchStartsQuietly() {
        func launch(_ reason: OSType?) -> NSAppleEventDescriptor {
            let event = NSAppleEventDescriptor(eventClass: kCoreEventClass, eventID: kAEOpenApplication,
                                               targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID),
                                               transactionID: AETransactionID(kAnyTransactionID))
            if let reason { event.setParam(NSAppleEventDescriptor(enumCode: reason), forKeyword: keyAEPropData) }
            return event
        }
        XCTAssertTrue(AppDelegate.launchedAtLogin(launch(OSType(keyAELaunchedAsLogInItem))))
        XCTAssertFalse(AppDelegate.launchedAtLogin(launch(nil)))
        XCTAssertFalse(AppDelegate.launchedAtLogin(launch(OSType(keyAELaunchedAsServiceItem))))
        XCTAssertFalse(AppDelegate.launchedAtLogin(nil))
    }
}
