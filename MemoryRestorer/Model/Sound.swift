import AudioToolbox
import Foundation
import Observation

/// Whether videos are heard. They start without sound while the phone is on silent, and otherwise as the user last chose.
@MainActor @Observable
final class Sound {
    static let shared = Sound()

    private(set) var isSilent = false
    private var isOnDespiteSilent = false
    private var isOnInFullScreen: Bool
    private var isOnOnCards: Bool
    private let defaults: UserDefaults
    private let readsSilent: () async -> Bool

    init(defaults: UserDefaults = .standard, readsSilent: @escaping () async -> Bool = SilentMode.isOn) {
        self.defaults = defaults
        self.readsSilent = readsSilent
        isOnInFullScreen = defaults.object(forKey: "soundInFullScreen") as? Bool ?? true
        isOnOnCards = defaults.bool(forKey: "soundOnCards")
    }

    func isOn(inFullScreen: Bool) -> Bool {
        if isSilent { return isOnDespiteSilent }
        return inFullScreen ? isOnInFullScreen : isOnOnCards
    }

    /// A choice made on silent is not remembered as the normal one.
    func toggle(inFullScreen: Bool) {
        let isOn = !isOn(inFullScreen: inFullScreen)
        if isSilent {
            isOnDespiteSilent = isOn
        } else if inFullScreen {
            isOnInFullScreen = isOn
            defaults.set(isOn, forKey: "soundInFullScreen")
        } else {
            isOnOnCards = isOn
            defaults.set(isOn, forKey: "soundOnCards")
        }
    }

    func update() async {
        let isSilent = await readsSilent()
        if !isSilent { isOnDespiteSilent = false }
        self.isSilent = isSilent
    }

    /// The next video starts without sound again if the phone is on silent.
    func leaveApp() { isOnDespiteSilent = false }
}

/// iOS does not tell, but it skips a system sound at once when the phone is on silent.
private enum SilentMode {
    private nonisolated static let sound: SystemSoundID? = {
        guard let url = Bundle.main.url(forResource: "silence", withExtension: "wav") else { return nil }
        var id: SystemSoundID = 0
        return AudioServicesCreateSystemSoundID(url as CFURL, &id) == noErr ? id : nil
    }()

    nonisolated static func isOn() async -> Bool {
        guard let sound else { return false }
        let start = ContinuousClock.now
        await withCheckedContinuation { continuation in
            AudioServicesPlaySystemSoundWithCompletion(sound) { continuation.resume() }
        }
        // The sound is half a second long.
        return ContinuousClock.now - start < .milliseconds(200)
    }
}
