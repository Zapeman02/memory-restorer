import SnapCore
import SwiftUI

struct UnsureView: View {
    @Environment(Library.self) private var library
    @State private var edited: Memory?
    @State private var kind = MediaKind.photo

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Show", selection: $kind) {
                    Text("Photos (\(count(.photo)))").tag(MediaKind.photo)
                    Text("Videos (\(count(.video)))").tag(MediaKind.video)
                }
                .pickerStyle(.segmented)
                .padding(16)
                list
            }
            .navigationTitle("Unsure")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $edited) { memory in
                if memory.issues.contains(.clipOrderUnclear) {
                    ClipOrderView(memory: memory, pieces: library.pieces(of: memory))
                } else {
                    EditView(memory: memory)
                }
            }
        }
    }

    private func count(_ kind: MediaKind) -> Int {
        library.unsure.count { $0.kind == kind }
    }

    private var list: some View {
        List(library.unsure.filter { $0.kind == kind }) { memory in
            Button { edited = memory } label: {
                HStack(spacing: 16) {
                    Thumbnail(memory: memory)
                        .frame(width: 66, height: 88)
                        .clipShape(.rect(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(memory.date, format: .dateTime.day().month(.wide).year()).font(.headline)
                        ForEach(memory.issues, id: \.self) { issue in
                            Text(issue.explanation).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("unsure")
        }
        .listStyle(.plain)
        .overlay {
            if count(kind) == 0 {
                ContentUnavailableView("Nothing to check", systemImage: "checkmark.circle",
                                       description: Text("Everything here has a date and is in the album."))
            }
        }
    }
}
