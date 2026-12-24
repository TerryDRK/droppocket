import SwiftUI

struct ShelfView: View {
    let store: PocketStore
    @Bindable var controls: ShelfControls
    let reorder: RowReorder
    let choose: (ShelfPanel.Choice) -> Void
    @State private var confirmingClear = false
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let preview: () -> Void
    let restore: () -> Void
    let dismiss: () -> Void

    var body: some View {
        Group {
            if controls.collapsed {
                Button(action: restore) {
                    HStack(spacing: 8) {
                        Image(.dropPocketMark).foregroundStyle(Color.accentColor)
                        Text(store.items.count > 999 ? "999+" : "\(store.items.count)")
                            .font(.headline).monospacedDigit()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open DropPocket")
                .accessibilityValue(store.items.count == 1 ? "1 item" : "\(store.items.count) items")
                .help("Reopen pocket")
            } else if controls.showingSettings {
                SettingsView(controls: controls)
            } else {
                shelf
            }
        }
        .background {
            let shape = RoundedRectangle(cornerRadius: 18)
            if reduceTransparency || contrast == .increased {
                shape.fill(Color(nsColor: .windowBackgroundColor))
            } else {
                shape.fill(.regularMaterial)
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(store.receiving ? Color.accentColor : Color.primary.opacity(contrast == .increased ? 0.7 : 0.16),
                              lineWidth: store.receiving ? 3 : (contrast == .increased ? 2 : 1))
                .allowsHitTesting(false)
        }
        .transaction { if reduceMotion { $0.disablesAnimations = true } }
        .onChange(of: store.notice) {
            if let notice = store.notice { announce(notice) }
        }
        .onChange(of: store.zip.presentsSheet) {
            if store.zip.presentsSheet { announce(store.zip.title) }
        }
    }

    private func announce(_ message: String) {
        guard let panel = NSApp.keyWindow as? ShelfPanel, panel.store === store else { return }
        AccessibilityNotification.Announcement(message).post()
    }

    private var shelf: some View {
        VStack(spacing: 0) {
            if store.zip.presentsSheet {
                HStack {
                    Image(systemName: "doc.zipper").foregroundStyle(Color.accentColor)
                    Text(store.zip.title).font(.headline)
                    Spacer()
                    Button { store.zip.dismiss(store) } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                        .accessibilityLabel("Close")
                }
                .frame(height: 46).padding(.horizontal, 16)
            } else if store.showingRemoved {
                HStack {
                    Button { store.showingRemoved = false } label: { Image(systemName: "chevron.left") }
                        .accessibilityLabel("Back to pocket")
                    Text("Recently Removed").font(.headline)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .frame(height: 46)
            } else {
                header
            }
            if let error = store.storageError {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    Text(error).font(.callout).fixedSize(horizontal: false, vertical: true)
                    if !store.readFailed { Button("Retry", action: store.retrySave) }
                }.padding(.horizontal, 14).padding(.bottom, 6)
            }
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
            if store.loading {
                Group {
                    if reduceMotion { Text("Opening pocket…") } else { ProgressView("Opening pocket…") }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if store.zip.presentsSheet {
                ZIPView(store: store)
            } else if store.showingRemoved {
                RemovedView(store: store)
            } else if store.items.isEmpty {
                empty
            } else {
                rows
                footer
            }
        }
        .alert("Clear Pocket?", isPresented: $confirmingClear) {
            Button("Save Copies…") { choose(.export(store.items, clearAfterSaving: true)) }
            Button("Clear Pocket", role: .destructive, action: store.clear)
            Button("Cancel", role: .cancel) {}
        } message: {
            let copies = store.localCount == 1 ? "1 temporary copy" : "\(store.localCount) temporary copies"
            Text("\(copies) will be recoverable for 7 days. Originals stay in Finder.")
        }
        .padding(.bottom, 12)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(.dropPocketMark).foregroundStyle(Color.accentColor).accessibilityHidden(true)
            Text("DropPocket").font(.headline)
            if store.importing || store.savingCopies {
                if reduceMotion { Image(systemName: "hourglass") }
                else { ProgressView().controlSize(.small) }
            }
            Spacer()
            if store.receiving {
                Text("Release to add").foregroundStyle(Color.accentColor)
            } else if !store.items.isEmpty {
                Text(store.items.count == 1 ? "1 item" : "\(store.items.count) items")
                    .foregroundStyle(.secondary)
            }
            Button { controls.pinned.toggle() } label: {
                Image(systemName: controls.pinned ? "pin.fill" : "pin")
                    .foregroundStyle(controls.pinned ? Color.accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .help(controls.pinned ? "Unpin (⌘P)" : "Pin Open (⌘P)")
            .accessibilityLabel("Pin Open")
            .accessibilityValue(controls.pinned ? "On" : "Off")
            Button(action: store.undo) { Image(systemName: "arrow.uturn.backward") }
                .buttonStyle(.plain)
                .disabled(!store.canUndo)
                .help("Undo (⌘Z)")
                .accessibilityLabel("Undo")
            Menu {
                Button("Add Files…") { choose(.add) }
                Button("Add Local Copies…") { choose(.local) }.disabled(store.readFailed || store.loading)
                Button("Paste Files") { FileDrag.paste(store) }
                Button("Copy Files") { FileDrag.copy(store) }.disabled(store.items.isEmpty)
                Button(store.delivery().count > 1 ? "Save Copies…" : "Save a Copy…") {
                    let batch = store.delivery()
                    if store.ready(batch) { choose(.export(batch, clearAfterSaving: false)) }
                }.disabled(store.items.isEmpty || store.savingCopies)
                Button("Select All", action: store.selectAll).disabled(store.items.isEmpty)
                Button("Quick Look", action: preview).disabled(store.highlightedID == nil)
                if !store.items.isEmpty { ZIPMenu(store: store) }
                Divider()
                Button("Remove Selected", action: store.removeSelected)
                    .disabled(store.selected.isEmpty || !store.selected.isDisjoint(with: store.zip.protectedIDs))
                Button("Clear Pocket") {
                    if store.localCount == 0 { store.clear() } else { confirmingClear = true }
                }.disabled(store.items.isEmpty || store.savingCopies || store.zip.active)
                Button("Recently Removed (\(store.removed.count))") { store.showingRemoved = true }
                    .disabled(store.zip.active)
                Divider()
                Button("Settings…") { controls.showingSettings = true }.disabled(store.zip.active)
                Divider()
                Button("Hide Pocket", action: dismiss)
                Button("Quit DropPocket") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis.circle").font(.system(size: 16))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Pocket actions")
        }
        .padding(.horizontal, 16)
        .frame(height: 46)
    }

    private var empty: some View {
        VStack(spacing: 10) {
            Image(systemName: store.receiving ? "tray.and.arrow.down.fill" : "tray.and.arrow.down")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text("Drop files here").font(.headline)
            Text("Originals stay in Finder.")
                .font(.callout)
                .foregroundStyle(.secondary)
            addButton.padding(.top, 6)
            if !store.removed.isEmpty {
                Button("Recently Removed (\(store.removed.count))") { store.showingRemoved = true }
                    .buttonStyle(.link)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .allowsHitTesting(false)
        }
        .padding(.horizontal, 12)
    }

    private var addButton: some View {
        Button { choose(.add) } label: { Label("Add Files…", systemImage: "plus") }
            .help("Choose files or folders (⌘O)")
    }

    private var footer: some View {
        let count = store.selected.count
        let batch = store.delivery()
        let zip = batch.count == 1 && batch.first?.archive != nil
        return VStack(spacing: 9) {
            HStack {
                addButton.labelStyle(.iconOnly)
                Button(action: preview) { Image(systemName: "eye") }
                    .disabled(store.highlightedID == nil)
                    .accessibilityLabel("Quick Look")
                    .help("Quick Look (Space)")
                Spacer()
                if count == 0 {
                    Text("Total")
                } else {
                    Button("\(count) selected  ×", action: store.clearSelection)
                        .buttonStyle(.plain)
                        .help("Clear selection")
                }
                Text(PocketSize.total(batch).label).monospacedDigit()
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            if store.zip.active {
                ZIPProgressView(store: store)
            } else {
                HStack(spacing: 6) {
                    if zip, let item = batch.first {
                        Button("Preview Contents") { store.zip.preview(item, in: store) }
                            .controlSize(.small)
                        Button("Save As…") {
                            if store.ready(batch) { choose(.export(batch, clearAfterSaving: false)) }
                        }.disabled(store.savingCopies).controlSize(.small)
                    } else {
                        ZIPButton(store: store)
                    }
                    Spacer(minLength: 0)
                    let label = count == 0 ? "Drag All (\(batch.count))" : "Drag \(count)"
                    Label(zip ? "Drag ZIP" : label, systemImage: "hand.draw")
                        .font(.callout.weight(.semibold))
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(Color.accentColor, in: Capsule())
                        .foregroundStyle(.white)
                        .overlay { DragHandle(store: store) }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(zip ? "Drag ZIP" : label)
                        .accessibilityValue("\(batch.count) items")
                        .accessibilityHint("Activate to copy the files for Finder.")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { FileDrag.copy(store) }
                        .help("Drag copies of \(batch.count) items to another app")
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 9)
    }

    private var rows: some View {
        let counts = Dictionary(grouping: store.items, by: \.name).mapValues(\.count)
        return ScrollViewReader { proxy in
            GeometryReader { viewport in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(store.items) { item in
                            row(item, showParent: counts[item.name, default: 0] > 1)
                                .id(item.id)
                        }
                    }
                    .background { RowSurface(reorder: reorder) }
                    .overlay(alignment: .top) {
                        if let slot = reorder.slot {
                            Capsule().fill(Color.accentColor).frame(height: 2)
                                .offset(y: CGFloat(slot) * RowReorder.pitch - 1)
                                .allowsHitTesting(false)
                        }
                    }
                    .padding(4)
                    .frame(minHeight: viewport.size.height, alignment: .top)
                    .background {
                        Color.clear.contentShape(Rectangle()).onTapGesture { store.clearSelection() }
                    }
                }
            }
            .onChange(of: store.repeated) {
                if let id = store.items.first(where: { store.repeated.contains($0.id) })?.id {
                    proxy.scrollTo(id)
                }
            }
            .onChange(of: store.highlightedID) {
                guard let id = store.highlightedID, let row = store.items.first(where: { $0.id == id }) else { return }
                proxy.scrollTo(id)
                announce("\(row.name), \(store.selected.count) selected")
            }
        }
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 10)
        // Expose the full ordered set even when AppKit has recycled an
        // offscreen row or its native drag overlays hide SwiftUI children.
        .accessibilityRepresentation {
            VStack {
                ForEach(store.items) { item in
                    let parent = counts[item.name, default: 0] > 1 && !item.file.owned
                    let name = parent ? item.name + ", " + item.url.deletingLastPathComponent().lastPathComponent : item.name
                    let detail = item.file.available ? PocketSize.total([item]).label : "Access needed"
                    Button(name) { store.select(item.id) }
                        .accessibilityValue(detail)
                        .accessibilityAddTraits(store.selected.contains(item.id) ? .isSelected : [])
                        .accessibilityAction(named: "Toggle selection") { store.select(item.id, toggling: true) }
                        .accessibilityAction(named: "Move up") { store.nudge(item.id, by: -1) }
                        .accessibilityAction(named: "Move down") { store.nudge(item.id, by: 1) }
                    if !item.file.available && !item.file.owned {
                        Button("Locate \(item.name)") { choose(.locate(item)) }
                    }
                    Button("Remove \(item.name) from pocket") { store.remove(item.id) }
                        .disabled(store.zip.protectedIDs.contains(item.id))
                }
            }
        }
    }

    private func row(_ item: PocketItem, showParent: Bool) -> some View {
        let selected = store.selected.contains(item.id)
        return HStack(spacing: 6) {
            Image(systemName: "line.3.horizontal")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 32)
                .overlay { ReorderGrip(id: item.id, reorder: reorder) }
                .help("Drag to reorder")
                .accessibilityHidden(true)
            HStack(spacing: 8) {
                Thumbnail(item: item)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name).lineLimit(1).truncationMode(.middle)
                    if !item.file.available {
                        Text(item.file.owned ? "Local copy unavailable" : "Access needed")
                            .font(.caption).foregroundStyle(.primary)
                    } else if item.file.owned {
                        Text(item.archive?.saved == true ? "Copy saved" : "Temporary")
                            .font(.caption).foregroundStyle(.secondary)
                    } else if showParent {
                        Text(item.url.deletingLastPathComponent().lastPathComponent)
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if item.file.available {
                    Text(PocketSize.total([item]).label)
                        .font(.caption).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                }
            }
            .frame(height: RowReorder.pitch)
            .overlay { DragHandle(store: store, row: item.id) }
            .help(item.url.path)
            if selected {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true).allowsHitTesting(false)
            }
            if !item.file.available && !item.file.owned {
                Button("Locate…") { choose(.locate(item)) }.controlSize(.small)
            }
            Button { store.remove(item.id) } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .disabled(store.zip.protectedIDs.contains(item.id))
            .accessibilityLabel("Remove \(item.name) from pocket")
        }
        .padding(.leading, 4)
        .padding(.trailing, 8)
        .background(Color.accentColor.opacity(selected ? 0.22 : 0), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            if store.repeated.contains(item.id) || store.highlightedID == item.id {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(contrast == .increased ? Color.primary : .accentColor,
                                  lineWidth: contrast == .increased ? 2 : 1.25)
                    .allowsHitTesting(false)
            }
        }
        .opacity(reorder.id == item.id ? 0.45 : 1)
    }
}
