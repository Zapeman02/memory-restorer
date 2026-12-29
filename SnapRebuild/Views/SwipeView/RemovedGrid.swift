import SwiftUI

/// The removed items. Opening one lets the user swipe through them again.
struct RemovedGrid<Source: SwipeSource>: View {
    let source: Source
    @State private var opened: Source.Item?

    var body: some View {
        ScrollView {
            let history = source.allRemoved
            if !history.isEmpty { RemovedStatistics(history: history, sizeTitle: Source.sizeTitle).padding(16) }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 3), spacing: 2) {
                ForEach(source.removed) { item in
                    Button { opened = item } label: {
                        source.thumbnail(item).aspectRatio(3 / 4, contentMode: .fit)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(item.date, format: .dateTime.day().month(.wide).year()))
                    .accessibilityIdentifier("removed")
                }
            }
            if !source.removed.isEmpty {
                Text("Tap one to look again. Swipe right to put it back.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(24)
            }
        }
        .overlay {
            if source.removed.isEmpty { ContentUnavailableView("Removed is empty", systemImage: "trash") }
        }
        .navigationTitle("Removed")
        .fullScreenCover(item: $opened, onDismiss: source.arrange) {
            SwipeView(source: source, items: source.removed, first: $0)
        }
    }
}
