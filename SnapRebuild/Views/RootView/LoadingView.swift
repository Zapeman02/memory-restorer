import SwiftUI

struct LoadingView: View {
    let title: LocalizedStringKey

    @Environment(Library.self) private var library

    var body: some View {
        VStack(spacing: 16) {
            ProgressView(value: library.openedShare).tint(.brand)
            Text(title).font(.title2.bold()).multilineTextAlignment(.center)
            if library.downloadsZips {
                Text("Some ZIP files are in iCloud Drive and are downloaded first.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(24)
    }
}
