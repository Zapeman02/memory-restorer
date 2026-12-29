import SwiftUI

/// Everything that has been removed so far, both Snapchat memories and from Photos.
struct TotalRemoved: View {
    @Environment(Library.self) private var library

    var body: some View {
        let histories = [library.allRemoved, PhotoRemovals.shared.history]
        let count = histories.reduce(0) { $0 + $1.photos + $1.videos }
        let size = histories.reduce(Int64(0)) { $0 + $1.size }
        if count > 0 {
            Label("\(count) removed in total, about \(size.formatted(.byteCount(style: .file)))", systemImage: "sparkles")
                .font(.subheadline.bold())
                .accessibilityIdentifier("total-removed")
        }
    }
}
