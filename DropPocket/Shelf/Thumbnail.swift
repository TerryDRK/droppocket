import QuickLookThumbnailing
import SwiftUI

struct Thumbnail: View {
    let item: PocketItem
    @Environment(\.displayScale) private var scale
    @State private var image: NSImage?

    var body: some View {
        Group {
            if !item.file.available {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
            } else if let image {
                Image(nsImage: image).resizable().scaledToFit()
            } else {
                Image(systemName: item.file.isDirectory ? "folder.fill" : "doc.fill")
                    .font(.title2).foregroundStyle(Color.accentColor)
            }
        }
        .frame(width: 28, height: 28)
        .accessibilityHidden(true)
        .task(id: ObjectIdentifier(item)) {
            image = nil
            guard item.file.available else { return }
            let request = QLThumbnailGenerator.Request(
                fileAt: item.url, size: CGSize(width: 32, height: 32),
                scale: scale, representationTypes: .all
            )
            let result = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
            guard !Task.isCancelled else { return }
            image = result?.nsImage ?? NSWorkspace.shared.icon(forFile: item.url.path)
        }
    }
}
