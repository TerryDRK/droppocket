import SwiftUI

struct SettingsView: View {
    @Bindable var controls: ShelfControls
    @State private var shortcuts = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    if shortcuts { shortcuts = false }
                    else { controls.showingSettings = false }
                } label: { Image(systemName: "chevron.left") }
                .accessibilityLabel(shortcuts ? "Back to settings" : "Back to pocket")
                Text(shortcuts ? "Keyboard Shortcuts" : "Settings").font(.headline)
                Spacer()
            }
            .frame(height: 46)
            if shortcuts {
                ScrollView {
                    VStack(spacing: 10) {
                        shortcut("Open settings", "⌘,")
                        shortcut("Pin open", "⌘P")
                        shortcut("Add files", "⌘O")
                        shortcut("Add local copies", "⇧⌘O")
                        shortcut("Paste files from Finder", "⌘V")
                        shortcut("Copy files for Finder", "⌘C")
                        shortcut("Select / extend", "↑ ↓  /  ⇧↑ ⇧↓")
                        shortcut("Move focus only", "⌥↑ ⌥↓")
                        shortcut("Toggle focused row", "⌥Space")
                        shortcut("Select all / clear selection", "⌘A  /  ⇧⌘A")
                        shortcut("Move focused row", "⌘↑ ⌘↓")
                        shortcut("Quick Look", "Space")
                        shortcut("ZIP selection / all", "⌘J  /  ⇧⌘J")
                        shortcut("Keep both / ZIP only", "↩  /  ⌘↩")
                        shortcut("Save a copy", "⌘S")
                        shortcut("Remove selection", "Delete")
                        shortcut("Undo", "⌘Z")
                        shortcut("Cancel or close", "Esc")
                    }.padding(12)
                }
                .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
            } else {
                VStack(alignment: .leading, spacing: 11) {
                    HStack {
                        Text("Open at Edge").accessibilityHidden(true)
                        Spacer()
                        Picker("Open at Edge", selection: $controls.edge) {
                            ForEach(ShelfEdge.allCases, id: \.self) { edge in
                                Text(edge.rawValue).tag(edge)
                            }
                        }
                        .labelsHidden().pickerStyle(.segmented).frame(width: 176)
                    }
                    Toggle(isOn: $controls.shortcutEnabled) {
                        HStack {
                            Text("Global Shortcut")
                            Spacer()
                            Text("⌃⌥⌘P").foregroundStyle(.secondary)
                        }
                    }
                    if controls.shortcutUnavailable {
                        Text("Shortcut unavailable. Use the menu bar icon.").font(.caption)
                    }
                    Divider()
                    HStack {
                        Text("Pin Open").accessibilityHidden(true)
                        Spacer()
                        Toggle("Pin Open", isOn: $controls.pinned).labelsHidden()
                    }
                    Text(controls.pinned ? "Keep the shelf open after each drop." :
                            "After a successful drag, click the count to reopen.")
                        .font(.callout).foregroundStyle(.secondary)
                    Divider()
                    HStack {
                        Text("After ZIP").accessibilityHidden(true)
                        Spacer()
                        Picker("After ZIP", selection: $controls.zipChoice) {
                            ForEach(ZIPChoice.allCases, id: \.self) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }.labelsHidden().frame(width: 176)
                    }
                    Text("ZIP Only removes rows from the pocket. Finder originals stay where they are.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .toggleStyle(.switch)
                .controlSize(.small)
                Spacer(minLength: 6)
                HStack {
                    Button("Keyboard Shortcuts") { shortcuts = true }
                    Spacer()
                    Button("Done") { controls.showingSettings = false }.buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
    }

    private func shortcut(_ title: String, _ keys: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(keys).foregroundStyle(.secondary).monospaced()
        }.accessibilityElement(children: .combine)
    }
}
