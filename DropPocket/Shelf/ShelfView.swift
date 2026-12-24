import SwiftUI

struct ShelfView: View {
    let dismiss: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("DropPocket")
                    .font(.headline)
                Spacer()
                Menu {
                    Button("Hide Pocket", action: dismiss)
                    Divider()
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

            VStack(spacing: 12) {
                Image(systemName: "tray")
                    .font(.system(size: 36, weight: .light))
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
                Text("Your pocket is empty")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            .padding([.horizontal, .bottom], 12)
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(.quaternary)
        }
    }
}
