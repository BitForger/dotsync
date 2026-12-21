import Foundation
import Testing
@testable import dotsync

/// Each test asserts the CORRECT behavior and is wrapped in `withKnownIssue`, so it is
/// recorded as an expected failure today. When a bug is fixed, withKnownIssue will report
/// "expected issue not recorded" -> remove the wrapper.
@Suite(.tags(.knownBug))
struct KnownBugTests {

    @Test("B1: same basename in two folders must not collide in cloud")
    func b1_sameBasenameCollision() async throws {
        let sb = try Sandbox()
        let a = try sb.write(sb.local.appendingPathComponent("a/config"), "A", mtime: old)
        let b = try sb.write(sb.local.appendingPathComponent("b/config"), "B", mtime: newer)
        let mgr = sb.manager(syncing: [a, b])
        await withKnownIssue("B1: a/config and b/config share cloud/config") {
            await mgr.sync()
            let live = sb.cloudContents().filter { $0 != "config.json" && !$0.hasSuffix(".backup") }
            let contents = Set(live.compactMap { sb.read(sb.cloudFile($0)) })
            #expect(contents.isSuperset(of: ["A", "B"]))
        }
    }

    @Test("B1: a synced file named config.json must not clobber the app config")
    func b1_configJsonCollision() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("config.json"), "{\"user\":\"data\"}", mtime: newer)
        let mgr = sb.manager(syncing: [f])
        try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: sb.configURL.path)
        await withKnownIssue("B1: user config.json overwrites app config.json in cloud") {
            await mgr.sync()
            let data = try Data(contentsOf: sb.configURL)
            let cfg = try JSONDecoder().decode(SyncConfig.self, from: data)
            #expect(cfg.filesToSync == [f.path])
        }
    }

    @Test("B3: corrupt config.json must be left alone, not overwritten with defaults")
    func b3_corruptConfigOverwritten() throws {
        let sb = try Sandbox()
        try sb.write(sb.configURL, "{ this is not json")
        withKnownIssue("B3: load() writes defaults over an undecodable config") {
            _ = SyncConfig.load(configURL: sb.configURL, localConfigURL: sb.localConfigURL)
            #expect(sb.read(sb.configURL) == "{ this is not json")
        }
    }

    @Test("B5: a second overwrite must not lose the first backup")
    func b5_singleBackup() async throws {
        let sb = try Sandbox()
        let f = sb.localFile("f")
        try sb.write(f, "v2", mtime: Date(timeIntervalSince1970: 1_700_000_100))
        try sb.write(sb.cloudFile("f"), "v1", mtime: old)
        let mgr = sb.manager(syncing: [f])
        await mgr.sync()                               // cloud=v2, backup=v1
        try sb.write(f, "v3", mtime: newer)
        await mgr.sync()                               // cloud=v3, backup should not drop v1
        await withKnownIssue("B5: only one .backup kept; v1 lost") {
            let backups = sb.cloudContents().filter { $0.contains("backup") }
            let contents = Set(backups.compactMap { sb.read(sb.cloudFile($0)) })
            #expect(contents.isSuperset(of: ["v1", "v2"]))
        }
    }

    @Test("B6: symlinked local file uploads content, not the link")
    func b6_symlinkUpload() async throws {
        let sb = try Sandbox()
        let target = try sb.write(sb.root.appendingPathComponent("dotfiles/real"), "real content")
        let link = sb.localFile("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        let mgr = sb.manager(syncing: [link])
        await mgr.sync()
        withKnownIssue("B6: cloud receives a symlink instead of file content") {
            #expect(!sb.isSymlink(sb.cloudFile("link")))
            #expect(sb.read(sb.cloudFile("link")) == "real content")
        }
    }

    @Test("B6: download must not replace a local symlink with a regular file")
    func b6_symlinkDownload() async throws {
        let sb = try Sandbox()
        let target = try sb.write(sb.root.appendingPathComponent("dotfiles/real"), "old content", mtime: old)
        let link = sb.localFile("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        try sb.write(sb.cloudFile("link"), "cloud content", mtime: Date().addingTimeInterval(3600))
        let mgr = sb.manager(syncing: [link])
        await mgr.sync()
        withKnownIssue("B6: local symlink is moved to .backup and replaced by a regular file") {
            #expect(sb.isSymlink(link))
            #expect(sb.read(target) == "cloud content")
        }
    }

    @Test("B7: download must create a missing local parent directory")
    func b7_missingParentDir() async throws {
        let sb = try Sandbox()
        let f = sb.local.appendingPathComponent("no/such/dir/file")
        try sb.write(sb.cloudFile("file"), "cloud")
        let mgr = sb.manager(syncing: [f])
        await withKnownIssue("B7: copyItem fails when parent dir is missing") {
            await mgr.sync()
            #expect(sb.read(f) == "cloud")
        }
    }

    @Test("B2: an .name.icloud placeholder in cloud means the file exists remotely; don't upload over it")
    func b2_icloudPlaceholder() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("name"), "local content")
        try sb.write(sb.cloudFile(".name.icloud"), "placeholder-plist")
        let mgr = sb.manager(syncing: [f])
        await withKnownIssue("B2: local file uploaded even though cloud copy is an undownloaded placeholder") {
            await mgr.sync()
            #expect(!sb.exists(sb.cloudFile("name")))
        }
    }

    // B13 (duplicate entries / whitespace accepted) lives in SettingsView.addFile(), a SwiftUI
    // view method with no UI-free entry point, so it is intentionally not tested here.
}
