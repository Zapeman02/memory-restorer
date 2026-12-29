import SnapCore
import SwiftUI

struct MemoryCard: View {
    let memory: Memory
    let isActive: Bool

    var body: some View {
        if memory.kind == .video {
            VideoPlayerView(memory: memory, isActive: isActive, maxPixels: 1600, isFullScreen: false)
        } else {
            StillPicture(memory: memory, maxPixels: 1600)
        }
    }
}
