import SwiftUI

struct GroupCard: View {
    let group: AppGroup
    let library: GroupStore
    let edit: () -> Void
    private struct Export: Identifiable {
        let url: URL
        var id: URL { url }
    }
    @State private var folder: Export?
    @Environment(\.colorScheme) private var scheme
    @AppStorage(StackView.compactPreference) private var compact = false

    var body: some View {
        let tint = group.tint.color
        VStack(alignment: .leading, spacing: compact ? 8 : 12) {
            HStack(spacing: 7) {
                Circle().fill(tint.gradient).frame(width: 10, height: 10)
                Text(group.name).font(.headline).lineLimit(1)
                Spacer()
                Button {
                    do {
                        folder = Export(url: try library.export(group))
                    } catch { library.problem = error.localizedDescription }
                } label: {
                    Label("Folder…", systemImage: "folder")
                }
                .fixedSize()
                .popover(item: $folder) { export in
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            Image(nsImage: GroupIcon.render(group)).resizable().frame(width: 66, height: 66)
                                .onDrag { NSItemProvider(object: export.url as NSURL) }
                                .help("Drag this folder to the Dock")
                            Text("Drag this folder beside the Trash for a single shortcut.").font(.headline)
                        }
                        Text("Control-click the folder in the Dock and choose Folder under Display as to keep the colored icon. Choose Grid to see all the apps when you open it.")
                            .foregroundStyle(.secondary)
                        Button("Show in Finder") {
                            folder = nil
                            NSWorkspace.shared.activateFileViewerSelecting([export.url])
                        }
                    }
                    .frame(width: 268, alignment: .leading).fixedSize(horizontal: false, vertical: true).padding(18)
                }
                Button(action: edit) {
                    Image(systemName: "pencil").frame(width: 20, height: 20)
                }.buttonStyle(.plain).accessibilityLabel("Edit \(group.name)").help("Edit group")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: compact ? 4 : 8),
                                     count: max(1, min(compact ? 6 : 5, group.apps.count))),
                      spacing: compact ? 6 : 14) {
                ForEach(group.apps) { link in
                    Launcher(link: link, compact: compact) { library.open(link) }
                }
            }
        }
        .padding(compact ? 10 : 14)
        .background(
            LinearGradient(colors: [tint.opacity(scheme == .dark ? 0.32 : 0.17), tint.opacity(0.08)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: .rect(cornerRadius: 18)
        )
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(tint.opacity(0.22)))
        .dropDestination(for: URL.self) { urls, _ in
            var updated = group
            updated.add(urls)
            guard updated != group else { return false }
            do { try library.save(updated); return true }
            catch { library.problem = error.localizedDescription; return false }
        }
    }
}

private struct Launcher: View {
    let link: AppLink
    let compact: Bool
    let launch: () -> Void
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: launch) {
            VStack(spacing: 3) {
                AppIcon(url: link.installed?.url ?? link.url, size: compact ? 34 : 54)
                    .scaleEffect(hovered && !reduceMotion ? 1.09 : 1)
                Text(link.name).font(compact ? .caption : .callout.weight(.medium)).lineLimit(compact ? 1 : 2)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: compact ? 52 : 85, alignment: .top)
            .padding(.vertical, 3)
            .contentShape(Rectangle())
            .background(.primary.opacity(hovered ? 0.065 : 0), in: .rect(cornerRadius: 12))
        }
        .buttonStyle(.plain).help("Open \(link.name)")
        .onHover { hovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.13), value: hovered)
    }
}
