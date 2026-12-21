import Foundation
import Testing
@testable import dotsync

struct FirstRunTests {

    @Test func newMacWithoutSettingsWritesNothing() async throws {
        let sb = try Sandbox()
        try FileManager.default.removeItem(at: sb.cloud)
        let file = try sb.write(sb.localFile(".zshrc"), "stock")

        let result = await sb.bareManager().sync()

        #expect(result.needsSetup)
        #expect(!result.isSuccess)
        #expect(result.uploaded.isEmpty)
        #expect(!sb.exists(sb.cloud))
        #expect(!sb.exists(sb.stateURL))
        #expect(sb.read(file) == "stock")
    }

    @Test func settingUpAsFirstMacUploads() async throws {
        let sb = try Sandbox()
        try sb.write(sb.localFile(".zshrc"), "mine")
        let manager = sb.bareManager()
        #expect(await manager.sync().needsSetup)

        #expect(await manager.setUpAsFirstMac())
        let result = await manager.sync()

        #expect(!result.needsSetup)
        #expect(result.uploaded == ["~/.zshrc"])
        #expect(sb.read(sb.cloudFile(".zshrc")) == "mine")
    }

    @Test func waitingMacFollowsSettingsWhenTheyArrive() async throws {
        let sb = try Sandbox()
        let file = try sb.write(sb.localFile(".zshrc"), "stock")
        let manager = sb.bareManager()
        #expect(await manager.sync().needsSetup)

        SyncConfig(filesToSync: ["~/.zshrc"], syncIntervalMinutes: 5).save(to: sb.configURL)
        try sb.write(sb.cloudFile(".zshrc"), "real")
        let result = await manager.sync()

        #expect(result.conflicts == ["~/.zshrc"])
        #expect(sb.read(file) == "stock")
        #expect(sb.read(sb.cloudFile(".zshrc")) == "real")
    }

    @Test func firstMacSetupKeepsSettingsThatArrivedMeanwhile() async throws {
        let sb = try Sandbox()
        SyncConfig(filesToSync: ["/theirs"], syncIntervalMinutes: 9).save(to: sb.configURL)

        #expect(await sb.bareManager().setUpAsFirstMac())

        let config = SyncConfig.load(configURL: sb.configURL, localConfigURL: sb.localConfigURL)
        #expect(config.filesToSync == ["/theirs"])
    }

    @Test func syncedMacRecreatesRemovedSettings() async throws {
        let sb = try Sandbox()
        let manager = sb.manager(syncingPaths: ["~/.zshrc"])
        await manager.sync()
        try FileManager.default.removeItem(at: sb.configURL)

        let result = await manager.sync()

        #expect(!result.needsSetup)
        #expect(sb.exists(sb.configURL))
    }

    @Test func testModeRefusesFilesOutsideItsHome() async throws {
        let sb = try Sandbox()
        let outside = try sb.write(sb.root.appendingPathComponent("outside"), "real")
        try sb.symlink(sb.localFile("link"), to: outside)
        SyncConfig(filesToSync: [outside.path, "~/link"], syncIntervalMinutes: 5).save(to: sb.configURL)
        let manager = SyncManager(cloudBaseURL: sb.cloud, configURL: sb.configURL,
                                  localConfigURL: sb.localConfigURL, notificationsEnabled: false,
                                  homeURL: sb.local, stateURL: sb.stateURL, backupsURL: sb.backupsURL,
                                  confinedToHome: true)

        let result = await manager.sync()

        #expect(result.failed.map(\.path) == [outside.path, "~/link"])
        #expect(result.uploaded.isEmpty)
    }

    @Test func testModeMovesEveryLocationUnderItsRoot() {
        let locations = Locations(environment: ["DOTSYNC_TEST_ROOT": "/t", "DOTSYNC_TEST_MAC": "mac-b"],
                                  realHome: URL(fileURLWithPath: "/Users/real"))
        #expect(locations.isTestMode)
        #expect(locations.home.path == "/t/mac-b")
        #expect(locations.cloud.path == "/t/icloud/DotSync")
        #expect(locations.support.path == "/t/mac-b/Library/Application Support/DotSync")
    }

    @Test func realLocationsWithoutTestMode() {
        let locations = Locations(environment: [:], realHome: URL(fileURLWithPath: "/Users/real"))
        #expect(!locations.isTestMode)
        #expect(locations.home.path == "/Users/real")
        #expect(locations.cloud.path == "/Users/real/Library/Mobile Documents/com~apple~CloudDocs/DotSync")
    }
}
