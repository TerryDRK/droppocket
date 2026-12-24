import SwiftUI

extension ZIPController {
    var title: String {
        switch phase {
        case .options: "ZIP Options"
        case .repack: "Avoid duplicate files"
        case .review: "Review ZIP contents"
        case .ready: "ZIP ready"
        case .failed: "ZIP could not be created"
        case .contents: "Preview Contents"
        default: "ZIP"
        }
    }
}

extension PocketStore {
    var zipLabel: String {
        selected.isEmpty || selected.count == items.count ?
            "ZIP All (\(items.count))" : "ZIP Selected (\(selected.count))"
    }

    var zipDisabled: Bool { loading || readFailed || savingCopies || zip.active || library == nil }
}

struct ZIPMenu: View {
    let store: PocketStore

    var body: some View {
        Group {
            if !store.selected.isEmpty && store.selected.count < store.items.count {
                Button(store.zipLabel) { store.zip.start(store) }
            }
            Button("ZIP All (\(store.items.count))") { store.zip.start(store, all: true) }
            Button("ZIP Options…") { store.zip.options() }
        }
        .disabled(store.zipDisabled)
    }
}

struct ZIPButton: View {
    let store: PocketStore

    var body: some View {
        HStack(spacing: 4) {
            Button { store.zip.start(store) } label: {
                Label(store.zipLabel, systemImage: "doc.zipper")
            }
            .buttonStyle(.borderedProminent)
            .help("Create a ZIP (⌘J)")
            Menu { ZIPMenu(store: store) } label: { Image(systemName: "chevron.down") }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("ZIP options")
        }
        .disabled(store.zipDisabled)
    }
}

struct ZIPProgressView: View {
    let store: PocketStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack {
            if case .working(let progress) = store.zip.phase {
                VStack(spacing: 3) {
                    HStack {
                        Text(progress.verifying ? "Verifying" : "Compressing")
                        Spacer()
                        Text("\(PocketSize.bytes(progress.done).label) / \(PocketSize.bytes(progress.total).label)")
                            .monospacedDigit()
                    }.font(.caption)
                    ProgressView(value: Double(progress.done), total: Double(max(1, progress.total)))
                        .accessibilityLabel(progress.verifying ? "Verifying ZIP" : "Compressing")
                }
            } else {
                if !reduceMotion { ProgressView().controlSize(.small) }
                if case .publishing = store.zip.phase { Text("Saving ZIP…") }
                else { Text("Checking files…") }
                Spacer()
            }
            if case .publishing = store.zip.phase { EmptyView() }
            else { Button("Cancel") { store.zip.dismiss(store) } }
        }
        .frame(height: 28)
    }
}

struct ZIPView: View {
    let store: PocketStore
    @State private var editing = false
    @State private var name = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch store.zip.phase {
            case .options:
                @Bindable var zip = store.zip
                Toggle("Include hidden items in folders", isOn: $zip.includeHidden)
                Text("Links and Finder metadata are skipped. You can review exclusions before compression.")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Done") { zip.dismiss(store) }.buttonStyle(.borderedProminent)
            case .repack:
                Text("This ZIP and some of its source items are in the same batch. Which should be included?")
                Button("Archive Only") { store.zip.repack(.archive, in: store) }
                Button("Original Items Only") { store.zip.repack(.originals, in: store) }
                Button("Include Both") { store.zip.repack(.both, in: store) }
                Spacer()
                cancel
            case .review(let plan):
                Text(plan.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                list(plan.notes)
                HStack {
                    cancel
                    Spacer()
                    Button("Create ZIP") { store.zip.confirm(store) }.buttonStyle(.borderedProminent)
                }
            case .failed(let reason):
                Text(reason)
                Text("All input items are still in the pocket.").foregroundStyle(.secondary)
                Spacer()
                HStack {
                    Button("Back to Pocket") { store.zip.dismiss(store) }
                    Spacer()
                    Button("Retry") { store.zip.retry(store) }.buttonStyle(.borderedProminent)
                }
            case .contents(let filename, let paths):
                Text(filename).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                list(paths)
                Text("\(paths.count) entries").font(.caption).foregroundStyle(.secondary)
            case .ready(let id, let bytes):
                if let item = store.items.first(where: { $0.id == id }) {
                    ready(item, bytes: bytes)
                }
            default: EmptyView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 16).padding(.bottom, 4)
    }

    private var cancel: some View {
        Button("Cancel") { store.zip.dismiss(store) }
    }

    private func list(_ lines: [String]) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 7) {
                ForEach(lines.indices, id: \.self) { index in
                    Text(lines[index]).font(.callout).fixedSize(horizontal: false, vertical: true)
                }
            }.padding(10)
        }
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
    }

    private func ready(_ item: PocketItem, bytes: Int64) -> some View {
        let count = store.zip.request?.inputs.count ?? 0
        let remaining = store.items.count - count - 1
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    if editing {
                        TextField("Archive name", text: $name).focused($focused)
                            .onSubmit { store.zip.rename(name, in: store) }
                        Button("Done") { store.zip.rename(name, in: store) }
                    } else {
                        Text(item.name).font(.headline).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("Edit") {
                            name = item.name
                            editing = true
                            focused = true
                        }
                    }
                }
                let items = count == 1 ? "1 item" : "\(count) items"
                Text("\(items) · \(PocketSize.bytes(bytes).label) → \(PocketSize.total([item]).label)")
                    .font(.callout).foregroundStyle(.secondary)
            }
            .padding(12)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
            Spacer()
            Text("What stays in DropPocket?").fontWeight(.medium)
            HStack {
                Button("Keep ZIP Only") { store.zip.keep(store, only: true) }
                    .help("Keep ZIP Only (⌘Return)")
                Button("Keep Both") { store.zip.keep(store, only: false) }
                    .buttonStyle(.borderedProminent).help("Keep Both (Return)")
            }
            .disabled(editing)
            .controlSize(.large)
            Text(remaining == 0 ? "Original files stay in Finder." :
                    "Original files stay in Finder. Other pocket items stay in place.")
                .font(.callout).foregroundStyle(.secondary)
            Spacer()
        }
    }
}
