import SwiftUI

struct RemovedView: View {
    @Environment(Library.self) private var library
    @State private var asksToEmpty = false

    var body: some View {
        RemovedGrid(source: library)
            .toolbar {
                Button("Empty") { asksToEmpty = true }.disabled(library.removed.isEmpty)
            }
            .alert("Delete \(library.removed.count) memories for good?", isPresented: $asksToEmpty) {
                Button("Delete", role: .destructive, action: library.emptyRemoved)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("They disappear from the app and cannot be put back. Copies in Photos are not touched. The space they take in the ZIP files is freed when you delete the ZIP files.")
            }
    }
}
