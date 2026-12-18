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
    var changed: Bool { !NSDictionary(dictionary: before).isEqual(to: after) }

    enum Issue: LocalizedError {
        case missing(String), duplicate(String), badFormat, changed, write, restart

        var errorDescription: String? {
            switch self {
            case .missing(let app): "Pin \(app) on the app side of the Dock first, then try again."
            case .duplicate(let app): "Keep \(app) in one group and pin it only once before arranging the Dock."
            case .badFormat: "Dockfold couldn’t read the Dock layout. No changes were made."
            case .changed: "Your pins changed while the preview was open. Review the layout again."
            case .write: "macOS didn’t confirm the new layout. Check the Dock before trying again."
            case .restart: "The pins were saved. Sign out and back in to refresh the Dock."
            }
        }
    }

    init(pins: Pins, groups: [AppGroup], folderRoot: URL, gap: DockGap = .narrow) throws {
        guard let apps = pins["persistent-apps"], let others = pins["persistent-others"],
              !groups.isEmpty, groups.allSatisfy(\.valid),
              (apps + others).allSatisfy({ $0["tile-type"] is String }) else { throw Issue.badFormat }
        before = pins
        self.gap = gap
        groupCount = groups.count
        var membership: [Int: UUID] = [:]
        var folders = Set<String>()
        for group in groups {
            folders.insert(folderRoot.appending(path: group.id.uuidString).appending(path: group.name).standardizedFileURL.path)
            for app in group.apps {
                let matches = apps.indices.filter { index in
                    guard let data = apps[index]["tile-data"] as? Tile else { return false }
                    if let file = Self.url(apps[index]) { return file.standardizedFileURL.path == app.url.standardizedFileURL.path }
                    return app.bundleID != nil && (data["bundle-identifier"] as? String) == app.bundleID
                }
                guard let index = matches.first else { throw Issue.missing(app.name) }
                guard matches.count == 1, membership[index] == nil else { throw Issue.duplicate(app.name) }
                membership[index] = group.id
            }
        }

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

    private static func spacer(_ tile: Tile) -> Bool {
        (tile["tile-type"] as? String)?.hasSuffix("spacer-tile") == true
    }

    private static let domain = "com.apple.dock" as CFString
    static let autoPreference = "arrangeDockAfterEdits"
    static var backups: URL { URL.applicationSupportDirectory.appending(path: "Dockfold/Backups") }

    /// The arrangement for the Dock as it is now, with the gap chosen in Settings.
    static func planned(for groups: [AppGroup]) throws -> DockArrangement {
        try DockArrangement(pins: current(), groups: groups,
                            folderRoot: URL.applicationSupportDirectory.appending(path: "Dockfold/Folders"),
                            gap: .current)
    }

    static func current() throws -> Pins {
        guard CFPreferencesAppSynchronize(domain),
              let apps = CFPreferencesCopyAppValue("persistent-apps" as CFString, domain) as? [Tile],
              let others = CFPreferencesCopyAppValue("persistent-others" as CFString, domain) as? [Tile]
        else { throw Issue.badFormat }
        return ["persistent-apps": apps, "persistent-others": others]
    }

    @MainActor
    func apply() throws {
        try Self.write(after, over: before, id: id)
    }

    /// The pins as they were before Dockfold last changed them.
    static func lastBackup(in folder: URL = backups) -> (url: URL, date: Date)? {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files.filter { $0.lastPathComponent.hasPrefix("Pins-") && $0.pathExtension == "plist" }
            .compactMap { url in
                (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                    .map { (url: url, date: $0) }
            }
            .max { $0.date < $1.date }
    }

    static func pins(in backup: URL) throws -> Pins {
        guard let saved = try PropertyListSerialization.propertyList(from: Data(contentsOf: backup), format: nil) as? Pins,
              let apps = saved["persistent-apps"], let others = saved["persistent-others"],
              (apps + others).allSatisfy({ $0["tile-type"] is String }) else { throw Issue.badFormat }
        return ["persistent-apps": apps, "persistent-others": others]
    }

    /// The pins in place now are backed up first, so a restore can itself be undone.
    @MainActor
    static func restore(_ backup: URL) throws {
        try write(pins(in: backup), over: current(), id: UUID())
    }

    @MainActor
    private static func write(_ after: Pins, over before: Pins, id: UUID) throws {
        guard !NSDictionary(dictionary: before).isEqual(to: after) else { return }
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock")
            .first(where: { $0.bundleURL?.path == "/System/Library/CoreServices/Dock.app" }),
              dock.processIdentifier > 1 else { throw Issue.badFormat }
        try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let backup = backups.appending(path: "Pins-\(id.uuidString).plist")
        let data = try PropertyListSerialization.data(fromPropertyList: before, format: .binary, options: 0)
        guard NSDictionary(dictionary: try current()).isEqual(to: before) else { throw Issue.changed }
        try data.write(to: backup, options: .withoutOverwriting)
        let changes = after.filter { key, list in !NSArray(array: list).isEqual(to: before[key] ?? []) }
        CFPreferencesSetMultiple(changes as CFDictionary, nil, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost),
              NSDictionary(dictionary: try current()).isEqual(to: after) else { throw Issue.write }
        // Only restart this login session's system Dock. macOS relaunches it.
        guard !dock.isTerminated, kill(dock.processIdentifier, SIGTERM) == 0 else { throw Issue.restart }
    }
}
