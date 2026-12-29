import SwiftUI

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

extension Library.OpenError {
    var title: LocalizedStringKey {
        switch self {
        case .notDeleted: "Could not delete"
        case .notMoved: "Some ZIP files could not be moved"
        case .missingHistory, .noMemories, .unreadable: "Could not rebuild"
        }
    }

    var message: LocalizedStringKey {
        switch self {
        case .missingHistory:
            "Open the first ZIP before the others, the one without a number at the end. It holds the dates and places."
        case .notDeleted:
            "Some ZIP files are still there and nothing in them is lost. Check that there is enough free space and try again."
        case .notMoved:
            "They are still in Files and work as before. Check that there is enough free space and try again."
        case .noMemories:
            "There are no memories in these files. Choose the ZIP files from Snapchat."
        case .unreadable:
            "The ZIP files are not complete, probably because the download stopped. Download them again."
        }
    }
}
