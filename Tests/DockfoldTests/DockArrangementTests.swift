import XCTest
@testable import Dockfold

final class DockArrangementTests: XCTestCase {
    typealias Tile = DockArrangement.Tile
    private let root = URL(fileURLWithPath: "/test/Folders")

    private func pin(_ name: String) -> Tile {
        ["tile-type": "file-tile", "tile-data": ["bundle-identifier": name, "book": Data([1, 2, 3])]]
    }

    private func group(_ apps: String...) -> AppGroup {
        AppGroup(name: "Tools", tint: .blue, apps: apps.map {
            AppLink(name: $0, url: URL(fileURLWithPath: "/test/\($0).app"), bundleID: $0)
        })
    }

    func testThreeBlocksPreserveEveryPinAndShareBoundaries() throws {
        let apps = ["Browser", "Editor", "Shell", "Notes", "Calls", "Calendar", "Chat", "Mail", "Other"].map(pin)
        let groups = [group("Shell", "Editor"), group("Calls", "Notes"), group("Chat", "Mail")]
        let result = try DockArrangement(pins: ["persistent-apps": apps, "persistent-others": []],
                                         groups: groups, folderRoot: root)
        let placed = try XCTUnwrap(result.after["persistent-apps"])
        XCTAssertEqual(result.addedGaps, 5)
        XCTAssertEqual(placed.indices.filter { placed[$0]["tile-type"] as? String == "small-spacer-tile" }, [1,4,7,9,12])
        XCTAssertTrue(NSArray(array: placed.filter { $0["tile-type"] as? String == "file-tile" }).isEqual(to: apps))
        let repeatPlan = try DockArrangement(pins: result.after, groups: groups, folderRoot: root)
        XCTAssertFalse(repeatPlan.changed)
    }

    func testGapWidthAppliesOnlyBesideGroups() throws {
        // The Dock rewrites spacers with a label after it restarts.
        func spacer(_ type: String) -> Tile { ["tile-type": type, "tile-data": ["file-label": ""]] }
        func types(_ plan: DockArrangement) -> [String] {
            plan.after["persistent-apps"]!.map {
                ($0["tile-data"] as? Tile)?["bundle-identifier"] as? String ?? $0["tile-type"] as! String
            }
        }
        let own = spacer("spacer-tile")
        let apps = [pin("Mail"), own, pin("Browser"), spacer("small-spacer-tile"), pin("Editor"), pin("Shell"),
                    spacer("small-spacer-tile"), pin("Chat")]
        let pins = ["persistent-apps": apps, "persistent-others": []]
        let groups = [group("Editor", "Shell")]

        let narrow = try DockArrangement(pins: pins, groups: groups, folderRoot: root, gap: .narrow)
        XCTAssertFalse(narrow.changed)

        let none = try DockArrangement(pins: pins, groups: groups, folderRoot: root, gap: .off)
        XCTAssertEqual(types(none), ["Mail", "spacer-tile", "Browser", "Editor", "Shell", "Chat"])
        XCTAssertEqual(none.addedGaps, -2)
        XCTAssertFalse(try DockArrangement(pins: none.after, groups: groups, folderRoot: root, gap: .off).changed)

        let wide = try DockArrangement(pins: pins, groups: groups, folderRoot: root, gap: .wide)
        XCTAssertEqual(types(wide), ["Mail", "spacer-tile", "Browser", "spacer-tile", "Editor", "Shell", "spacer-tile", "Chat"])
        XCTAssertTrue(NSDictionary(dictionary: wide.after["persistent-apps"]![1]).isEqual(to: own))
        XCTAssertFalse(try DockArrangement(pins: wide.after, groups: groups, folderRoot: root, gap: .wide).changed)

        let back = try DockArrangement(pins: none.after, groups: groups, folderRoot: root, gap: .narrow)
        XCTAssertEqual(types(back), ["Mail", "spacer-tile", "Browser", "small-spacer-tile", "Editor", "Shell", "small-spacer-tile", "Chat"])
    }

    func testUndoReadsTheNewestPinBackup() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        XCTAssertNil(DockArrangement.lastBackup(in: folder))
        let pins = ["persistent-apps": [pin("Editor")], "persistent-others": [Tile]()]
        for (name, age) in [("Pins-old.plist", -90.0), ("Pins-new.plist", -10.0), ("Notes.plist", 0)] {
            let url = folder.appending(path: name)
            try PropertyListSerialization.data(fromPropertyList: pins, format: .binary, options: 0).write(to: url)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: age)], ofItemAtPath: url.path)
        }
        let last = try XCTUnwrap(DockArrangement.lastBackup(in: folder))
        XCTAssertEqual(last.url.lastPathComponent, "Pins-new.plist")
        XCTAssertTrue(NSDictionary(dictionary: try DockArrangement.pins(in: last.url)).isEqual(to: pins))
        let broken = folder.appending(path: "Pins-broken.plist")
        try PropertyListSerialization.data(fromPropertyList: ["persistent-apps": [pin("Editor")]], format: .binary, options: 0).write(to: broken)
        XCTAssertThrowsError(try DockArrangement.pins(in: broken))
    }

    func testOnlyMatchingFolderIsUnpinned() throws {
        let tools = group("Editor", "Shell")
        func folder(_ path: URL) -> Tile {
            ["tile-type": "directory-tile", "tile-data": ["file-data": ["_CFURLString": path.absoluteString]]]
        }
        let exact = folder(root.appending(path: tools.id.uuidString).appending(path: "Tools/"))
        let other = folder(root.appending(path: "Elsewhere/Tools/"))
        let spacer: Tile = ["tile-type": "spacer-tile"]
        let pins = ["persistent-apps": [pin("Start"), spacer, pin("Editor"), pin("Other"), pin("Shell")],
                    "persistent-others": [other, exact]]
        let plan = try DockArrangement(pins: pins, groups: [tools], folderRoot: root)
        XCTAssertEqual(plan.unpinnedFolders, 1)
        XCTAssertTrue(NSArray(array: plan.after["persistent-others"]!).isEqual(to: [other]))
        XCTAssertEqual(plan.addedGaps, 1)
        let apps = try XCTUnwrap(plan.after["persistent-apps"])
        XCTAssertTrue(NSDictionary(dictionary: apps[3]).isEqual(to: pin("Shell")))
    }

    func testMissingOrAmbiguousPinsLeaveLayoutAlone() {
        let pins = ["persistent-apps": [pin("Editor")], "persistent-others": []]
        for groups in [[group("Editor", "Shell")], [group("Editor"), group("Editor")], []] {
            XCTAssertThrowsError(try DockArrangement(pins: pins, groups: groups, folderRoot: root))
        }
    }
}
