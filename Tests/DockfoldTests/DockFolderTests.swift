import AppKit
import XCTest
@testable import Dockfold

final class DockFolderTests: XCTestCase {
    private let files = FileManager.default
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    override func tearDownWithError() throws {
        if files.fileExists(atPath: root.path) { try files.removeItem(at: root) }
    }

    private func link(_ app: String, as title: String? = nil) -> AppLink {
        AppLink(name: title ?? app, url: URL(fileURLWithPath: "/System/Applications/\(app).app"), bundleID: nil)
    }

    @MainActor
    func testAliasesAndRenameKeepTheSameFolder() async throws {
        let exporter = DockFolder(root: root)
        let icon = NSWorkspace.shared.icon(forFile: link("Calculator").url.path)
        let calculator = link("Calculator")
        let calendar = link("Calendar", as: "Calculator")
        var group = AppGroup(name: "Tools", tint: .mint, apps: [calculator, calendar, calculator])
        XCTAssertFalse(exporter.exists(for: group))
        let folder = try exporter.sync(group, icon: icon)
        XCTAssertTrue(exporter.exists(for: group))
        let original = try files.attributesOfItem(atPath: folder.path)[.systemFileNumber] as? UInt64
        for (label, link) in [("Calculator", calculator), ("Calculator 2", calendar)] {
            let alias = folder.appendingPathComponent(label)
            let destination = try URL(resolvingAliasFileAt: alias, options: [.withoutUI, .withoutMounting])
            XCTAssertEqual(destination.path, link.url.path)
        }
        XCTAssertFalse(files.fileExists(atPath: folder.appendingPathComponent("Calculator 3").path))
        group.name = "Favorites"
        group.apps = [calculator]
        let renamed = try exporter.sync(group, icon: icon)
        XCTAssertEqual(renamed.lastPathComponent, "Favorites")
        XCTAssertEqual(try files.attributesOfItem(atPath: renamed.path)[.systemFileNumber] as? UInt64, original)
        XCTAssertFalse(files.fileExists(atPath: renamed.appendingPathComponent("Calculator 2").path))
        XCTAssertTrue(files.fileExists(atPath: calculator.url.path))
        XCTAssertTrue(files.fileExists(atPath: calendar.url.path))
    }

    @MainActor
    func testUserFilesAndReplacedAliasesSurviveEdits() async throws {
        let exporter = DockFolder(root: root)
        let icon = NSWorkspace.shared.icon(forFile: link("Calculator").url.path)
        var group = AppGroup(name: "My Apps", tint: .rose, apps: [link("Calculator")])
        let folder = try exporter.sync(group, icon: icon)
        let replacement = folder.appendingPathComponent("Calculator")
        let added = folder.appendingPathComponent("Calendar")
        let contents = Data("keep me".utf8)
        try contents.write(to: replacement, options: .atomic)
        try contents.write(to: added)
        group.apps.append(link("Calendar"))
        _ = try exporter.sync(group, icon: icon)
        for url in [replacement, added] {
            XCTAssertEqual(try Data(contentsOf: url), contents)
            let alias = folder.appendingPathComponent(url.lastPathComponent + " 2")
            XCTAssertTrue(try alias.resourceValues(forKeys: [.isAliasFileKey]).isAliasFile == true)
        }
    }

    @MainActor
    func testRejectsUnsafeNamesAndRedirectedFolder() async throws {
        let exporter = DockFolder(root: root)
        let icon = NSWorkspace.shared.icon(forFile: link("Calculator").url.path)
        var group = AppGroup(name: "../Escape", tint: .blue, apps: [link("Calculator")])
        XCTAssertThrowsError(try exporter.sync(group, icon: icon))
        group.name = "Group.JSON"
        XCTAssertThrowsError(try exporter.sync(group, icon: icon))
        XCTAssertFalse(exporter.exists(for: group))
        group.name = "Utilities"
        let folder = try exporter.sync(group, icon: icon)
        let other = root.appendingPathComponent("Other", isDirectory: true)
        try files.moveItem(at: folder, to: other)
        try files.createSymbolicLink(at: folder, withDestinationURL: other)
        group.apps = []
        XCTAssertThrowsError(try exporter.sync(group, icon: icon))
        XCTAssertTrue(files.fileExists(atPath: other.appendingPathComponent("Calculator").path))
    }
}
