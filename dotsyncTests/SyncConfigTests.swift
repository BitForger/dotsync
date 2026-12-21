import Foundation
import Testing
@testable import dotsync

struct SyncConfigTests {

    @Test func roundTrip() throws {
        let sb = try Sandbox()
        let cfg = SyncConfig(filesToSync: ["/a/b", "/c/d"], syncIntervalMinutes: 17)
        cfg.save(to: sb.configURL)
        let loaded = SyncConfig.load(configURL: sb.configURL, localConfigURL: sb.localConfigURL)
        #expect(loaded.filesToSync == ["/a/b", "/c/d"])
        #expect(loaded.syncIntervalMinutes == 17)
    }

    @Test func writesDefaultConfigWhenAbsent() throws {
        let sb = try Sandbox()
        #expect(!sb.exists(sb.configURL))
        let loaded = SyncConfig.load(configURL: sb.configURL, localConfigURL: sb.localConfigURL)
        #expect(loaded.filesToSync == SyncConfig.defaultFiles)
        #expect(loaded.syncIntervalMinutes == 5)
        #expect(sb.exists(sb.configURL))
        let reread = try JSONDecoder().decode(SyncConfig.self, from: Data(contentsOf: sb.configURL))
        #expect(reread.filesToSync == SyncConfig.defaultFiles)
    }

    @Test func migratesLegacyLocalConfigToCloud() throws {
        let sb = try Sandbox()
        SyncConfig(filesToSync: ["/legacy"], syncIntervalMinutes: 9).save(to: sb.localConfigURL)
        #expect(!sb.exists(sb.configURL))
        let loaded = SyncConfig.load(configURL: sb.configURL, localConfigURL: sb.localConfigURL)
        #expect(loaded.filesToSync == ["/legacy"])
        let migrated = try JSONDecoder().decode(SyncConfig.self, from: Data(contentsOf: sb.configURL))
        #expect(migrated.filesToSync == ["/legacy"])
        #expect(migrated.syncIntervalMinutes == 9)
    }

    @Test func cloudConfigWinsOverLegacy() throws {
        let sb = try Sandbox()
        SyncConfig(filesToSync: ["/legacy"], syncIntervalMinutes: 9).save(to: sb.localConfigURL)
        SyncConfig(filesToSync: ["/cloud"], syncIntervalMinutes: 1).save(to: sb.configURL)
        let loaded = SyncConfig.load(configURL: sb.configURL, localConfigURL: sb.localConfigURL)
        #expect(loaded.filesToSync == ["/cloud"])
    }

    @MainActor
    @Test func clamped() {
        #expect(5.clamped(to: 1...10) == 5)
        #expect(0.clamped(to: 1...10) == 1)
        #expect(99.clamped(to: 1...10) == 10)
        #expect(CGFloat(500).clamped(to: 80...200) == 200)
        #expect(CGFloat(10).clamped(to: 80...200) == 80)
        #expect(1.clamped(to: 1...1) == 1)
    }
}
