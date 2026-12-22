import SwiftUI
import UniformTypeIdentifiers

struct GroupEditor: View {
    @State var group: AppGroup
    let library: GroupStore
    var dockApps: @MainActor () -> [AppLink] = { (try? DockArrangement.current()).map { DockArrangement.apps(in: $0) } ?? [] }
    @State private var pinned: [AppLink] = []
    @State private var confirmRemove = false
    @State private var issue: String?
    @State private var hovering = false
    @Environment(\.dismiss) private var dismiss

    private var existing: Bool { library.groups.contains(where: { $0.id == group.id }) }
    private var others: [AppLink] { group.apps.filter { app in !pinned.contains { $0.id == app.id } } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(existing ? "Edit group" : "New group").font(.title2.bold())
            TextField("Group name", text: $group.name).textFieldStyle(.roundedBorder)
            HStack(spacing: 12) {
                ForEach(Tint.allCases, id: \.self) { tint in
                    Button { group.tint = tint } label: {
                        Circle().fill(tint.color.gradient).frame(width: 26, height: 26)
                            .overlay {
                                if group.tint == tint { Image(systemName: "checkmark").bold().foregroundStyle(.white) }
                            }
                    }
                    .buttonStyle(.plain).accessibilityLabel(tint.rawValue.capitalized)
                    .accessibilityAddTraits(group.tint == tint ? .isSelected : [])
                }
                ColorPicker("Custom color", selection: Binding(get: { group.tint.color }, set: { picked in
                    guard let color = NSColor(picked).usingColorSpace(.sRGB) else { return }
                    group.tint = Tint(red: color.redComponent, green: color.greenComponent, blue: color.blueComponent)
                }), supportsOpacity: false)
                .labelsHidden().help("Choose any color")
            }
            if !pinned.isEmpty {
                Text("In your Dock").font(.headline)
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(pinned) { app in dockRow(app) }
                    }.padding(10)
                }
                .frame(maxHeight: 164).fixedSize(horizontal: false, vertical: true)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
            }
            HStack {
                Text(pinned.isEmpty ? "Apps" : "Other apps").font(.headline)
                Spacer()
                Button("Add apps…") { chooseApps() }
            }
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(others) { app in
                        HStack {
                            AppIcon(url: app.url, size: 28)
                            Text(app.name).lineLimit(1)
                            Spacer()
                            Button { group.apps.removeAll { $0.id == app.id } } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.plain).accessibilityLabel("Remove \(app.name)")
                        }
                    }
                    Text("Drop apps here from Finder").font(.callout).foregroundStyle(.secondary)
                        .padding(.vertical, 12)
                }.padding(10).frame(maxWidth: .infinity)
            }
            .frame(height: pinned.isEmpty ? 164 : 100)
            .background(group.tint.color.opacity(hovering ? 0.22 : 0.07), in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(group.tint.color.opacity(0.45), style: StrokeStyle(dash: [5, 4])))
            .dropDestination(for: URL.self) { urls, _ in
                let count = group.apps.count
                group.add(urls)
                return count != group.apps.count
            } isTargeted: { hovering = $0 }
            if !group.valid && !group.name.isEmpty && !group.apps.isEmpty {
                Text("Avoid leading dots, slashes, colons and the reserved name group.json.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                if existing {
                    Button("Remove group", role: .destructive) { confirmRemove = true }
                        .confirmationDialog("Remove this group from Dockfold?", isPresented: $confirmRemove) {
                            Button("Remove group", role: .destructive) {
                                library.remove(group.id)
                                dismiss()
                            }
                        } message: {
                            Text("Your apps and any folders you added to the Dock will stay in place.")
                        }
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    do { try library.save(group); dismiss() }
                    catch { issue = error.localizedDescription }
                }
                .keyboardShortcut(.defaultAction).disabled(!group.valid)
            }
        }
        .padding(22).frame(width: 378)
        .onAppear { pinned = dockApps() }
        .alert("Couldn’t save group", isPresented: Binding(
            get: { issue != nil }, set: { if !$0 { issue = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(issue ?? "") }
    }

    private func dockRow(_ app: AppLink) -> some View {
        Toggle(isOn: Binding(get: { group.apps.contains { $0.id == app.id } }, set: { on in
            if on { group.apps.append(app) } else { group.apps.removeAll { $0.id == app.id } }
        })) {
            HStack {
                AppIcon(url: app.url, size: 22)
                Text(app.name).lineLimit(1).layoutPriority(1)
                Spacer()
                if let other = library.groups.first(where: { $0.id != group.id && $0.apps.contains { $0.id == app.id } }) {
                    Text("In \(other.name)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .toggleStyle(.checkbox)
    }

    private func chooseApps() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        if panel.runModal() == .OK { group.add(panel.urls) }
    }
}
