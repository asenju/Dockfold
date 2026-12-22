import SwiftUI

struct BackupList: View {
    /// Newest first, as `DockArrangement.saved` returns them.
    let backups: [DockArrangement.Backup]
    @State private var chosen: DockArrangement.Backup?
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let later = backups.filter { !$0.original }
        VStack(alignment: .leading, spacing: 14) {
            Text("Restore an earlier Dock").font(.title2.bold())
            Text("Each date is when Dockfold saved your pinned apps and folders, right before it changed them.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !later.isEmpty {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(later) { backup in
                            row(backup) { Text(date(backup)) }
                        }
                    }.padding(10)
                }
                .frame(maxHeight: 220).fixedSize(horizontal: false, vertical: true)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
            }
            if let original = backups.first(where: \.original) {
                row(original) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Before Dockfold").font(.headline)
                        Text(date(original)).font(.callout).foregroundStyle(.secondary)
                    }
                }.padding(.horizontal, 10)
            }
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(22).frame(width: 378)
        .alert("Restore this Dock?", isPresented: Binding(
            get: { chosen != nil }, set: { if !$0 { chosen = nil } }
        ), presenting: chosen) { backup in
            Button("Restore") {
                do { try DockArrangement.restore(backup.url); dismiss() }
                catch { problem = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        } message: { backup in
            Text("Dockfold will put your pinned apps and folders back the way they were on \(date(backup)) and restart the Dock. Anything you pinned or removed since then changes back too. Dockfold backs up the current pins first.")
        }
        .alert("Dockfold", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
    }

    private func row(_ backup: DockArrangement.Backup, @ViewBuilder label: () -> some View) -> some View {
        HStack {
            label()
            Spacer()
            Button("Restore…") { chosen = backup }
                .accessibilityLabel("Restore \(backup.original ? "the Dock from before Dockfold" : date(backup))")
        }
    }

    private func date(_ backup: DockArrangement.Backup) -> String {
        backup.date.formatted(date: .abbreviated, time: .standard)
    }
}
