import Foundation
@testable import MemoryRestorer
import Testing

@MainActor
struct SoundTests {
    private final class Phone { var isSilent = false }

    private let phone = Phone()
    private let defaults: UserDefaults

    init() throws {
        let name = "SoundTests-\(UUID().uuidString)"
        defaults = try #require(UserDefaults(suiteName: name))
    }

    private func sound() -> Sound {
        let phone = phone
        return Sound(defaults: defaults) { phone.isSilent }
    }

    @Test func startsWithoutSoundOnSilentWhateverWasChosenBefore() async {
        let sound = sound()
        if !sound.isOn(inFullScreen: false) { sound.toggle(inFullScreen: false) }
        #expect(sound.isOn(inFullScreen: true) && sound.isOn(inFullScreen: false))
        phone.isSilent = true
        await sound.update()
        #expect(!sound.isOn(inFullScreen: true) && !sound.isOn(inFullScreen: false))
    }

    @Test func staysOnForTheNextVideoOnSilentUntilTheAppIsLeft() async {
        phone.isSilent = true
        let sound = sound()
        await sound.update()
        sound.toggle(inFullScreen: false)
        await sound.update()
        #expect(sound.isOn(inFullScreen: false))
        sound.leaveApp()
        #expect(!sound.isOn(inFullScreen: false))
    }

    @Test func remembersOnlyWhatWasChosenWithoutSilent() async {
        let first = sound()
        first.toggle(inFullScreen: true)
        #expect(!sound().isOn(inFullScreen: true))
        phone.isSilent = true
        await first.update()
        first.toggle(inFullScreen: true)
        #expect(first.isOn(inFullScreen: true))
        #expect(!sound().isOn(inFullScreen: true))
    }
}
