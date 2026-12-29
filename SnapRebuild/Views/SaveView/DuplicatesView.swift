import SnapCore
import SwiftUI

/// Lets the user check what was left out, and save it anyway.
struct DuplicatesView: View {
    let job: SaveJob
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 3), spacing: 2) {
                ForEach(job.duplicates) { memory in
                    Thumbnail(memory: memory).aspectRatio(3 / 4, contentMode: .fit)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button("Save these anyway") {
                guard let export = library.export else { return }
                job.start(job.duplicates, from: export, to: .photos(skipsDuplicates: false))
                dismiss()
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(24)
        }
        .navigationTitle("Already in Photos")
    }
}
