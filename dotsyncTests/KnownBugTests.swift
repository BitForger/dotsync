import Foundation
import Testing
@testable import dotsync

/// Regression tests for bugs listed in docs/BUGS.md.
@Suite(.tags(.knownBug))
struct KnownBugTests {

    @Test("B1: same basename in two folders must not collide in cloud")
    func b1_sameBasenameCollision() async throws {
        let sb = try Sandbox()
        let a = try sb.write(sb.localFile("a/config"), "A")
        let b = try sb.write(sb.localFile("b/config"), "B")
        await sb.manager(syncing: [a, b]).sync()
        #expect(sb.read(sb.cloudFile("a/config")) == "A")
        #expect(sb.read(sb.cloudFile("b/config")) == "B")
    }

    @Test("B1: a synced file named config.json must not clobber the app config")
    func b1_configJsonCollision() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("config.json"), "{\"user\":\"data\"}")
        await sb.manager(syncing: [f]).sync()
        let data = try Data(contentsOf: sb.configURL)
        let cfg = try JSONDecoder().decode(SyncConfig.self, from: data)
        #expect(cfg.filesToSync == [f.path])
        #expect(sb.read(sb.cloudFile("config.json")) == "{\"user\":\"data\"}")
    }

    @Test("B3: corrupt config.json must be left alone, not overwritten with defaults")
    func b3_corruptConfigOverwritten() throws {
        let sb = try Sandbox()
        try sb.write(sb.configURL, "{ this is not json")
        let loaded = SyncConfig.load(configURL: sb.configURL, localConfigURL: sb.localConfigURL)
        #expect(loaded.filesToSync == SyncConfig.defaultFiles)
        #expect(sb.read(sb.configURL) == "{ this is not json")
    }

    @Test("B5: a second overwrite must not lose the first backup")
    func b5_singleBackup() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("f"), "v1")
        let mgr = sb.manager(syncing: [f])
        await mgr.sync()
        try sb.write(f, "v2")
        await mgr.sync()
        try sb.write(f, "v3")
        await mgr.sync()
        #expect(sb.read(sb.cloudFile("f")) == "v3")
        #expect(sb.backups("f") == ["v1", "v2"])
    }

    @Test("B5: a fresh file on a new Mac must not overwrite the cloud copy")
    func b5_newerFileOnFirstSync() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("f"), "stock", mtime: newer)
        try sb.write(sb.cloudFile("f"), "mine", mtime: old)
        let result = await sb.manager(syncing: [f]).sync()
        #expect(result.conflicts == [f.path])
        #expect(sb.read(f) == "stock")
        #expect(sb.read(sb.cloudFile("f")) == "mine")
    }

    @Test("B6: symlinked local file uploads content, not the link")
    func b6_symlinkUpload() async throws {
        let sb = try Sandbox()
        let target = try sb.write(sb.root.appendingPathComponent("dotfiles/real"), "real content")
        let link = sb.localFile("link")
        try sb.symlink(link, to: target)
        await sb.manager(syncing: [link]).sync()
        #expect(!sb.isSymlink(sb.cloudFile("link")))
        #expect(sb.read(sb.cloudFile("link")) == "real content")
    }

    @Test("B6: download must not replace a local symlink with a regular file")
    func b6_symlinkDownload() async throws {
        let sb = try Sandbox()
        let target = try sb.write(sb.root.appendingPathComponent("dotfiles/real"), "old content")
        let link = sb.localFile("link")
        try sb.symlink(link, to: target)
        let mgr = sb.manager(syncing: [link])
        await mgr.sync()
        try sb.write(sb.cloudFile("link"), "cloud content")
        await mgr.sync()
        #expect(sb.isSymlink(link))
        #expect(sb.read(target) == "cloud content")
    }

    @Test("B7: download must create a missing local parent directory")
    func b7_missingParentDir() async throws {
        let sb = try Sandbox()
        let f = sb.localFile("no/such/dir/file")
        try sb.write(sb.cloudFile("no/such/dir/file"), "cloud")
        await sb.manager(syncing: [f]).sync()
        #expect(sb.read(f) == "cloud")
    }

    @Test("B2: an .name.icloud placeholder in cloud means the file exists remotely; don't upload over it")
    func b2_icloudPlaceholder() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("name"), "local content")
        try sb.write(sb.cloudFile(".name.icloud"), "placeholder-plist")
        let result = await sb.manager(syncing: [f]).sync()
        #expect(result.pending == [f.path])
        #expect(!sb.exists(sb.cloudFile("name")))
    }

    // B13 (duplicate entries / whitespace accepted) lives in SettingsView.addFile(), a SwiftUI
    // view method with no UI-free entry point, so it is intentionally not tested here.
}
