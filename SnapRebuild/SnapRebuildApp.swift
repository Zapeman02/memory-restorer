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
    }
}

struct RootView: View {
    @Environment(Library.self) private var library

    var body: some View {
        @Bindable var library = library
        Group {
            switch library.phase {
            case .start: StartView()
            case .importing: LoadingView(title: "Reading your ZIP files")
            case .moving: LoadingView(title: "Moving the ZIP files into the app")
            case .summary: SummaryView()
            case .opening, .browsing: LibraryView()
            }
        }
        .alert(item: $library.openError) { error in
            Alert(title: Text(error.title), message: Text(error.message))
        }
    }
}
