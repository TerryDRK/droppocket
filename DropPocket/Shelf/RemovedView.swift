import SwiftUI

struct RemovedView: View {
    let store: PocketStore
    @State private var deleting: Removal?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Temporary copies stay here for 7 days.")
                .font(.callout).foregroundStyle(.secondary)
            if store.removed.isEmpty {
                Text("No recently removed copies")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(store.removed.reversed()) { entry in
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(entry.item.name).lineLimit(1).truncationMode(.middle)
                                    Text("Expires \(entry.expires.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Restore") { Task { await store.restore(entry.id) } }
                                Button { deleting = entry } label: {
                                    Image(systemName: "trash")
                                }
                                .disabled(store.transferring)
                                .accessibilityLabel("Delete local copy of \(entry.item.name)")
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .alert("Permanently delete this local copy?", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { entry in
            Button("Delete", role: .destructive) { store.deleteLocalCopy(entry.id) }
            Button("Cancel", role: .cancel) {}
        } message: { entry in
            Text("“\(entry.item.name)” cannot be recovered from DropPocket after deletion.")
        }
    }
}
