import AppKit
import XCTest
@testable import Dockfold

final class NativeWindowTests: XCTestCase {
    @MainActor
    func testRestoreMinimizedWindow() async throws {
        guard ProcessInfo.processInfo.environment["DOCKFOLD_WINDOW_TEST"] == "1" else {
            throw XCTSkip("Use ./script/build_and_run.sh --test for the graphical test.")
        }
        guard AXIsProcessTrusted() else {
            throw XCTSkip("The test runner does not have Accessibility access.")
        }
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let url = root.appending(path: ".build/WindowFixture.app")
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        config.createsNewApplicationInstance = true
        let app = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
        defer { if !app.isTerminated { app.terminate() } }
        let service = WindowService(AccessibilityWindows())
        for _ in 0..<20 {
            try await Task.sleep(for: .milliseconds(250))
            let owners = WindowOwner.running().filter { $0.pid == app.processIdentifier }
            let windows = await service.scan(owners)
            if let target = windows.first(where: { $0.title == "Dockfold window test" }) {
                let second = await service.scan(owners)
                XCTAssertEqual(second, windows)
                _ = try await service.restore(target.id)
                // The helper exits on NSWindow.didDeminiaturizeNotification.
                for _ in 0..<20 where !app.isTerminated {
                    try await Task.sleep(for: .milliseconds(100))
                }
                XCTAssertTrue(app.isTerminated, "The test window did not observe the restore")
                return
            }
        }
        XCTFail("The minimized test window was missing from the stack")
    }
}
