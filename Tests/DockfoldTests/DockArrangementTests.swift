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

    func testSavedPinsListNewestFirstAndMarkTheOriginal() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        XCTAssertTrue(DockArrangement.saved(in: folder).isEmpty)
        XCTAssertTrue(DockArrangement.saved(in: folder.appending(path: "Missing")).isEmpty)
        let pins = ["persistent-apps": [pin("Editor")], "persistent-others": [Tile]()]
        // The names version 1.0.0 gives its backups, plus files that aren't backups.
        let names = (0..<12).map { _ in "Pins-\(UUID().uuidString).plist" }
        for (index, name) in (names + ["Notes.plist", "Pins-notes.txt"]).enumerated() {
            let url = folder.appending(path: name)
            try PropertyListSerialization.data(fromPropertyList: pins, format: .binary, options: 0).write(to: url)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: Double(index - 100))], ofItemAtPath: url.path)
        }
        let saved = DockArrangement.saved(in: folder)
        XCTAssertEqual(saved.map(\.url.lastPathComponent), names.reversed())
        XCTAssertEqual(saved.filter(\.original).map(\.url.lastPathComponent), [names[0]])
        XCTAssertTrue(NSDictionary(dictionary: try DockArrangement.pins(in: saved[0].url)).isEqual(to: pins))
        let broken = folder.appending(path: "Pins-broken.plist")
        try PropertyListSerialization.data(fromPropertyList: ["persistent-apps": [pin("Editor")]], format: .binary, options: 0).write(to: broken)
        XCTAssertThrowsError(try DockArrangement.pins(in: broken))
    }

    @MainActor
    func testOriginalDockComesBackAfterManyChanges() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = ["persistent-apps": ["Browser", "Editor", "Notes", "Shell"].map(pin), "persistent-others": [Tile]()]
        var pins = original
        var restarts = 0
        var savedBeforeWrite: [Int] = []
        let dock = DockArrangement.Dock(backups: folder, read: { pins }, save: { changes in
            savedBeforeWrite.append(DockArrangement.saved(in: folder).count)
            pins.merge(changes) { $1 }
            return true
        }, restart: { { restarts += 1; return true } })

        for gap in [DockGap.narrow, .wide, .off] {
            try DockArrangement(pins: pins, groups: [group("Editor", "Shell")], folderRoot: root, gap: gap).apply(to: dock)
        }
        let arranged = pins
        XCTAssertEqual(DockArrangement.saved(in: folder).count, 3)

        let first = try XCTUnwrap(DockArrangement.saved(in: folder).last)
        XCTAssertTrue(first.original)
        try DockArrangement.restore(first.url, to: dock)
        XCTAssertTrue(NSDictionary(dictionary: pins).isEqual(to: original))
        // The arranged pins were saved before the restore, so it can be undone.
        XCTAssertTrue(NSDictionary(dictionary: try DockArrangement.pins(in: DockArrangement.saved(in: folder)[0].url)).isEqual(to: arranged))
        XCTAssertThrowsError(try DockArrangement.restore(first.url, to: dock))
        XCTAssertEqual(DockArrangement.saved(in: folder).count, 4)

        for _ in 0..<20 { try DockArrangement.restore(DockArrangement.saved(in: folder)[0].url, to: dock) }
        XCTAssertEqual(DockArrangement.saved(in: folder).last?.url, first.url)
        XCTAssertEqual(savedBeforeWrite, Array(1...24))
        XCTAssertEqual(restarts, 24)
    }

    func testPreviewNamesEveryUnpinnedAppAndPinsItWithItsGroup() throws {
        let pins = ["persistent-apps": ["Browser", "Editor", "Mail"].map(pin), "persistent-others": [Tile]()]
        let groups = [group("Notes", "Editor", "Shell"), group("Chat", "Calls")]
        XCTAssertThrowsError(try DockArrangement(pins: pins, groups: groups, folderRoot: root)) { error in
            for app in ["Notes", "Shell", "Chat", "Calls"] { XCTAssertTrue(error.localizedDescription.contains(app), app) }
        }
        let plan = try DockArrangement(pins: pins, groups: groups, folderRoot: root, pinning: true)
        XCTAssertEqual(plan.unpinned.map(\.name), ["Notes", "Shell", "Chat", "Calls"])
        XCTAssertTrue(NSDictionary(dictionary: plan.before).isEqual(to: pins))
        let placed = plan.after["persistent-apps"]!.map { tile -> String in
            let data = tile["tile-data"] as! Tile
            let url = (data["file-data"] as? Tile)?["_CFURLString"] as? String
            return data["bundle-identifier"] as? String ?? url ?? tile["tile-type"] as! String
        }
        XCTAssertEqual(placed, ["Browser", "small-spacer-tile", "Editor", "file:///test/Notes.app/", "file:///test/Shell.app/",
                                "small-spacer-tile", "Mail", "small-spacer-tile", "file:///test/Chat.app/", "file:///test/Calls.app/"])
        XCTAssertEqual(plan.addedGaps, 3)
        let again = try DockArrangement(pins: plan.after, groups: groups, folderRoot: root)
        XCTAssertFalse(again.changed)
        XCTAssertTrue(again.unpinned.isEmpty)
    }

    @MainActor
    func testPinningRequiresTheSavedAppAtItsPath() async throws {
        let pins: DockArrangement.Pins = ["persistent-apps": [], "persistent-others": []]
        let url = URL(fileURLWithPath: "/System/Applications/Calculator.app")
        let calculator = try XCTUnwrap(AppLink.application(at: url))
        var tools = AppGroup(name: "Tools", tint: .blue, apps: [calculator])
        let plan = try DockArrangement.planned(for: [tools], pins: pins, pinning: true)
        XCTAssertEqual(plan.unpinned, [calculator])

        tools.apps = [AppLink(name: "Old App", url: url, bundleID: "test.old-app")]
        XCTAssertThrowsError(try DockArrangement.planned(for: [tools], pins: pins, pinning: true)) { error in
            guard case DockArrangement.Issue.gone(let names) = error else { return XCTFail("Unexpected error: \(error)") }
            XCTAssertEqual(names, ["Old App"])
        }
    }

    @MainActor
    func testPinningRefusesFinderRepeatsCopiesAndMissingApps() async throws {
        let pins = ["persistent-apps": [pin("Editor")], "persistent-others": [Tile]()]
        XCTAssertThrowsError(try DockArrangement(pins: pins, groups: [group("Notes"), group("Notes")], folderRoot: root, pinning: true))

        // Finder is always in the Dock without a pin of its own.
        XCTAssertThrowsError(try DockArrangement(pins: pins, groups: [group("com.apple.finder")], folderRoot: root, pinning: true))

        // Already in the Dock from another path. A second icon would be a surprise.
        let elsewhere: Tile = ["tile-type": "file-tile", "tile-data": [
            "bundle-identifier": "Notes", "file-data": ["_CFURLString": "file:///other/Notes.app/", "_CFURLStringType": 15]]]
        XCTAssertThrowsError(try DockArrangement(pins: ["persistent-apps": [elsewhere], "persistent-others": []],
                                                 groups: [group("Notes")], folderRoot: root, pinning: true)) { error in
            XCTAssertTrue(error.localizedDescription.contains("different location"))
        }

        XCTAssertThrowsError(try DockArrangement.planned(for: [group("Editor", "Notes", "Shell")], pins: pins, pinning: true)) { error in
            XCTAssertTrue(error.localizedDescription.hasPrefix("Couldn’t find"))
            for app in ["Notes", "Shell"] { XCTAssertTrue(error.localizedDescription.contains(app), app) }
        }
    }

    @MainActor
    func testDockAppsBecomeGroupChoices() async throws {
        func file(_ path: String, type: String = "file-tile") -> Tile {
            ["tile-type": type, "tile-data": ["file-data": ["_CFURLString": path, "_CFURLStringType": 15]]]
        }
        let calendar = file("file:///System/Applications/Calendar.app/")
        let pins = ["persistent-apps": [calendar, ["tile-type": "spacer-tile", "tile-data": Tile()], file("file:///test/Gone.app/"),
                                        file("file:///System/Applications/Calculator.app/"), calendar],
                    "persistent-others": [file("file:///System/Applications/", type: "directory-tile")]]
        let choices = DockArrangement.apps(in: pins)
        XCTAssertEqual(choices.map(\.name), ["Calendar", "Calculator"])
        // A choice is the same app the file picker would add, and it matches its pin.
        var picked = AppGroup(name: "Tools", tint: .blue, apps: [])
        picked.add([URL(fileURLWithPath: "/System/Applications/Calculator.app")])
        XCTAssertEqual(picked.apps, [choices[1]])
        XCTAssertTrue(try DockArrangement(pins: pins, groups: [picked], folderRoot: root).unpinned.isEmpty)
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
