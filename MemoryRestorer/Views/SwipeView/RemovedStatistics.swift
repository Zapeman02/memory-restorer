import SwiftUI

/// How much was removed.
struct RemovedStatistics: View {
    let history: RemovalHistory
    let sizeTitle: LocalizedStringKey

    var body: some View {
        HStack {
            value(Text(history.photos, format: .number), "Photos removed")
            value(Text(history.videos, format: .number), "Videos removed")
            value(Text(history.size, format: .byteCount(style: .file)), sizeTitle)
        }
        .padding(16)
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 16))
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
