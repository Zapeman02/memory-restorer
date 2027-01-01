import AVFoundation
import SnapCore
import SwiftUI

/// Starts playing from the beginning of a clip.
struct ClipJump: Equatable {
    let id = UUID()
    let clip: Int
}

/// Plays a video with its text while it is active, and shows a still picture otherwise. Tap to pause, and hold on the right for double speed.
struct VideoPlayerView: View {
    let memory: Memory
    let isActive: Bool
    var showsOverlay = true
    var maxPixels = 2600
    var isFullScreen = true
    var jump: ClipJump?
    /// Called when another clip in the video starts playing.
    var onClip: ((Int) -> Void)?

    @Environment(Library.self) private var library
    @State private var player: AVPlayer?
    @State private var composition: AVVideoComposition?
    @State private var clipEnds: [Double] = []
    @State private var duration = 0.0
    @State private var time = 0.0
    @State private var isPlaying = false
    @State private var isSeeking = false
    @State private var isUnreadable = false

    var body: some View {
        ZStack {
            StillPicture(memory: memory, showsOverlay: showsOverlay, maxPixels: maxPixels)
            if let player { PlayerLayer(player: player) }
            if isUnreadable {
                ContentUnavailableView("The video could not be opened", systemImage: "video.slash")
            } else if !isPlaying {
                Image(systemName: "play.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(.white)
                    .frame(width: 80, height: 80)
                    .background(.ultraThinMaterial, in: .circle)
                    .environment(\.colorScheme, .dark)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(.rect)
        .onTapGesture {
            guard let player else { return }
            isPlaying ? player.pause() : player.play()
            isPlaying.toggle()
        }
        .fastForwards(player, labelAt: isFullScreen ? 150 : 16)
        .overlay(alignment: .bottom) {
            if isFullScreen, duration > 0 {
                Slider(value: Binding { time } set: { seek(to: $0) }, in: 0...duration) { isSeeking = $0 }
                    .tint(.white)
                    .overlay(alignment: .topTrailing) {
                        if isSeeking {
                            Text(verbatim: "\(clock(time)) / \(clock(duration))")
                                .font(.subheadline.bold())
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(.black.opacity(0.55), in: .capsule)
                                .offset(y: -36)
                                .transition(.opacity)
                        }
                    }
                    .animation(.easeOut(duration: 0.15), value: isSeeking)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 130)
                    .accessibilityLabel("Position in the video")
            }
        }
        .overlay(alignment: .bottomTrailing) {
            SoundButton(player: player, isFullScreen: isFullScreen)
                .padding(.trailing, isFullScreen ? 20 : 14)
                .padding(.bottom, isFullScreen ? 175 : 12)
        }
        .onChange(of: showsOverlay) { player?.currentItem?.videoComposition = showsOverlay ? composition : nil }
        .onChange(of: jump) { follow(jump) }
        .task(id: isActive) { if isActive { await play() } }
    }

    private func play() async {
        defer {
            player?.pause()
            player = nil
            isPlaying = false
            duration = 0
        }
        do {
            guard let export = library.export else { return }
            // The files are removed when the closure ends, which is when the view closes or another video is shown.
            try await export.withFiles(of: memory) { files in
                let video = try await export.prepareVideo(memory, files: files)
                let length = try await video.asset.load(.duration).seconds
                try Task.checkCancellation()
                let item = AVPlayerItem(asset: video.asset)
                composition = video.videoComposition
                item.videoComposition = showsOverlay ? composition : nil
                let player = AVPlayer(playerItem: item)
                // The sound button turns it on, so that nothing is heard by surprise.
                player.isMuted = true
                player.actionAtItemEnd = .none
                self.player = player
                duration = length
                clipEnds = video.clipEnds
                follow(jump)
                var clip: Int?
                player.play()
                isPlaying = true
                while !Task.isCancelled {
                    try await Task.sleep(for: .milliseconds(100))
                    guard !isSeeking else { continue }
                    time = min(player.currentTime().seconds, length)
                    let current = clipEnds.firstIndex { time < $0 } ?? 0
                    if current != clip {
                        clip = current
                        onClip?(current)
                    }
                    if time >= length - 0.05 { await player.seek(to: .zero) }
                }
            }
        } catch {
            isUnreadable = !Task.isCancelled
        }
    }

    private func clock(_ seconds: Double) -> String {
        Duration.seconds(seconds.rounded(.down)).formatted(.time(pattern: .minuteSecond))
    }

    private func follow(_ jump: ClipJump?) {
        guard let jump, clipEnds.indices.contains(jump.clip) else { return }
        seek(to: jump.clip == 0 ? 0 : clipEnds[jump.clip - 1])
        player?.play()
        isPlaying = player != nil
    }

    private func seek(to seconds: Double) {
        time = seconds
        player?.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }
}

struct PlayerLayer: UIViewRepresentable {
    let player: AVPlayer

    final class LayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer? { layer as? AVPlayerLayer }
    }

    func makeUIView(context: Context) -> LayerView { LayerView() }

    func updateUIView(_ view: LayerView, context: Context) {
        view.playerLayer?.player = player
    }
}
