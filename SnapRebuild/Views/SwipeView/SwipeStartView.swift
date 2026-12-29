import SnapCore
import SwiftUI

struct SwipeStartView: View {
    @Environment(Library.self) private var library

    var body: some View {
        NavigationStack {
            SwipeSetup(source: library,
                       explanation: "Swipe right to keep, left to remove and up if you are not sure. Removed photos are not saved.",
                       isJoiningVideos: library.joinedShare != nil) {
                RemovedView()
            }
            .navigationTitle("Swipe")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

extension Library: SwipeSource {
    static var sizeTitle: LocalizedStringKey { "Less to save" }

    func card(_ memory: Memory, isActive: Bool) -> some View { MemoryCard(memory: memory, isActive: isActive) }
    func thumbnail(_ memory: Memory) -> some View { Thumbnail(memory: memory) }
}
