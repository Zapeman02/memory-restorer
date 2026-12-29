import SnapCore
import SwiftUI

/// A photo, or the first frame of a video.
struct StillPicture: View {
    let memory: Memory
    var showsOverlay = true
    var maxPixels = 2600
    @Environment(Library.self) private var library
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
            } else {
                ProgressView()
            }
        }
        .task(id: showsOverlay) {
            image = try? await library.export?.preview(memory, maxPixels: maxPixels, withOverlay: showsOverlay)
        }
    }
}
