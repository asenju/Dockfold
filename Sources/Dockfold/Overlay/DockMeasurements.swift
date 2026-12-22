import AppKit
import ApplicationServices

struct DockMeasurements: Equatable {
    var ids: Set<Int> = []
    var edge = DockEdge.bottom
    var autohide = false
    var pins: DockPinLayout?
    var exact: ExactTiles?

    static func read(pid: pid_t, trusted: Bool, running: [String] = []) -> Self {
        var value = Self()
        let level = Int(CGWindowLevelForKey(.dockWindow))
        let windows = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]] ?? []
        for item in windows where item[kCGWindowOwnerPID as String] as? pid_t == pid &&
            item[kCGWindowLayer as String] as? Int == level {
            if let id = item[kCGWindowNumber as String] as? Int { value.ids.insert(id) }
        }
        func setting(_ key: String) -> Any? {
            CFPreferencesCopyAppValue(key as CFString, "com.apple.dock" as CFString)
        }
        value.edge = DockEdge(rawValue: setting("orientation") as? String ?? "") ?? .bottom
        value.autohide = setting("autohide") as? Bool ?? false
        if trusted { value.exact = ExactTiles.read(pid: pid) }
        guard let apps = setting("persistent-apps") as? [[String: Any]],
              let files = setting("persistent-others") as? [[String: Any]] else { return value }
        func pin(_ tile: [String: Any]) -> DockPinLayout.Pin {
            let type = tile["tile-type"] as? String
            let data = tile["tile-data"] as? [String: Any]
            let file = data?["file-data"] as? [String: Any]
            let path = (file?["_CFURLString"] as? String).flatMap { URL(string: $0)?.standardizedFileURL.path }
            return .init(path: path, units: type == "small-spacer-tile" ? 0.5 : 1)
        }
        let pinned = apps.map(pin)
        let recents = setting("show-recents") as? Bool ?? true
        // Recent apps and separately minimized windows add tiles of their own.
        let countable = !recents && setting("minimize-to-application") as? Bool == true
        let paths = Set(pinned.compactMap(\.path) + ["/System/Library/CoreServices/Finder.app"])
        value.pins = DockPinLayout(pins: pinned,
                                   trailingUnits: files.map(pin).reduce(0) { $0 + $1.units },
                                   preferredSize: (setting("tilesize") as? NSNumber)?.doubleValue ?? 48,
                                   recentApps: recents,
                                   unpinned: countable ? running.filter { !paths.contains($0) }.count : nil)
        return value
    }
}

struct ExactTiles: Equatable {
    let list: CGRect
    let items: [DockCell]

    func matches(_ band: DockBand, primaryTop: CGFloat) -> Bool {
        let horizontal = band.edge == .bottom
        let expected = horizontal ? list.minX - band.screen.minX : list.minY - (primaryTop - band.screen.maxY)
        let size = horizontal ? list.width : list.height
        return abs(size - band.length) < 4 && abs(expected - band.start) < 4
    }

    static func read(pid: pid_t) -> ExactTiles? {
        func get(_ el: AXUIElement, _ key: String) -> CFTypeRef? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(el, key as CFString, &value) == .success else { return nil }
            return value
        }
        func frame(_ attr: CFTypeRef?) -> CGRect? {
            var rect = CGRect.zero
            guard let attr, CFGetTypeID(attr) == AXValueGetTypeID(),
                  AXValueGetValue(attr as! AXValue, .cgRect, &rect), !rect.isEmpty else { return nil }
            return rect
        }
        let root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root, 0.08)
        guard let children = get(root, kAXChildrenAttribute) as? [AXUIElement],
              let list = children.first(where: { get($0, kAXRoleAttribute) as? String == kAXListRole }),
              let bounds = frame(get(list,"AXFrame")),
              let icons = get(list,kAXChildrenAttribute) as? [AXUIElement] else { return nil }
        var cells: [DockCell] = []
        let horizontal = bounds.width > bounds.height
        for icon in icons {
            AXUIElementSetMessagingTimeout(icon, 0.05)
            var attributes: CFArray?
            let keys = ["AXFrame", kAXURLAttribute, kAXSubroleAttribute] as CFArray
            guard AXUIElementCopyMultipleAttributeValues(icon, keys, [], &attributes) == .success,
                  let values = attributes as? [AnyObject], values.count == 3,
                  let rect = frame(values[0]) else { return nil }
            let role = values[2] as? String
            if role == "AXSeparatorDockItem" { break }
            let raw = values[1] as? URL
            let path = raw?.standardizedFileURL.path ?? (role == "AXSpacerDockItem" ? nil : "")
            cells.append(DockCell(path: path,
                                  start: horizontal ? rect.minX - bounds.minX : rect.minY - bounds.minY,
                                  length: horizontal ? rect.width : rect.height))
        }
        guard cells.contains(where: { $0.path?.hasSuffix(".app") == true }) else { return nil }
        return ExactTiles(list: bounds, items: cells)
    }
}
