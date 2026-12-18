import SwiftUI

struct StackView: View {
    let stack: WindowStack
    let library: GroupStore
    @State private var editing: AppGroup?
    static let compactPreference = "compactWindow"
    @AppStorage(DockOutlines.preference) private var showOutlines = true
    @AppStorage(StackView.compactPreference) private var compact = false
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable().frame(width: 27, height: 27)
                Text("Dockfold").font(.system(size: 14, weight: .semibold))
            }
            .frame(maxWidth: .infinity).frame(height: 44)
            .overlay(alignment: .trailing) {
                Button { openWindow(id: "settings") } label: { Image(systemName: "gearshape") }
                    .buttonStyle(.borderless).foregroundStyle(.secondary)
                    .help("Settings (⌘,)").accessibilityLabel("Settings")
                    .padding(.trailing, 22)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: compact ? 8 : 13) {
                    HStack {
                        Text("Minimized windows").font(compact ? .headline : .title2.bold())
                        if stack.authorized {
                            Text("\(stack.windows.count)").font(.callout.weight(.semibold)).monospacedDigit()
                                .padding(.horizontal, 7).padding(.vertical, 2).background(.quaternary, in: Capsule())
                        }
                        Spacer()
                        Button { stack.refresh() } label: { Image(systemName: "arrow.clockwise") }
                            .buttonStyle(.borderless).foregroundStyle(.secondary)
                            .disabled(stack.refreshing)
                            .help("Refresh windows (⌘R)").accessibilityLabel("Refresh windows")
                    }
                    WindowList(stack: stack)
                    if !stack.compactDock {
                        Button { stack.openDockSettings() } label: {
                            HStack(spacing: 9) {
                                Image(systemName: "dock.rectangle").font(.title3)
                                Text("To hide separate Dock tiles, turn on “Minimize windows into application icon” in Desktop & Dock.")
                                    .font(.callout).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                                Image(systemName: "arrow.up.right")
                            }.contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).foregroundStyle(.secondary).help("Open Desktop & Dock settings")
                    }
                    Divider().padding(.vertical, compact ? 0 : 5)
                    HStack {
                        Text("App groups").font(compact ? .headline : .title2.bold())
                        Spacer()
                        ArrangeDockButton(library: library)
                        Button {
                            editing = AppGroup(name: "", tint: Tint.allCases[library.groups.count % Tint.allCases.count], apps: [])
                        } label: {
                            Label("New group", systemImage: "plus")
                        }
                        .buttonStyle(.borderless).keyboardShortcut("n")
                    }
                    if !library.groups.isEmpty {
                        Toggle(isOn: $showOutlines) {
                            Label("Outline groups in the Dock", systemImage: "rectangle.dashed")
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .help("Follow the Dock as it hides and reappears. Change the outline color by editing a group.")
                    }
                    if library.groups.isEmpty {
                        Text("Create a group to keep related apps together in the Dock.")
                            .foregroundStyle(.secondary)
                    }
                    VStack(spacing: compact ? 8 : 20) {
                        ForEach(library.groups) { group in
                            GroupCard(group: group, library: library) { editing = group }
                        }
                    }
                }
                .padding(.horizontal, compact ? 14 : 22).padding(.top, compact ? 2 : 5).padding(.bottom, compact ? 14 : 22)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(.regularMaterial)
        .ignoresSafeArea(edges: .top)
        .frame(minWidth: compact ? 360 : 454, idealWidth: 536, maxWidth: 640,
               minHeight: compact ? 280 : 390, idealHeight: 816, maxHeight: 1000)
        .sheet(item: $editing) { group in
            GroupEditor(group: group, library: library)
        }
        .alert("Dockfold", isPresented: Binding(
            get: { stack.problem != nil || library.problem != nil },
            set: { if !$0 { stack.problem = nil; library.problem = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(stack.problem ?? library.problem ?? "")
        }
    }
}

private struct WindowList: View {
    let stack: WindowStack
    @AppStorage(StackView.compactPreference) private var compact = false

    var body: some View {
        if !stack.authorized {
            HStack(spacing: 14) {
                if !compact { StackIllustration() }
                VStack(alignment: .leading, spacing: 9) {
                    Text("Allow Dockfold in Accessibility to see and restore minimized windows from other apps.")
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Open Accessibility…") { stack.requestAccess() }.buttonStyle(.borderedProminent)
                }
            }
            .padding(compact ? 10 : 16).frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.opacity(0.65), in: .rect(cornerRadius: 16))
        } else if stack.windows.isEmpty {
            HStack(spacing: 16) {
                if !compact { StackIllustration() }
                VStack(alignment: .leading, spacing: 5) {
                    Text("No minimized windows").font(.headline)
                    Text("Minimize a window with ⌘M, then click Dockfold to bring it back.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(compact ? 10 : 16).frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.opacity(0.65), in: .rect(cornerRadius: 16))
        } else {
            VStack(spacing: 0) {
                ForEach(stack.windows) { window in
                    WindowRow(window: window) { stack.restore(window) }
                        .disabled(stack.restoring != nil)
                    if window.id != stack.windows.last?.id { Divider().padding(.leading, compact ? 42 : 52) }
                }
            }
            .padding(4)
            .background(.background.opacity(0.7), in: .rect(cornerRadius: 16))
        }
    }
}

private struct StackIllustration: View {
    var body: some View {
        ZStack {
            ForEach(0..<3) { i in
                let colors: [Color] = [.teal, .blue, .indigo]
                RoundedRectangle(cornerRadius: 8)
                    .fill(colors[i].gradient)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(.white.opacity(0.45)))
                    .shadow(color: .black.opacity(0.12), radius: 3, y: 2)
                    .overlay {
                        if i == 2 {
                            Image(systemName: "chevron.down").foregroundStyle(.white).font(.headline.bold())
                        }
                    }
                    .frame(width: 47, height: 32)
                    .offset(x: CGFloat(i-1)*13, y: CGFloat(i-1)*16)
            }
        }.frame(width: 72, height: 62).accessibilityHidden(true)
    }
}

private struct WindowRow: View {
    let window: MinimizedWindow
    let restore: () -> Void
    @State private var hovered = false
    @AppStorage(StackView.compactPreference) private var compact = false

    var body: some View {
        Button(action: restore) {
            HStack(spacing: 10) {
                AppIcon(url: window.owner.appURL, size: compact ? 24 : 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(window.title).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    Text(window.owner.name).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "arrow.up.right.square")
                    .foregroundStyle(hovered ? Color.accentColor : Color.secondary)
            }
            .padding(.horizontal, 9).padding(.vertical, compact ? 4 : 7)
            .contentShape(Rectangle())
            .background(Color.accentColor.opacity(hovered ? 0.11 : 0), in: .rect(cornerRadius: 11))
        }
        .buttonStyle(.plain).onHover { hovered = $0 }
        .help("Restore \(window.title) in \(window.owner.name)")
    }
}

struct AppIcon: View {
    let url: URL?
    let size: CGFloat
    var body: some View {
        Group {
            if let url {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
            } else {
                Image(systemName: "macwindow").resizable().scaledToFit()
            }
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}
