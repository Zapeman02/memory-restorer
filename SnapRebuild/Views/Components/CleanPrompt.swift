import SwiftUI

/// Opens the clean up of everything in Photos.
struct CleanPrompt: View {
    @State private var isCleaning = false

    var body: some View {
        Button { isCleaning = true } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Clean up Photos").font(.headline)
                    Text("Make room on your phone").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.leading)
            .padding(16)
            .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 16))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("clean-photos")
        .fullScreenCover(isPresented: $isCleaning) { CleanView() }
    }
}
