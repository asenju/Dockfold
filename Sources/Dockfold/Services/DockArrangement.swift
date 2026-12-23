import AppKit

/// The Dock has two spacer widths. With no gap, the outlines alone separate groups.
enum DockGap: String, CaseIterable, Identifiable {
    case off = "none", narrow, wide

    static let preference = "dockGroupGap"
    static var current: DockGap {
        UserDefaults.standard.string(forKey: preference).flatMap(DockGap.init) ?? .narrow
    }

    var id: Self { self }
    var tileType: String? {
        switch self {
        case .off: nil
        case .narrow: "small-spacer-tile"
        case .wide: "spacer-tile"
        }
    }
}

/// Keep existing tiles (including their bookmarks) intact. Only the two pin lists
/// are in scope. Dock's spacer format is undocumented and may change on macOS.
struct DockArrangement: Identifiable {
    typealias Tile = [String: Any]
    typealias Pins = [String: [Tile]]

    let id = UUID()
    let before: Pins
    let after: Pins
    let gap: DockGap
    let groupCount: Int
    let addedGaps: Int
    let unpinnedFolders: Int
    /// Group members the Dock had no pin for. `after` includes a new pin for each.
    let unpinned: [AppLink]
    var changed: Bool { !NSDictionary(dictionary: before).isEqual(to: after) }

    enum Issue: LocalizedError {
        case missing([String]), elsewhere(String), gone([String]), duplicate(String), finder
        case badFormat, changed, same, write, restart

        var errorDescription: String? {
            switch self {
            case .missing(let apps): "Not in the Dock yet: \(apps.formatted()). Choose Arrange Dock to pin what’s missing."
            case .elsewhere(let app): "The Dock has \(app) from a different location. Edit the group, remove \(app), then tick it under In your Dock."
            case .gone(let apps): "Couldn’t find \(apps.formatted()). Edit the group to remove or re-add what’s missing."
            case .duplicate(let app): "Keep \(app) in one group and pin it only once before arranging the Dock."
            case .finder: "Finder already has the first place in the Dock. Remove it from the group, then try again."
            case .badFormat: "Dockfold couldn’t read the Dock layout. No changes were made."
            case .changed: "Your pins changed while the preview was open. Review the layout again."
            case .same: "Your Dock already matches this backup."
            case .write: "macOS didn’t confirm the new layout. Check the Dock before trying again."
            case .restart: "The pins were saved. Sign out and back in to refresh the Dock."
            }
        }
    }

