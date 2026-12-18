import AppKit

/// A single owner for the panels and sampling loop. The Dock can relaunch or
/// switch displays without Dockfold becoming active.
@MainActor
final class DockOutlines {
    nonisolated static let preference = "outlineDockGroups"
    nonisolated static let namesPreference = "showGroupNames"

    private let groups: () -> [AppGroup]
    private var panels: [OutlinePanel] = []
    private let nameTag = NameTag()
    private var look = OutlineLook()
    private var outlined = true
    private var measurements = DockMeasurements()
    private var previous: DockBand?
    private var motion = DockMotion()
    private var spans: [OutlineSpan] = []
    private var displayedDepth: CGFloat?
    private var lastFullDepth: CGFloat = 0
    private var row: DockBand?
    private var nextRead: TimeInterval = 0
    private var reading = false
    private var fastUntil: TimeInterval = 0
    private var steadySince: TimeInterval = 0
    private var lastGroups: [AppGroup] = []
    private var wasNearby = false
    private var needsLayout = true
    private var timer: Timer?
    private var mouseMonitor: Any?
    private var screenFrames: [CGRect] = []
    private var trackingActivity: NSObjectProtocol?

    init(groups: @escaping () -> [AppGroup]) {
        self.groups = groups
    }

    func start() { tick() }

    private func nearEdge(_ screens: [CGRect]) -> Bool {
        let pointer = NSEvent.mouseLocation
        return screens.contains { $0.contains(pointer) && measurements.edge.distance(pointer, from: $0) < 125 }
    }

