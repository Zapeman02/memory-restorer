import SnapCore
import SwiftUI

/// Lets the user decide which pieces belong together, and in which order, when the app cannot tell.
struct ClipOrderView: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    private let original: Memory
    @State private var joined: [Memory]
    @State private var separate: [Memory] = []
    /// A separate one that is played on its own.
    @State private var previewed: Memory?
    @State private var playing: Int?
    @State private var jump: ClipJump?

    init(memory: Memory, pieces: [Memory]) {
        original = memory
        _joined = State(initialValue: pieces)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                player
                clips
                buttons
            }
            .navigationTitle("Split video")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem {
                    Button("Remove", systemImage: "trash", role: .destructive) {
                        library.remove([original.id])
                        dismiss()
                    }
                    .tint(.red)
                }
            }
        }
    }

    private var shown: Memory? { previewed ?? (joined.isEmpty ? separate.first : .joining(joined)) }

    @ViewBuilder
    private var player: some View {
        if let shown {
            VideoPlayerView(memory: shown, isActive: true, maxPixels: 1200, isFullScreen: false, jump: jump) { playing = $0 }
                .id(shown.clips.map(\.id))
                .overlay(alignment: .topLeading) {
                    if previewed == nil, let playing, joined.count > 1 {
                        Text("Clip \(playing + 1) of \(joined.count)")
                            .font(.subheadline.bold())
                            .foregroundStyle(.black)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.brand, in: .capsule)
                            .accessibilityIdentifier("playing-clip")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: 280)
                .padding(16)
        }
    }

    private var clips: some View {
        List {
            Section {
                ForEach(Array(joined.enumerated()), id: \.element.id) { index, clip in
                    row(clip, number: index + 1, isPlaying: previewed == nil && playing == index) {
                        previewed = nil
                        jump = ClipJump(clip: index)
                    }
                }
                .onMove {
                    joined.move(fromOffsets: $0, toOffset: $1)
                    previewed = nil
                    jump = nil
                }
            } header: {
                Text("One video")
            } footer: {
                Text("Tap a clip to play it. Drag to change the order. Use the scissors for a clip that does not belong.")
            }
            if !separate.isEmpty {
                Section("Separate videos") {
                    ForEach(separate) { clip in
                        row(clip, number: nil, isPlaying: shown?.id == clip.id && previewed != nil) { previewed = clip }
                    }
                }
            }
        }
        .environment(\.editMode, .constant(.active))
    }

    private func row(_ clip: Memory, number: Int?, isPlaying: Bool, play: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Button(action: play) {
                HStack(spacing: 12) {
                    Group {
                        if let number { Text(number, format: .number) } else { Image(systemName: "film") }
                    }
                    .font(.headline)
                    .foregroundStyle(isPlaying ? .black : .primary)
                    .frame(width: 32, height: 32)
                    .background(isPlaying ? Color.brand : Color(.systemGray4), in: .circle)
                    Thumbnail(memory: clip)
                        .frame(width: 48, height: 64)
                        .clipShape(.rect(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(clip.date, format: .dateTime.hour().minute().second()).monospacedDigit()
                        if isPlaying { Label("Playing", systemImage: "speaker.wave.2.fill").font(.footnote.bold()).foregroundStyle(Color.brand) }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .accessibilityIdentifier("clip")
            Button(number == nil ? "Join with the others" : "Keep this one separate",
                   systemImage: number == nil ? "link" : "scissors") { number == nil ? join(clip) : cut(clip) }
                .labelStyle(.iconOnly)
                .font(.headline)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.borderless)
        .tint(.primary)
        .listRowBackground(isPlaying ? Color.brand.opacity(0.18) : nil)
    }

    private func cut(_ clip: Memory) {
        withAnimation {
            joined.removeAll { $0.id == clip.id }
            separate.append(clip)
        }
        reset()
    }

    private func join(_ clip: Memory) {
        withAnimation {
            separate.removeAll { $0.id == clip.id }
            joined.append(clip)
        }
        reset()
    }

    private func reset() {
        previewed = nil
        playing = nil
        jump = nil
    }

    private var buttons: some View {
        VStack(spacing: 12) {
            if joined.count > 1 {
                Button(separate.isEmpty ? "Join in this order" : "Join \(joined.count), keep \(separate.count) separate") {
                    finish(order: joined.map(\.id))
                }
                .buttonStyle(PrimaryButtonStyle())
            }
            if separate.isEmpty || joined.count < 2 {
                Button("Keep all as separate videos") { finish(order: nil) }.buttonStyle(SecondaryButtonStyle())
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
    }

    /// Those that are not in the order become separate videos.
    private func finish(order: [Memory.ID]?) {
        library.resolveClips(of: original, order: order)
        dismiss()
    }
}
