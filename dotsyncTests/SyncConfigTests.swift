import Foundation
import Testing
@testable import dotsync

struct SyncConfigTests {

    private func load(_ sb: Sandbox) -> SyncConfig {
        SyncConfig.load(configURL: sb.configURL, localConfigURL: sb.localConfigURL)
    }

    private func decode(_ url: URL) throws -> SyncConfig {
        try JSONDecoder().decode(SyncConfig.self, from: Data(contentsOf: url))
    }

    @Test func roundTrip() throws {
        let sb = try Sandbox()
        let cfg = SyncConfig(filesToSync: ["/a/b", "/c/d"], syncIntervalMinutes: 17)
        #expect(cfg.save(to: sb.configURL))
        let loaded = load(sb)
        #expect(loaded.filesToSync == ["/a/b", "/c/d"])
        #expect(loaded.syncIntervalMinutes == 17)
    }

    @Test func readingAnAbsentConfigWritesNothing() throws {
        let sb = try Sandbox()
        let read = SyncConfig.read(configURL: sb.configURL, localConfigURL: sb.localConfigURL)
        #expect(read.status == .absent)
        #expect(read.config.filesToSync == SyncConfig.defaultFiles)
        #expect(read.config.syncIntervalMinutes == 5)
        #expect(!sb.exists(sb.configURL))
    }

    @Test func migratesLegacyLocalConfigToCloud() throws {
        let sb = try Sandbox()
        SyncConfig(filesToSync: ["/legacy"], syncIntervalMinutes: 9).save(to: sb.localConfigURL)
        #expect(!sb.exists(sb.configURL))
        #expect(load(sb).filesToSync == ["/legacy"])
        let migrated = try decode(sb.configURL)
        #expect(migrated.filesToSync == ["/legacy"])
        #expect(migrated.syncIntervalMinutes == 9)
    }

    @Test func migratesFlatCloudConfigByCopying() throws {
        let sb = try Sandbox()
        SyncConfig(filesToSync: ["/flat"], syncIntervalMinutes: 3).save(to: sb.legacyFile("config.json"))
        SyncConfig(filesToSync: ["/legacy-local"], syncIntervalMinutes: 9).save(to: sb.localConfigURL)
        #expect(load(sb).filesToSync == ["/flat"])
        #expect(try decode(sb.configURL).filesToSync == ["/flat"])
        #expect(try decode(sb.legacyFile("config.json")).filesToSync == ["/flat"])
    }

    @Test func cloudConfigWinsOverLegacy() throws {
        let sb = try Sandbox()
        SyncConfig(filesToSync: ["/flat"], syncIntervalMinutes: 9).save(to: sb.legacyFile("config.json"))
        SyncConfig(filesToSync: ["/local"], syncIntervalMinutes: 9).save(to: sb.localConfigURL)
        SyncConfig(filesToSync: ["/cloud"], syncIntervalMinutes: 1).save(to: sb.configURL)
        #expect(load(sb).filesToSync == ["/cloud"])
    }

    @Test func saveRefusesToOverwriteUndecodableConfig() throws {
        let sb = try Sandbox()
        try sb.write(sb.configURL, "{ partial")
        #expect(!SyncConfig(filesToSync: ["/a"], syncIntervalMinutes: 1).save(to: sb.configURL))
        #expect(sb.read(sb.configURL) == "{ partial")
    }

    @Test(arguments: [".dotsync/.config.json.icloud", ".config.json.icloud"])
    func undownloadedConfigIsNeitherReplacedNorShadowed(placeholder: String) throws {
        let sb = try Sandbox()
        try sb.write(sb.cloud.appendingPathComponent(placeholder), "placeholder")
        #expect(load(sb).filesToSync == SyncConfig.defaultFiles)
        #expect(!sb.exists(sb.configURL))
        #expect(!SyncConfig(filesToSync: ["/a"], syncIntervalMinutes: 1).save(to: sb.configURL))
        #expect(!sb.exists(sb.configURL))
    }

    @Test func loadCreatesNoDirectories() throws {
        let sb = try Sandbox()
        let url = sb.root.appendingPathComponent("docs/DotSync/.dotsync/config.json")
        let loaded = SyncConfig.load(configURL: url, localConfigURL: sb.localConfigURL)
        #expect(loaded.filesToSync == SyncConfig.defaultFiles)
        #expect(!sb.exists(sb.root.appendingPathComponent("docs")))
    }

    @Test func saveDoesNotCreateCloudDocs() throws {
        let sb = try Sandbox()
        let url = sb.root.appendingPathComponent("CloudDocs/DotSync/.dotsync/config.json")
        #expect(!SyncConfig(filesToSync: ["/a"], syncIntervalMinutes: 1).save(to: url))
        #expect(!sb.exists(sb.root.appendingPathComponent("CloudDocs")))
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
