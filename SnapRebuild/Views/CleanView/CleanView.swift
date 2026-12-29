import SwiftUI

struct CleanView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var cleaner = PhotoCleaner()

    var body: some View {
        NavigationStack {
            Group {
                switch cleaner.state {
                case .loading: ProgressView().controlSize(.large)
                case .noAccess: NoPhotoAccess(reason: "Allow full access in Settings to go through your photos.").padding(24)
                case .ready:
                    SwipeSetup(source: cleaner,
                               explanation: "Swipe right to keep, left to remove and up if you are not sure. Nothing is deleted until you say so under Removed.") {
                        RemovedPhotosView(cleaner: cleaner)
                    }
                }
            }
            .navigationTitle("Clean up Photos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") {
                cleaner.suggestions.stop()
                dismiss()
            } } }
        }
        .task { await cleaner.load() }
    }
}
