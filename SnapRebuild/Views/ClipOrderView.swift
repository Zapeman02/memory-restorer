import SnapCore
import SwiftUI

/// Lets the user decide when the app cannot tell in which order the pieces of a video belong.
struct ClipOrderView: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    private let original: Memory
    @State private var pieces: [Memory]

    init(memory: Memory, pieces: [Memory]) {
        original = memory
        _pieces = State(initialValue: pieces)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VideoPlayerView(memory: .joining(pieces), isActive: true, maxPixels: 1200, isFullScreen: false)
                    .id(pieces.map(\.id))
                    .frame(maxHeight: 320)
                    .padding(16)
                List {
                    Section {
                        ForEach(pieces) { piece in
                            HStack(spacing: 16) {
                                Thumbnail(memory: piece)
                                    .frame(width: 48, height: 64)
                                    .clipShape(.rect(cornerRadius: 8))
                                Text(piece.date, format: .dateTime.day().month().hour().minute().second())
                            }
                        }
                        .onMove { pieces.move(fromOffsets: $0, toOffset: $1) }
                    } footer: {
                        Text("Drag the clips into the right order. The video above plays them as they are now.")
                    }
                }
                .environment(\.editMode, .constant(.active))
                VStack(spacing: 12) {
                    Button("Join in this order") { finish(order: pieces.map(\.id)) }.buttonStyle(PrimaryButtonStyle())
                    Button("Keep as separate videos") { finish(order: nil) }.buttonStyle(SecondaryButtonStyle())
                    Button("Remove", role: .destructive) {
                        library.remove([original.id])
                        dismiss()
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .foregroundStyle(.red)
                }
                .padding(24)
            }
            .navigationTitle("Split video")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }

    private func finish(order: [Memory.ID]?) {
        library.resolveClips(of: original, order: order)
        dismiss()
    }
}