    private func trackMotion(_ active: Bool) {
        if active, trackingActivity == nil {
            trackingActivity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
                reason: "Follow the Dock during its reveal or hide animation"
            )
        } else if !active, let trackingActivity {
            ProcessInfo.processInfo.endActivity(trackingActivity)
            self.trackingActivity = nil
        }
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        let outlined = UserDefaults.standard.object(forKey: Self.preference) as? Bool ?? true
        let named = UserDefaults.standard.object(forKey: Self.namesPreference) as? Bool ?? true
        let currentGroups = groups()
        guard outlined || named, !currentGroups.isEmpty else {
            hide()
            if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor); self.mouseMonitor = nil }
            trackMotion(false)
            schedule(after: 0.25)
            return
        }
        // Idle timers may be deferred while Dockfold is in the background.
        // Wake on crossing the edge zone, without waiting for a timer or
        // retaining mouse events. The timer also works over our own windows.
        if mouseMonitor == nil {
            mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.trackingActivity == nil,
                          self.nearEdge(self.screenFrames) != self.wasNearby else { return }
                    self.tick()
                }
            }
        }
        let look = OutlineLook.current
        if look != self.look || outlined != self.outlined {
            self.look = look
            self.outlined = outlined
            displayedDepth = nil
        }
        let screens = NSScreen.screens.map(\.frame)
        screenFrames = screens
        while panels.count < currentGroups.count { panels.append(OutlinePanel()) }
        let edge = measurements.edge
        let nearby = nearEdge(screens)
        if nearby != wasNearby {
            let approaching = nearby && previous == nil && now > fastUntil
            fastUntil = now + 0.75
            wasNearby = nearby
            trackMotion(true)
            if approaching {
                for (panel, group) in zip(panels, currentGroups) {
                    panel.prepare(tint: group.tint, look: look, screens: screens)
                }
            }
        }
        var band: DockBand?
        if !measurements.ids.isEmpty {
            for screen in screens {
                band = DockEdgeProbe.measure(screen: screen, edge: edge, previous: previous) { point in
                    let number = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
                    return measurements.ids.contains(number)
                }
                if band != nil { break }
            }
        }
        if previous != band {
            fastUntil = max(fastUntil, now + 0.45)
            steadySince = now
        }
        trackMotion(now < fastUntil)
        previous = band
        // Window enumeration and Accessibility reads can contend with the
        // Dock. Refresh between slides, including after a display change.
        if now >= nextRead, !reading, measurements.ids.isEmpty || now - steadySince > 0.1 {
            refresh(now)
        }
        if let band, let primary = screens.first {
            if row?.screen != band.screen || row?.edge != band.edge ||
                row?.start != band.start || row?.length != band.length {
                row = band
                needsLayout = true
                motion = DockMotion()
                lastFullDepth = 0
            }
            // Never infer tile pitch from a partly revealed Dock.
            if now - steadySince > 0.09, lastFullDepth != band.depth {
                lastFullDepth = band.depth
                needsLayout = true
            }
            if needsLayout || lastGroups != currentGroups {
                let cells: [DockCell]
                if let exact = measurements.exact, exact.matches(band, primaryTop: primary.maxY) {
                    cells = exact.items
                } else {
                    cells = measurements.pins?.estimatedCells(width: band.length, fullDepth: lastFullDepth) ?? []
                }
                spans = DockBand.spans(cells: cells, groups: currentGroups)
                displayedDepth = nil
                lastGroups = currentGroups
                needsLayout = false
            }
            let estimate = ((spans.first?.pitch ?? 0) + 21.5).rounded()
            let depth = motion.position(depth: band.depth, at: now,
                                        fullDepth: lastFullDepth > 0 ? lastFullDepth : estimate)
            if depth != displayedDepth {
                var display = band
                display.depth = depth
                show(outlined ? display.outlines(spans: spans) : [], screens: screens)
                displayedDepth = depth
            }
            // Only once the Dock has finished sliding in.
            if named, lastFullDepth > 0, band.depth >= lastFullDepth - 1,
               let hovered = band.span(at: NSEvent.mouseLocation, in: spans) {
                nameTag.present(hovered.name, tint: hovered.tint, anchor: band.nameAnchor(hovered),
                                edge: band.edge, screen: band.screen)
            } else {
                nameTag.dismiss()
            }
        } else {
            hide()
        }
        // Count sampling and presentation time toward the frame budget.
        let period: TimeInterval = now < fastUntil ? 1.0/120 : (nearby ? 1.0/60 : 0.08)
        let spent = ProcessInfo.processInfo.systemUptime - now
        schedule(after: max(0.001, period - spent))
    }

    private func schedule(after interval: TimeInterval) {
        timer?.invalidate()
        let next = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer = next
        RunLoop.main.add(next, forMode: .common)
    }

    private func refresh(_ now: TimeInterval) {
        nextRead = now + (previous == nil && !measurements.ids.isEmpty ? 3 : 1.25)
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            measurements = DockMeasurements()
            return
        }
        let pid = dock.processIdentifier
        let trusted = AXIsProcessTrusted()
        // Other apps have a Dock tile while they are regular. Dockfold goes by its
        // own setting: macOS can still report it as regular after it leaves the Dock.
        let shown = !UserDefaults.standard.bool(forKey: AppDelegate.hideDockIcon)
        let running = NSWorkspace.shared.runningApplications
            .filter { $0 == .current ? shown : $0.activationPolicy == .regular }
            .compactMap { $0.bundleURL?.standardizedFileURL.path }
        reading = true
        Task {
            let sample = await Task.detached(priority: .utility) {
                DockMeasurements.read(pid: pid, trusted: trusted, running: running)
            }.value
            measurements = sample
            needsLayout = true
            reading = false
        }
    }

    private func show(_ outlines: [OutlineRect], screens: [CGRect]) {
        while panels.count < outlines.count { panels.append(OutlinePanel()) }
        for (index, panel) in panels.enumerated() {
            if index < outlines.count { panel.present(outlines[index], look: look, screens: screens) }
            else if panel.isVisible { panel.orderOut(nil) }
        }
    }

    private func hide() {
        for panel in panels where panel.isVisible { panel.orderOut(nil) }
        nameTag.dismiss()
        previous = nil
        motion = DockMotion()
        displayedDepth = nil
    }
}