    /// Without `pinning`, a group member that isn't in the Dock stops the plan.
    init(pins: Pins, groups: [AppGroup], folderRoot: URL, gap: DockGap = .narrow, pinning: Bool = false) throws {
        guard var apps = pins["persistent-apps"], let others = pins["persistent-others"],
              !groups.isEmpty, groups.allSatisfy(\.valid),
              (apps + others).allSatisfy({ $0["tile-type"] is String }) else { throw Issue.badFormat }
        before = pins
        self.gap = gap
        groupCount = groups.count
        var membership: [Int: UUID] = [:]
        var folders = Set<String>()
        var missing: [AppLink] = []
        for group in groups {
            folders.insert(folderRoot.appending(path: group.id.uuidString).appending(path: group.name).standardizedFileURL.path)
            for app in group.apps {
                let matches = apps.indices.filter { index in
                    guard let data = apps[index]["tile-data"] as? Tile else { return false }
                    if let file = Self.url(apps[index]) { return file.standardizedFileURL.path == app.url.standardizedFileURL.path }
                    return app.bundleID != nil && (data["bundle-identifier"] as? String) == app.bundleID
                }
                guard let index = matches.first else {
                    guard app.bundleID != "com.apple.finder" else { throw Issue.finder }
                    guard !apps.contains(where: { Self.copy($0, of: app) }) else { throw Issue.elsewhere(app.name) }
                    // At the end of the list, a new pin lands last in its group.
                    membership[apps.count] = group.id
                    apps.append(Self.tile(for: app))
                    missing.append(app)
                    continue
                }
                guard matches.count == 1, membership[index] == nil else { throw Issue.duplicate(app.name) }
                membership[index] = group.id
            }
        }
        guard pinning || missing.isEmpty else { throw Issue.missing(missing.map(\.name)) }
        unpinned = missing

        // Each group stays at its first pin, in Dock order. Unrelated apps keep
        // their relative order.
        var ordered: [Int] = []
        var included = Set<UUID>()
        for index in apps.indices {
            if let group = membership[index] {
                if included.insert(group).inserted {
                    ordered.append(contentsOf: apps.indices.filter { membership[$0] == group })
                }
            } else {
                ordered.append(index)
            }
        }
        // Every boundary beside a group gets one gap of the chosen width. A
        // matching spacer already there is kept as the Dock wrote it, so
        // reapplying the same layout changes nothing. Other spacers stay put.
        var result: [Tile] = []
        var spacers: [Tile] = []
        var previous: Int?
        for index in ordered {
            if Self.spacer(apps[index]) {
                spacers.append(apps[index])
                continue
            }
            if let previous, membership[previous] != membership[index] {
                if let type = gap.tileType {
                    result.append(spacers.first { $0["tile-type"] as? String == type }
                                  ?? ["tile-type": type, "tile-data": Tile()])
                }
            } else {
                result.append(contentsOf: spacers)
            }
            spacers = []
            result.append(apps[index])
            previous = index
        }
        result.append(contentsOf: spacers)
        let kept = others.filter { tile in
            guard tile["tile-type"] as? String == "directory-tile", let url = Self.url(tile) else { return true }
            return !folders.contains(url.standardizedFileURL.path)
        }
        addedGaps = result.count - apps.count
        unpinnedFolders = others.count - kept.count
        after = ["persistent-apps": result, "persistent-others": kept]
    }

    private static func url(_ tile: Tile) -> URL? {
        guard let data = tile["tile-data"] as? Tile, let file = data["file-data"] as? Tile,
              let value = file["_CFURLString"] as? String, let url = URL(string: value), url.isFileURL else { return nil }
        return url
    }

    /// The same app pinned from another path, such as Safari through its symlink.
    private static func copy(_ tile: Tile, of app: AppLink) -> Bool {
        guard let bundleID = app.bundleID, let data = tile["tile-data"] as? Tile else { return false }
        return data["bundle-identifier"] as? String == bundleID && url(tile)?.lastPathComponent == app.url.lastPathComponent
    }

    /// The Dock fills in the name, bookmark and other details when it restarts.
    private static func tile(for app: AppLink) -> Tile {
        let url = URL(fileURLWithPath: app.url.path, isDirectory: true).absoluteString
        return ["tile-type": "file-tile", "tile-data": ["file-data": ["_CFURLString": url, "_CFURLStringType": 15] as Tile] as Tile]
    }

    private static func spacer(_ tile: Tile) -> Bool {
        (tile["tile-type"] as? String)?.hasSuffix("spacer-tile") == true
    }

    private static let domain = "com.apple.dock" as CFString
    static let autoPreference = "arrangeDockAfterEdits"
    static var backups: URL { URL.applicationSupportDirectory.appending(path: "Dockfold/Backups") }

    /// The arrangement for the Dock as it is now, with the gap chosen in Settings.
    @MainActor
    static func planned(for groups: [AppGroup], pins: Pins? = nil, pinning: Bool = false) throws -> DockArrangement {
        let plan = try DockArrangement(pins: pins ?? current(), groups: groups,
                                       folderRoot: URL.applicationSupportDirectory.appending(path: "Dockfold/Folders"),
                                       gap: .current, pinning: pinning)
        let gone = plan.unpinned.filter { link in
            guard let app = AppLink.application(at: link.url) else { return true }
            return app.bundleID != link.bundleID
        }
        guard gone.isEmpty else { throw Issue.gone(gone.map(\.name)) }
        return plan
    }

