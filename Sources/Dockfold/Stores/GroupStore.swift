import AppKit
import Observation

@MainActor @Observable
final class GroupStore {
    private(set) var groups: [AppGroup] = []
    var problem: String?
    /// Called after a group is saved or removed.
    var changed: (() -> Void)?
    private let config: URL
    private let folders: DockFolder
    private var loadFailed = false

    init(root: URL = URL.applicationSupportDirectory.appending(path: "Dockfold")) {
        config = root.appending(path: "Groups.json")
        folders = DockFolder(root: root.appending(path: "Folders"))
        if FileManager.default.fileExists(atPath: config.path) {
            do {
                groups = try JSONDecoder().decode([AppGroup].self, from: Data(contentsOf: config))
            } catch {
                loadFailed = true
                problem = "Dockfold couldn’t read \(config.path). Your saved groups are untouched."
            }
        } else {
            groups = AppGroup.starter()
        }
    }

    func save(_ group: AppGroup) throws {
        var edited = group
        edited.name = group.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard edited.valid else { throw CocoaError(.fileWriteInvalidFileName) }
        var next = groups
        if let index = next.firstIndex(where: { $0.id == edited.id }) {
            next[index] = edited
        } else {
            next.append(edited)
        }
        if folders.exists(for: edited) { _ = try makeFolder(edited) }
        try persist(next)
        changed?()
    }

    func remove(_ id: UUID) {
        // Leave exported folders alone. They may be pinned or contain personal files.
        do {
            try persist(groups.filter { $0.id != id })
            changed?()
        } catch { problem = error.localizedDescription }
    }

    private func persist(_ next: [AppGroup]) throws {
        guard !loadFailed else { throw CocoaError(.fileReadCorruptFile) }
        try FileManager.default.createDirectory(at: config.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(next).write(to: config, options: .atomic)
        groups = next
    }

    func export(_ group: AppGroup) throws -> URL {
        // Persist the starter group's identity so edits update the pinned folder.
        try persist(groups)
        return try makeFolder(group)
    }

    private func makeFolder(_ group: AppGroup) throws -> URL {
        var resolved = group
        resolved.apps = try group.apps.map { link in
            guard let app = link.installed else { throw MissingApp(name: link.name) }
            return app
        }
        return try folders.sync(resolved, icon: GroupIcon.render(resolved))
    }

    func open(_ link: AppLink) {
        guard let app = link.installed else {
            problem = MissingApp(name: link.name).localizedDescription
            return
        }
        let window = NSApp.mainWindow
        NSWorkspace.shared.openApplication(at: app.url, configuration: .init()) { _, error in
            Task { @MainActor in
                if let error { self.problem = error.localizedDescription }
                else { window?.orderOut(nil) }
            }
        }
    }
}

struct MissingApp: LocalizedError {
    let name: String
    var errorDescription: String? { "Couldn’t find \(name). Edit this group to remove or re-add the app." }
}
