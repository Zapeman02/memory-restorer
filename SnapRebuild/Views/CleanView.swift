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
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .task { await cleaner.load() }
    }
}

private struct RemovedPhotosView: View {
    let cleaner: PhotoCleaner
    @State private var isDeleted = false

    var body: some View {
        RemovedGrid(source: cleaner)
            .safeAreaInset(edge: .bottom) {
                if !cleaner.removed.isEmpty {
                    VStack(spacing: 8) {
                        Button("Delete \(cleaner.removed.count) from Photos", role: .destructive) {
                            Task { isDeleted = await cleaner.deleteRemoved() }
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .foregroundStyle(.red)
                        Text("iOS asks first. They stay in Recently Deleted for up to 30 days.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(.bar)
                }
            }
            .alert("Deleted from Photos", isPresented: $isDeleted) {
                Button("OK") {}
            } message: {
                Text("The space is freed when you empty Recently Deleted in Photos, or after 30 days.")
            }
    }
}
