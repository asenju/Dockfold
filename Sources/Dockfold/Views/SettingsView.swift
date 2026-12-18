import ServiceManagement
import SwiftUI

struct SettingsView: View {
    let library: GroupStore
    let dockIconChanged: () -> Void
    @AppStorage(AppDelegate.hideDockIcon) private var hideDockIcon = false
    @AppStorage(StackView.compactPreference) private var compact = false
    @AppStorage(DockOutlines.preference) private var showOutlines = true
    @AppStorage(OutlineLook.stylePreference) private var style = OutlineLook.Style.box
    @AppStorage(OutlineLook.weightPreference) private var weight = OutlineLook.Weight.regular
    @AppStorage(DockOutlines.namesPreference) private var showNames = true
    @AppStorage(DockGap.preference) private var gap = DockGap.narrow
    @AppStorage(DockArrangement.autoPreference) private var arrangeAfterEdits = false
    @State private var opensAtLogin = false
    @State private var problem: String?
    @State private var backup: Backup?

    private struct Backup {
        let url: URL
        let date: Date
    }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $hideDockIcon) {
                    Text("Hide Dockfold from the Dock")
                    Text("Dockfold moves to the menu bar. Its icon there shows the window count and opens the same menu.")
                }
                Toggle(isOn: Binding(get: { opensAtLogin }, set: setLogin)) {
                    Text("Open Dockfold at login")
                    Text("It starts in the background without opening a window.")
                }
                Toggle(isOn: $compact) {
                    Text("Compact window")
                    Text("Smaller icons and tighter spacing in the Dockfold window.")
                }
            }
            Section("Outlines") {
                Toggle("Outline groups in the Dock", isOn: $showOutlines)
                Picker("Style", selection: $style) {
                    Text("Box").tag(OutlineLook.Style.box)
                    Text("Underline").tag(OutlineLook.Style.underline)
                }
                .pickerStyle(.segmented).disabled(!showOutlines)
                Picker("Thickness", selection: $weight) {
                    Text("Thin").tag(OutlineLook.Weight.thin)
                    Text("Regular").tag(OutlineLook.Weight.regular)
                    Text("Bold").tag(OutlineLook.Weight.bold)
                }
                .pickerStyle(.segmented).disabled(!showOutlines)
                Toggle(isOn: $showNames) {
                    Text("Show group names on hover")
                    Text("A group’s name appears by the Dock while the pointer is over the group.")
                }
            }
            Section("Dock layout") {
                Picker("Gap between groups", selection: $gap) {
                    Text("None").tag(DockGap.off)
                    Text("Narrow").tag(DockGap.narrow)
                    Text("Wide").tag(DockGap.wide)
                }
                .pickerStyle(.segmented)
                Toggle(isOn: $arrangeAfterEdits) {
                    Text("Arrange the Dock after editing a group")
                    Text("Saving or removing a group restarts the Dock to apply the change.")
                }
                LabeledContent {
                    ArrangeDockButton(library: library)
                } label: {
                    Text("Arrange the Dock to apply a new gap.")
                    Text("With no gap, the outlines keep groups apart.")
                }
                LabeledContent {
                    Button("Undo…") {
                        if let last = DockArrangement.lastBackup() {
                            backup = Backup(url: last.url, date: last.date)
                        } else {
                            problem = "Dockfold hasn’t changed your Dock yet, so there is nothing to undo."
                        }
                    }
                    .alert("Undo the last arrangement?", isPresented: Binding(
                        get: { backup != nil }, set: { if !$0 { backup = nil } }
                    ), presenting: backup) { backup in
                        Button("Restore") {
                            do { try DockArrangement.restore(backup.url) }
                            catch { problem = error.localizedDescription }
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: { backup in
                        Text("Dockfold will put your pinned apps and folders back the way they were on \(backup.date.formatted(date: .abbreviated, time: .shortened)) and restart the Dock. Anything you pinned or removed since then changes back too.")
                    }
                } label: {
                    Text("Undo the last arrangement")
                    Text("Restores the pins Dockfold saved before its last change.")
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { opensAtLogin = SMAppService.mainApp.status == .enabled }
        .onChange(of: hideDockIcon) { dockIconChanged() }
        .alert("Dockfold", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            problem = error.localizedDescription
        }
        let status = SMAppService.mainApp.status
        if on, status == .requiresApproval {
            problem = "Turn on Dockfold under Login Items in System Settings to finish."
        }
        opensAtLogin = status == .enabled
    }
}
