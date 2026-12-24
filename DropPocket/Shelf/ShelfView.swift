import SwiftUI

struct ShelfView: View {
    let store: PocketStore
    @Bindable var controls: ShelfControls
    let dismiss: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            if let notice = store.notice {
                HStack {
                    Text(notice).font(.caption).lineLimit(2)
                    Spacer()
                    Button(action: store.dismissNotice) { Image(systemName: "xmark") }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Dismiss message")
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }

            Group {
                if store.items.isEmpty {
                    empty
                } else {
                    rows
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            .padding(.horizontal, 12)

            if !store.items.isEmpty {
                HStack {
                    Text("Drag a file or the whole pocket")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Label("Drag All (\(store.items.count))", systemImage: "hand.draw")
                        .font(.callout.weight(.semibold))
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(Color.accentColor, in: Capsule())
                        .foregroundStyle(.white)
                        .overlay { DragHandle(store: store, items: store.items) }
                        .help("Drag copies of all files to another app")
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
            }
        }
        .padding(.bottom, 12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(store.receiving ? Color.accentColor : .secondary.opacity(0.2),
                              lineWidth: store.receiving ? 3 : 1)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("DropPocket").font(.headline)
            if store.importing { ProgressView().controlSize(.small) }
            Spacer()
            if store.receiving {
                Text("Release to add").foregroundStyle(Color.accentColor)
            } else if !store.items.isEmpty {
                Text(store.items.count == 1 ? "1 item" : "\(store.items.count) items")
                    .foregroundStyle(.secondary)
            }
            Menu {
                Picker("Open at Edge", selection: $controls.edge) {
                    ForEach(ShelfEdge.allCases, id: \.self) { edge in
                        Text(edge.rawValue).tag(edge)
                    }
                }
                Toggle("Global Shortcut  ⌃⌥⌘P", isOn: $controls.shortcutEnabled)
                if controls.shortcutUnavailable { Text("Shortcut unavailable") }
                Divider()
                Button("Hide Pocket", action: dismiss)
                Button("Quit DropPocket") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 16))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Pocket actions")
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
    }

    private var empty: some View {
        VStack(spacing: 12) {
            Image(systemName: store.receiving ? "tray.and.arrow.down.fill" : "tray.and.arrow.down")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text("Drop files here")
                .font(.body.weight(.medium))
            Text("Originals stay in Finder.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var rows: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(store.items) { item in
                        row(item).id(item.id)
                    }
                }
                .padding(6)
            }
            .onChange(of: store.repeated) {
                if let id = store.items.first(where: { store.repeated.contains($0.id) })?.id {
                    proxy.scrollTo(id)
                }
            }
        }
    }

    private func row(_ item: PocketItem) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: item.file.isDirectory ? "folder.fill" : "doc.fill")
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name).lineLimit(1).truncationMode(.middle)
                    if store.items.contains(where: { $0.id != item.id && $0.name == item.name }) {
                        Text(item.url.deletingLastPathComponent().lastPathComponent)
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(height: 34)
            .overlay { DragHandle(store: store, items: [item]) }
            .help(item.url.path)
            Button { store.remove(item.id) } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(item.name) from pocket")
        }
        .padding(.horizontal, 8)
        .background(Color.accentColor.opacity(store.repeated.contains(item.id) ? 0.2 : 0),
                    in: RoundedRectangle(cornerRadius: 7))
    }
}
