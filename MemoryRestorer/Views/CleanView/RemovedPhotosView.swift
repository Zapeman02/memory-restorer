import SwiftUI

struct RemovedPhotosView: View {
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
