import SwiftUI

struct LibraryView: View {
    @Environment(Library.self) private var library

    var body: some View {
        TabView {
            Tab("Album", systemImage: "photo.on.rectangle") { AlbumView() }
            Tab("Swipe", systemImage: "hand.draw") { SwipeStartView() }
            Tab("Unsure", systemImage: "questionmark.circle") { UnsureView() }
                .badge(library.unsure.count)
            Tab("Settings", systemImage: "gearshape") { SettingsView() }
        }
        .tint(.primary)
    }
}
