import SwiftUI

struct NoPhotoAccess: View {
    let reason: LocalizedStringKey

    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 16) {
            ContentUnavailableView("No access to Photos", systemImage: "lock.fill", description: Text(reason))
            Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
                .buttonStyle(PrimaryButtonStyle())
        }
    }
}
