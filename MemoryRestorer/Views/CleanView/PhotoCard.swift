import AVFoundation
import Photos
import SwiftUI

/// Something from Photos, as large as fits. Videos play while the card is active. Tap to pause, and hold on the right for double speed.
struct PhotoCard: View {
    let item: PhotoItem
    let isActive: Bool

    @State private var player: AVQueuePlayer?
    @State private var isPlaying = false
    @State private var isUnreadable = false

    var body: some View {
        ZStack {
            PhotoPicture(asset: item.asset, maxPixels: 1600, contentMode: .fit)
            if let player { PlayerLayer(player: player) }
            if isUnreadable {
                ContentUnavailableView("The video could not be opened", systemImage: "video.slash")
            } else if item.kind == .video, isActive, player == nil {
                ProgressView().controlSize(.large)
            } else if item.kind == .video, !isPlaying {
                Image(systemName: "play.fill").font(.system(size: 34)).foregroundStyle(.white).shadow(radius: 4)
            }
        }
        .contentShape(.rect)
        .onTapGesture {
            guard let player else { return }
            isPlaying ? player.pause() : player.play()
            isPlaying.toggle()
        }
        .fastForwards(player)
        .overlay(alignment: .bottomTrailing) { SoundButton(player: player, isFullScreen: false).padding(12) }
        .task(id: isActive) { if isActive, item.kind == .video { await play() } }
    }

    private func play() async {
        defer {
            player?.pause()
            player = nil
            isPlaying = false
        }
        guard let video = await Self.video(of: item.asset) else { return isUnreadable = !Task.isCancelled }
        guard !Task.isCancelled else { return }
        let player = AVQueuePlayer()
        // The sound button turns it on, so that nothing is heard by surprise.
        player.isMuted = true
        let looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(asset: video))
        self.player = player
        player.play()
        isPlaying = true
        while !Task.isCancelled { try? await Task.sleep(for: .seconds(60)) }
        looper.disableLooping()
    }

    private nonisolated static func video(of asset: PHAsset) async -> AVAsset? {
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .automatic
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { video, _, _ in
                // Photos hands the video over and does not touch it again.
                nonisolated(unsafe) let video = video
                continuation.resume(returning: video)
            }
        }
    }
}

struct PhotoThumbnail: View {
    let item: PhotoItem

    var body: some View {
        Color(.secondarySystemBackground)
            .overlay { PhotoPicture(asset: item.asset, maxPixels: 480, contentMode: .fill) }
            .clipped()
            .overlay(alignment: .bottomLeading) {
                if item.kind == .video { VideoMark() }
            }
            .contentShape(.rect)
    }
}

/// Starts with the small version on the phone, and gets sharp once iCloud has delivered the photo.
struct PhotoPicture: View {
    let asset: PHAsset
    let maxPixels: Double
    let contentMode: ContentMode

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image { Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode) }
        }
        .task(id: asset.localIdentifier) {
            for await image in Self.versions(of: asset, maxPixels: maxPixels) { self.image = image }
        }
    }

    /// Only the sharp version, since the first one from iCloud can look blurry.
    nonisolated static func small(_ asset: PHAsset, maxPixels: Double) async -> UIImage? {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestImage(
                for: asset, targetSize: CGSize(width: maxPixels, height: maxPixels), contentMode: .aspectFit, options: options
            ) { image, _ in continuation.resume(returning: image) }
        }
    }

    private nonisolated static func versions(of asset: PHAsset, maxPixels: Double) -> AsyncStream<UIImage> {
        AsyncStream { continuation in
            let options = PHImageRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .opportunistic
            options.resizeMode = .fast
            let request = PHImageManager.default().requestImage(
                for: asset, targetSize: CGSize(width: maxPixels, height: maxPixels), contentMode: .aspectFit, options: options
            ) { image, info in
                if let image { continuation.yield(image) }
                if info?[PHImageResultIsDegradedKey] as? Bool != true { continuation.finish() }
            }
            continuation.onTermination = { _ in PHImageManager.default().cancelImageRequest(request) }
        }
    }
}
