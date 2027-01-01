import SwiftUI

/// A row that leads somewhere.
struct RowLabel: View {
    let title: Text
    let symbol: String
    var detail: Text?

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.title3).foregroundStyle(Color.brand).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                title.font(.headline)
                detail?.font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.leading)
        .padding(16)
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 16))
        .contentShape(.rect)
    }
}
