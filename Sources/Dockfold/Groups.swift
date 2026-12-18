import AppKit

struct AppLink: Codable, Equatable, Identifiable {
    let name: String
    let url: URL
    let bundleID: String?
    var id: String { url.path }
}

/// A preset name or a custom "#RRGGBB" color. Either way it is saved as one string.
struct Tint: RawRepresentable, Codable, Hashable {
    let rawValue: String

    static let violet = Tint("violet"), blue = Tint("blue"), mint = Tint("mint")
    static let amber = Tint("amber"), rose = Tint("rose"), graphite = Tint("graphite")
    static let allCases = [violet, blue, mint, amber, rose, graphite]

    private init(_ preset: String) { rawValue = preset }

    init?(rawValue: String) {
        guard Self.rgb(rawValue) != nil else { return nil }
        self.rawValue = rawValue
    }

    init(red: Double, green: Double, blue: Double) {
        func byte(_ part: Double) -> Int { Int((min(max(part, 0), 1) * 255).rounded()) }
        rawValue = String(format: "#%02X%02X%02X", byte(red), byte(green), byte(blue))
    }

    var rgb: (red: Double, green: Double, blue: Double) { Self.rgb(rawValue) ?? (0.5, 0.5, 0.5) }

    private static func rgb(_ name: String) -> (red: Double, green: Double, blue: Double)? {
        switch name {
        case "violet": return (0.49, 0.34, 0.94)
        case "blue": return (0.14, 0.48, 0.94)
        case "mint": return (0.05, 0.66, 0.51)
        case "amber": return (0.97, 0.58, 0.11)
        case "rose": return (0.91, 0.29, 0.42)
        case "graphite": return (0.37, 0.42, 0.50)
        default:
            let digits = name.dropFirst()
            guard name.hasPrefix("#"), digits.count == 6, digits.allSatisfy(\.isHexDigit),
                  let value = Int(digits, radix: 16) else { return nil }
            return (Double(value >> 16 & 0xFF) / 255, Double(value >> 8 & 0xFF) / 255, Double(value & 0xFF) / 255)
        }
    }
}

struct AppGroup: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var tint: Tint
    var apps: [AppLink]
}

extension AppLink {
    @MainActor
    static func application(at url: URL, label: String? = nil) -> AppLink? {
        guard url.isFileURL, url.pathExtension.lowercased() == "app",
              let bundle = Bundle(url: url), bundle.executableURL != nil else { return nil }
        let name = label ?? url.deletingPathExtension().lastPathComponent
        return AppLink(name: name, url: url.standardizedFileURL, bundleID: bundle.bundleIdentifier)
    }

    @MainActor
    var installed: AppLink? {
        if let app = Self.application(at: url, label: name), app.bundleID == bundleID { return app }
        guard let bundleID, let moved = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
              let app = Self.application(at: moved, label: name), app.bundleID == bundleID else { return nil }
        return app
    }
}

extension AppGroup {
    @MainActor
    static func starter() -> [AppGroup] {
        let suggestions = [
            ("Codex", ["com.openai.codex"], ["Codex", "ChatGPT"]),
            ("Claude", ["com.anthropic.claudefordesktop"], ["Claude"]),
            ("T3 Code", ["com.t3tools.t3code", "com.t3tools.t3code.alpha"], ["T3 Code", "T3 Code (Alpha)"])
        ]
        var apps: [AppLink] = []
        for (name, identifiers, files) in suggestions {
            let urls = files.map { URL(fileURLWithPath: "/Applications/\($0).app") }
                + identifiers.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
            for url in urls {
                guard let app = AppLink.application(at: url, label: name),
                      identifiers.contains(app.bundleID ?? "") else { continue }
                apps.append(app)
                break
            }
        }
        return apps.isEmpty ? [] : [AppGroup(name: "AI tools", tint: .violet, apps: apps)]
    }

    var valid: Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && !trimmed.hasPrefix(".") && trimmed.utf8.count <= 240 &&
            trimmed.lowercased() != "group.json" &&
            trimmed.rangeOfCharacter(from: CharacterSet(charactersIn: "/:").union(.controlCharacters)) == nil &&
            !apps.isEmpty && Set(apps.map(\.id)).count == apps.count
    }

    @MainActor
    mutating func add(_ urls: [URL]) {
        for url in urls {
            guard let app = AppLink.application(at: url), !apps.contains(where: { $0.id == app.id }) else { continue }
            apps.append(app)
        }
    }
}
