import AppKit
import XCTest
@testable import Dockfold

final class GroupStoreTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private let calculator = URL(fileURLWithPath: "/System/Applications/Calculator.app")
    private let calendar = URL(fileURLWithPath: "/System/Applications/Calendar.app")

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: root.path) { try FileManager.default.removeItem(at: root) }
    }

    @MainActor
    func testDropRejectsNonAppsAndDuplicates() async throws {
        var group = AppGroup(name: "Tools", tint: .blue, apps: [])
        group.add([calculator, calendar, calculator, root, URL(fileURLWithPath: "/tmp/Fake.app")])
        XCTAssertTrue(group.valid)
        XCTAssertEqual(group.apps.map(\.name), ["Calculator", "Calendar"])
        group.name = "  ../invalid"
        XCTAssertFalse(group.valid)
    }

    @MainActor
    func testExportAndUpdateAcrossLaunches() async throws {
        let store = GroupStore(root: root)
        var group = AppGroup(name: " Tools ", tint: .amber, apps: [])
        group.add([calculator])
        try store.save(group)
        let saved = try XCTUnwrap(store.groups.last)
        XCTAssertEqual(saved.name, "Tools")
        let folder = try store.export(saved)
        let reloaded = GroupStore(root: root)
        XCTAssertEqual(reloaded.groups, store.groups)
        group.add([calendar])
        group.tint = .rose
        try reloaded.save(group)
        let alias = folder.appending(path: "Calendar")
        let resolved = try URL(resolvingAliasFileAt: alias, options: [.withoutUI, .withoutMounting])
        XCTAssertEqual(resolved.path, calendar.path)
        XCTAssertEqual(GroupStore(root: root).groups.last?.tint, .rose)
        reloaded.remove(group.id)
        XCTAssertFalse(GroupStore(root: root).groups.contains { $0.id == group.id })
        XCTAssertTrue(FileManager.default.fileExists(atPath: alias.path))
    }

    @MainActor
    func testBrokenSettingsNeverOverwritten() async throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appending(path: "Groups.json")
        let original = Data("invalid".utf8)
        try original.write(to: file)
        let store = GroupStore(root: root)
        XCTAssertNotNil(store.problem)
        var group = AppGroup(name: "Tools", tint: .blue, apps: [])
        group.add([calculator])
        XCTAssertThrowsError(try store.save(group))
        XCTAssertEqual(try Data(contentsOf: file), original)
    }

    func testCustomColorsSaveAsHexBesideThePresets() throws {
        let custom = Tint(red: 1, green: 0.5, blue: 0)
        XCTAssertEqual(custom.rawValue, "#FF8000")
        XCTAssertEqual(custom.rgb.green, 128.0 / 255, accuracy: 0.001)
        XCTAssertEqual(Tint.allCases.count, 6)
        let saved = try JSONEncoder().encode([Tint.violet, custom])
        XCTAssertEqual(String(decoding: saved, as: UTF8.self), ##"["violet","#FF8000"]"##)
        XCTAssertEqual(try JSONDecoder().decode([Tint].self, from: saved), [.violet, custom])
        for bad in ["teal", "#FF80", "#GG8000", "#-F8000", ""] {
            XCTAssertNil(Tint(rawValue: bad), bad)
            XCTAssertThrowsError(try JSONDecoder().decode([Tint].self, from: Data(#"["\#(bad)"]"#.utf8)))
        }
    }
}
