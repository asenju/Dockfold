import AppKit
import CryptoKit

struct DockFolder {
    let root: URL
    private let files = FileManager.default

    // Keep ownership information outside the folder displayed by the Dock.
    private struct Manifest: Codable {
        let name: String
        let fileNumber: UInt64
        var aliases: [String: String] = [:]
    }

    private enum Failure: LocalizedError {
        case conflict, invalidName, icon

        var errorDescription: String? {
            switch self {
            case .conflict: return "The Dock folder changed in Finder. Check its location and contents before trying again."
            case .invalidName: return "Choose another folder name. Avoid leading dots, slashes, colons and the reserved name group.json."
            case .icon: return "The folder is ready, but macOS couldn’t set its icon."
            }
        }
    }

    func exists(for group: AppGroup) -> Bool {
        files.fileExists(atPath: directory(group).appendingPathComponent("group.json").path)
    }

    @MainActor
    func sync(_ group: AppGroup, icon: NSImage) throws -> URL {
        let name = group.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard valid(name), !name.hasPrefix("."), name.lowercased() != "group.json" else { throw Failure.invalidName }
        let parent = directory(group)
        let record = parent.appendingPathComponent("group.json")
        let folder = parent.appendingPathComponent(name, isDirectory: true)
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        _ = try folderNumber(root)

        var manifest: Manifest
        if files.fileExists(atPath: parent.path) {
            _ = try folderNumber(parent)
            guard try files.attributesOfItem(atPath: record.path)[.type] as? FileAttributeType == .typeRegular
            else { throw Failure.conflict }
            let previous = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: record))
            guard valid(previous.name) else { throw Failure.conflict }
            let old = parent.appendingPathComponent(previous.name, isDirectory: true)
            guard try folderNumber(old) == previous.fileNumber else { throw Failure.conflict }
            if previous.name != name { try files.moveItem(at: old, to: folder) }
            manifest = Manifest(name: name, fileNumber: previous.fileNumber, aliases: previous.aliases)
        } else {
            try files.createDirectory(at: parent, withIntermediateDirectories: false)
            try files.createDirectory(at: folder, withIntermediateDirectories: false)
            manifest = Manifest(name: name, fileNumber: try folderNumber(folder))
        }
        try JSONEncoder().encode(manifest).write(to: record, options: .atomic)

        // Stage all bookmarks first. Foundation's bookmark writer can overwrite
        // files, whereas moving into the final folder refuses an occupied path.
        let stage = parent.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: stage, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: stage) }
        var occupied = Set<String>()
        var owned: [URL] = []
        for file in try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            let key = file.lastPathComponent
            if let saved = manifest.aliases[key], signature(file) == saved {
                owned.append(file)
            } else {
                occupied.insert(key.lowercased())
            }
        }

        var staged: [(URL, URL)] = []
        var seen = Set<URL>()
        for app in group.apps where seen.insert(app.url.standardizedFileURL).inserted {
            let title = valid(app.name) && !app.name.hasPrefix(".") ? app.name : "App"
            var label = title
            var suffix = 2
            while !occupied.insert(label.lowercased()).inserted {
                label = "\(title) \(suffix)"
                suffix += 1
            }
            let temp = stage.appendingPathComponent("\(staged.count).alias")
            let data = try app.url.bookmarkData(options: .suitableForBookmarkFile)
            try URL.writeBookmarkData(data, to: temp)
            staged.append((temp, folder.appendingPathComponent(label, isDirectory: false)))
        }
        for file in owned where signature(file) == manifest.aliases[file.lastPathComponent] {
            try files.removeItem(at: file)
        }
        manifest.aliases.removeAll()
        for (temp, output) in staged {
            try files.moveItem(at: temp, to: output)
            guard let fingerprint = signature(output) else { throw Failure.conflict }
            manifest.aliases[output.lastPathComponent] = fingerprint
        }
        try JSONEncoder().encode(manifest).write(to: record, options: .atomic)
        guard NSWorkspace.shared.setIcon(icon, forFile: folder.path, options: []) else { throw Failure.icon }
        return folder
    }

    private func directory(_ group: AppGroup) -> URL {
        root.appendingPathComponent(group.id.uuidString, isDirectory: true)
    }

    private func valid(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && name.utf8.count <= 240 &&
            name.rangeOfCharacter(from: CharacterSet(charactersIn: "/:").union(.controlCharacters)) == nil
    }

    private func folderNumber(_ url: URL) throws -> UInt64 {
        let attributes = try files.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType == .typeDirectory,
              let number = attributes[.systemFileNumber] as? UInt64 else { throw Failure.conflict }
        return number
    }

    // A replacement with the same name, or an edited alias, belongs to the user.
    private func signature(_ url: URL) -> String? {
        guard let attributes = try? files.attributesOfItem(atPath: url.path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              let number = attributes[.systemFileNumber] as? UInt64,
              let size = attributes[.size] as? UInt64, size <= 1_048_576,
              let data = try? Data(contentsOf: url) else { return nil }
        return "\(number)-\(Data(SHA256.hash(data: data)).base64EncodedString())"
    }
}
