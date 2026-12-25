import AppKit
import XCTest
@testable import RemindersMenuBar

@MainActor
final class SoundPlayerTests: XCTestCase {
    private func makeDefaults() throws -> UserDefaults {
        let name = "SoundPlayerTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }
        return try XCTUnwrap(UserDefaults(suiteName: name))
    }

    func testEverySoundExists() {
        for sound in AppSound.allCases {
            XCTAssertNotNil(NSSound(named: sound.rawValue), sound.rawValue)
        }
    }

    func testVolumeStartsFullAndFollowsTheSetting() throws {
        let defaults = try makeDefaults()
        let player = SoundPlayer(defaults: defaults)
        XCTAssertEqual(player.gain, 1)
        defaults.set(0.5, forKey: SoundPlayer.volumeKey)
        XCTAssertEqual(player.gain, 0.25)
        defaults.set(0.0, forKey: SoundPlayer.volumeKey)
        XCTAssertEqual(player.gain, 0)
    }

    func testSoundsThatWereSwitchedOffStaySilent() throws {
        let defaults = try makeDefaults()
        defaults.set(false, forKey: "sounds.checkOff")
        XCTAssertEqual(SoundPlayer(defaults: defaults).volume, 0)

        defaults.set(0.7, forKey: SoundPlayer.volumeKey)
        XCTAssertEqual(SoundPlayer(defaults: defaults).volume, 0.7)
    }
}
