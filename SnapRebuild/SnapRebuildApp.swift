import SwiftUI

@main
struct SnapRebuildApp: App {
    @State private var library = Library()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(library)
                .task { 
                    await library.restore()
                    await library.openLaunchExport()
                 }
        }
        .backgroundTask(.urlSession(SnapchatDownloader.sessionID)) { await SnapchatDownloader.shared.finishBackgroundEvents() }
    }
}
