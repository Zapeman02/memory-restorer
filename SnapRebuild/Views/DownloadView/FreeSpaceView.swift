import SwiftUI

/// How much space is free, and whether the ZIPs that are left will fit.
struct FreeSpaceView: View {
    var zips = 0
    /// True when ZIPs already wait for space.
    var isFull = false
    @State private var isCleaning = false
    @State private var free = FreeSpace.bytes

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let free {
                Label("\(free.formatted(.byteCount(style: .file))) free on this iPhone", systemImage: "internaldrive").font(.subheadline.bold())
                if zips > 0 {
                    Text("Up to \(FreeSpace.needed(forZips: zips).formatted(.byteCount(style: .file))) is needed to download and save everything at once.")
                        .foregroundStyle(.secondary)
                    if isShort(free) {
                        Text("Everything may not fit at once. The rest then waits until you have saved and deleted the first ones.")
                            .foregroundStyle(.orange)
                    }
                }
                if isShort(free) {
                    Button("Clean up Photos") { isCleaning = true }.font(.subheadline.bold()).frame(minHeight: 36)
                }
            }
        }
        .font(.footnote)
        .fullScreenCover(isPresented: $isCleaning) { CleanView() }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task {
            while !Task.isCancelled {
                free = FreeSpace.bytes
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private func isShort(_ free: Int64) -> Bool { isFull || FreeSpace.needed(forZips: zips) > free }
}
