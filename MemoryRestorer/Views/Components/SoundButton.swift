import AVFoundation
import SwiftUI

/// Shows whether the sound is on. Nothing is shown for a video without sound.
struct SoundButton: View {
    let player: AVPlayer?
    let isFullScreen: Bool
    @Environment(\.scenePhase) private var scenePhase
    @State private var hasSound = false
    private let sound = Sound.shared

    private var isOn: Bool { sound.isOn(inFullScreen: isFullScreen) }

    var body: some View {
        ZStack {
            if player != nil, hasSound {
                Button(isOn ? "Turn the sound off" : "Turn the sound on",
                       systemImage: isOn ? "speaker.wave.2.fill" : "speaker.slash.fill") { sound.toggle(inFullScreen: isFullScreen) }
                    .labelStyle(.iconOnly)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.black.opacity(0.55), in: .circle)
            }
        }
        .onChange(of: isOn) { apply() }
        .onChange(of: scenePhase) {
            guard player != nil else { return }
            if scenePhase == .background { sound.leaveApp() }
            if scenePhase == .active { Task { await sound.update() } }
        }
        .task(id: player.map(ObjectIdentifier.init)) {
            hasSound = false
            guard let player else { return }
            // Checked before anything is heard.
            await sound.update()
            guard !Task.isCancelled else { return }
            apply()
            guard let asset = player.currentItem?.asset else { return }
            hasSound = (try? await asset.loadTracks(withMediaType: .audio).isEmpty == false) ?? false
        }
    }

    /// When it is on it is heard also when the phone is on silent, so that the icon is always right.
    private func apply() {
        guard let player else { return }
        try? AVAudioSession.sharedInstance().setCategory(isOn ? .playback : .ambient)
        player.isMuted = !isOn
    }
}
