import SwiftUI

/// Opens the clean up of everything in Photos.
struct CleanPrompt: View {
    @State private var isCleaning = false

    var body: some View {
        Button { isCleaning = true } label: {
            RowLabel(title: Text("Clean up Photos"), symbol: "photo.stack", detail: Text("Make room on your phone"))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("clean-photos")
        .fullScreenCover(isPresented: $isCleaning) { CleanView() }
    }
}
