import SwiftUI

@main
struct MemoryRestorerApp: App {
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
    }
}
