import SwiftUI

/// Asks whether to go on with the rest of Photos. Only shown when the Snapchat memories are done.
struct CleanPrompt: View {
    @Environment(Library.self) private var library
    @State private var isCleaning = false

    var body: some View {
        if library.isFinished {
            Button { isCleaning = true } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Do you have more photos to clean up?").font(.headline)
                        Text("Swipe through the rest of Photos").font(.subheadline).foregroundStyle(.secondary)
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
}
