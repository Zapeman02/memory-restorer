import SnapCore
import SwiftUI

struct Thumbnail: View {
    let memory: Memory
    @Environment(Library.self) private var library
    @State private var image: UIImage?

    var body: some View {
        Color(.secondarySystemBackground)
            .overlay {
                if let image = image ?? library.thumbnails?.cached(memory) {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .clipped()
            .overlay(alignment: .bottomLeading) {
                if memory.kind == .video { VideoMark() }
            }
            .contentShape(.rect)
            .task(id: memory.id) { image = await library.thumbnails?.load(memory) }
    }
}
