import SwiftUI

/// How much was removed.
struct RemovedStatistics: View {
    let history: RemovalHistory
    let sizeTitle: LocalizedStringKey
    /// Shows a title and an arrow, for when a tap opens the removed items.
    var isLink = false

    var body: some View {
        VStack(spacing: 14) {
            if isLink {
                HStack {
                    Label("Removed", systemImage: "trash").font(.headline)
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.secondary)
                }
            }
            numbers
        }
        .padding(16)
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 16))
        .contentShape(.rect)
    }

    private var numbers: some View {
        HStack {
            value(Text(history.photos, format: .number), "Photos removed")
            value(Text(history.videos, format: .number), "Videos removed")
            value(Text(history.size, format: .byteCount(style: .file)), sizeTitle)
        }
    }

    private func value(_ number: Text, _ title: LocalizedStringKey) -> some View {
        VStack(spacing: 2) {
            number.font(.title2.bold()).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
            Text(title).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
