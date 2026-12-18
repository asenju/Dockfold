import XCTest
@testable import Dockfold

private final class FakeWindows: WindowAccess {
    var handles = [10, 11, 12, 11]
    var minimized: Set<Int> = [10, 11]
    var title = "Same title"
    var refuse = false

    func windows(of pid: pid_t) -> [Int] { handles }
    func isMinimized(_ element: Int) -> Bool { minimized.contains(element) }
    func title(_ element: Int) -> String? { title }
    func restore(_ element: Int) throws {
        if refuse { throw WindowError.refused }
        minimized.remove(element)
    }
}

final class WindowServiceTests: XCTestCase {
    private let owner = WindowOwner(pid: 1, name: "Test App", appURL: nil)

    func testRestoreOnlySelectedWindowDespiteIdenticalTitles() async throws {
        let backend = FakeWindows()
        let service = WindowService(backend)
        let stack = await service.scan([owner])
        XCTAssertEqual(stack.count, 2)
        XCTAssertNotEqual(stack[0].id, stack[1].id)
        let app = try await service.restore(stack[1].id)
        XCTAssertEqual(app, owner)
        XCTAssertEqual(backend.minimized, [10])
        let remaining = await service.scan([owner])
        XCTAssertEqual(remaining, [stack[0]])
    }

    func testNewFirstStableOrderAndFallbackTitle() async {
        let backend = FakeWindows()
        let service = WindowService(backend)
        let first = await service.scan([owner])
        backend.handles.reverse()
        backend.minimized.insert(12)
        backend.title = "  "
        let next = await service.scan([owner])
        XCTAssertEqual(next.count, 3)
        XCTAssertEqual(next.dropFirst().map(\.id), first.map(\.id))
        XCTAssertEqual(next.first?.title, "Untitled window")
    }

    func testStaleIDsAndAlreadyRestoredWindows() async throws {
        let backend = FakeWindows()
        let service = WindowService(backend)
        let stack = await service.scan([owner])
        backend.minimized.remove(10)
        do {
            _ = try await service.restore(stack[0].id)
            XCTFail("Window was no longer minimized")
        } catch WindowError.closed {}
        _ = await service.scan([])
        do {
            _ = try await service.restore(stack[1].id)
            XCTFail("App had already quit")
        } catch WindowError.closed {}
        XCTAssertEqual(backend.minimized, [11])
    }

    func testFailedRestoreKeepsItem() async throws {
        let backend = FakeWindows()
        backend.refuse = true
        let service = WindowService(backend)
        let first = await service.scan([owner])
        do {
            _ = try await service.restore(first[0].id)
            XCTFail("Should report a refused restore")
        } catch WindowError.refused {}
        let current = await service.scan([owner])
        XCTAssertEqual(current, first)
    }
}