    /// The apps pinned in the Dock, in order.
    @MainActor
    static func apps(in pins: Pins) -> [AppLink] {
        var seen = Set<String>()
        return (pins["persistent-apps"] ?? []).compactMap { url($0).flatMap { AppLink.application(at: $0) } }
            .filter { seen.insert($0.id).inserted }
    }

    static func current() throws -> Pins {
        guard CFPreferencesAppSynchronize(domain),
              let apps = CFPreferencesCopyAppValue("persistent-apps" as CFString, domain) as? [Tile],
              let others = CFPreferencesCopyAppValue("persistent-others" as CFString, domain) as? [Tile]
        else { throw Issue.badFormat }
        return ["persistent-apps": apps, "persistent-others": others]
    }

    /// What a change needs from macOS. Tests pass a stand-in for the real Dock.
    struct Dock {
        var backups: URL
        var read: () throws -> Pins
        var save: (Pins) -> Bool
        /// Finds the running Dock and returns the step that restarts it.
        var restart: () -> (() -> Bool)?

        static let live = Dock(backups: DockArrangement.backups, read: current, save: { changes in
            CFPreferencesSetMultiple(changes as CFDictionary, nil, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            return CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        }, restart: {
            guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock")
                .first(where: { $0.bundleURL?.path == "/System/Library/CoreServices/Dock.app" }),
                  dock.processIdentifier > 1 else { return nil }
            // Only restart this login session's system Dock. macOS relaunches it.
            return { !dock.isTerminated && kill(dock.processIdentifier, SIGTERM) == 0 }
        })
    }

    @MainActor
    func apply(to dock: Dock = .live) throws {
        try Self.write(after, over: before, id: id, to: dock)
    }

    struct Backup: Identifiable {
        let url: URL
        let date: Date
        /// The pins from before Dockfold first changed the Dock.
        let original: Bool
        var id: URL { url }
    }

    /// The pins saved before each change, newest first. Dockfold never deletes
    /// one, so the oldest is the original Dock.
    static func saved(in folder: URL = backups) -> [Backup] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        let dated = files.filter { $0.lastPathComponent.hasPrefix("Pins-") && $0.pathExtension == "plist" }
            .compactMap { url in
                (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                    .map { (url: url, date: $0) }
            }
            .sorted { $0.date > $1.date }
        return dated.map { Backup(url: $0.url, date: $0.date, original: $0.url == dated.last?.url) }
    }

    static func pins(in backup: URL) throws -> Pins {
        guard let saved = try PropertyListSerialization.propertyList(from: Data(contentsOf: backup), format: nil) as? Pins,
              let apps = saved["persistent-apps"], let others = saved["persistent-others"],
              (apps + others).allSatisfy({ $0["tile-type"] is String }) else { throw Issue.badFormat }
        return ["persistent-apps": apps, "persistent-others": others]
    }

    /// The pins in place now are backed up first, so a restore can itself be undone.
    @MainActor
    static func restore(_ backup: URL, to dock: Dock = .live) throws {
        let before = try dock.read(), after = try pins(in: backup)
        guard !NSDictionary(dictionary: before).isEqual(to: after) else { throw Issue.same }
        try write(after, over: before, id: UUID(), to: dock)
    }

    @MainActor
    private static func write(_ after: Pins, over before: Pins, id: UUID, to dock: Dock) throws {
        guard !NSDictionary(dictionary: before).isEqual(to: after) else { return }
        guard let restart = dock.restart() else { throw Issue.badFormat }
        try FileManager.default.createDirectory(at: dock.backups, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let backup = dock.backups.appending(path: "Pins-\(id.uuidString).plist")
        let data = try PropertyListSerialization.data(fromPropertyList: before, format: .binary, options: 0)
        guard NSDictionary(dictionary: try dock.read()).isEqual(to: before) else { throw Issue.changed }
        try data.write(to: backup, options: .withoutOverwriting)
        let changes = after.filter { key, list in !NSArray(array: list).isEqual(to: before[key] ?? []) }
        guard dock.save(changes), NSDictionary(dictionary: try dock.read()).isEqual(to: after) else { throw Issue.write }
        guard restart() else { throw Issue.restart }
    }
}
