import SwiftUI

struct ArrangeDockButton: View {
    let library: GroupStore
    @State private var preview: DockArrangement?
    @State private var failure: String?

    var body: some View {
        Button("Arrange Dock…") {
            do {
                preview = try DockArrangement.planned(for: library.groups)
            } catch {
                failure = error.localizedDescription
            }
        }
        .disabled(library.groups.isEmpty)
        .alert("Dockfold", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
        .popover(item: $preview) { plan in
            VStack(alignment: .leading, spacing: 12) {
                Text(plan.changed ? "Group pinned apps" : "Your Dock is grouped")
                    .font(.title3.bold())
                ForEach(library.groups) { group in
                    HStack(spacing: 7) {
                        Circle().fill(group.tint.color).frame(width: 9, height: 9)
                        Text(group.name).lineLimit(1)
                        Spacer()
                        Text(group.apps.count == 1 ? "1 app" : "\(group.apps.count) apps")
                            .foregroundStyle(.secondary)
                    }
                }
                if plan.changed {
                    Text("Dockfold keeps each group at its first pinned app and \(plan.gap.change) between groups. Each app stays visible.")
                    if plan.unpinnedFolders > 0 {
                        Text("Matching Dockfold folder shortcuts will leave the Dock. The folders stay in Finder.")
                    }
                    Text("Dockfold will back up your pins and restart the Dock.").foregroundStyle(.secondary)
                } else {
                    Text("Each group already has its own space on the app side of the Dock.").foregroundStyle(.secondary)
                }
                HStack {
                    Spacer()
                    Button(plan.changed ? "Cancel" : "Done") { preview = nil }
                        .keyboardShortcut(.cancelAction)
                    if plan.changed {
                        Button("Apply spacing") {
                            preview = nil
                            do { try plan.apply() }
                            catch { failure = error.localizedDescription }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
            .frame(width: 296, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true).padding(18)
        }
    }
}

private extension DockGap {
    var change: String {
        switch self {
        case .off: "removes the gaps"
        case .narrow: "adds narrow gaps"
        case .wide: "adds wide gaps"
        }
    }
}
