import Foundation
import Testing
@testable import dotsync

struct SyncManagerTests {

    // MARK: Upload / download basics

    @Test func uploadsWhenCloudMissing() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("zshrc"), "export A=1")
        let downloaded = await sb.manager(syncing: [f]).sync()
        #expect(sb.read(sb.cloudFile("zshrc")) == "export A=1")
        #expect(downloaded.isEmpty)
    }

    @Test func uploadsWhenCloudEmpty() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("zshrc"), "content")
        try sb.write(sb.cloudFile("zshrc"), "")
        await sb.manager(syncing: [f]).sync()
        #expect(sb.read(sb.cloudFile("zshrc")) == "content")
    }

    @Test func downloadsWhenLocalMissing() async throws {
        let sb = try Sandbox()
        try sb.write(sb.cloudFile("vimrc"), "set nu")
        let downloaded = await sb.manager(syncing: [sb.localFile("vimrc")]).sync()
        #expect(sb.read(sb.localFile("vimrc")) == "set nu")
        #expect(downloaded == ["vimrc"])
    }

    @Test func downloadsWhenLocalEmpty() async throws {
        let sb = try Sandbox()
        try sb.write(sb.localFile("vimrc"), "")
        try sb.write(sb.cloudFile("vimrc"), "set nu")
        await sb.manager(syncing: [sb.localFile("vimrc")]).sync()
        #expect(sb.read(sb.localFile("vimrc")) == "set nu")
    }

    @Test func neverOverwritesCloudWithEmptyLocal() async throws {
        let sb = try Sandbox()
        try sb.write(sb.localFile("f"), "", mtime: newer)
        try sb.write(sb.cloudFile("f"), "precious", mtime: old)
        await sb.manager(syncing: [sb.localFile("f")]).sync()
        #expect(sb.read(sb.cloudFile("f")) == "precious")
        // and the empty local gets the cloud content back
        #expect(sb.read(sb.localFile("f")) == "precious")
    }

    @Test func neverOverwritesLocalWithEmptyCloud() async throws {
        let sb = try Sandbox()
        try sb.write(sb.localFile("f"), "precious", mtime: old)
        try sb.write(sb.cloudFile("f"), "", mtime: newer)
        await sb.manager(syncing: [sb.localFile("f")]).sync()
        #expect(sb.read(sb.localFile("f")) == "precious")
        #expect(sb.read(sb.cloudFile("f")) == "precious")
    }

    @Test func bothMissingIsSkipped() async throws {
        let sb = try Sandbox()
        await sb.manager(syncing: [sb.localFile("ghost")]).sync()
        #expect(!sb.exists(sb.localFile("ghost")))
        #expect(!sb.exists(sb.cloudFile("ghost")))
    }

    @Test func bothEmptyIsSkipped() async throws {
        let sb = try Sandbox()
        try sb.write(sb.localFile("f"), "")
        try sb.write(sb.cloudFile("f"), "")
        await sb.manager(syncing: [sb.localFile("f")]).sync()
        #expect(sb.read(sb.localFile("f")) == "")
        #expect(sb.read(sb.cloudFile("f")) == "")
        #expect(!sb.exists(sb.cloudFile("f.backup")))
    }

    // MARK: Conflict resolution by mtime

    @Test func newerLocalUploadsAndBacksUpCloud() async throws {
        let sb = try Sandbox()
        try sb.write(sb.localFile("f"), "new", mtime: newer)
        try sb.write(sb.cloudFile("f"), "old", mtime: old)
        let downloaded = await sb.manager(syncing: [sb.localFile("f")]).sync()
        #expect(sb.read(sb.cloudFile("f")) == "new")
        #expect(sb.read(sb.cloudFile("f.backup")) == "old")
        #expect(sb.read(sb.localFile("f")) == "new")
        #expect(downloaded.isEmpty)
    }

    @Test func newerCloudDownloadsAndBacksUpLocal() async throws {
        let sb = try Sandbox()
        try sb.write(sb.localFile("f"), "old", mtime: old)
        try sb.write(sb.cloudFile("f"), "new", mtime: newer)
        let downloaded = await sb.manager(syncing: [sb.localFile("f")]).sync()
        #expect(sb.read(sb.localFile("f")) == "new")
        #expect(sb.read(sb.localFile("f.backup")) == "old")
        #expect(sb.read(sb.cloudFile("f")) == "new")
        #expect(downloaded == ["f"])
    }

    @Test func equalMtimeIsNoOp() async throws {
        let sb = try Sandbox()
        try sb.write(sb.localFile("f"), "local-version", mtime: old)
        try sb.write(sb.cloudFile("f"), "cloud-version", mtime: old)
        await sb.manager(syncing: [sb.localFile("f")]).sync()
        #expect(sb.read(sb.localFile("f")) == "local-version")
        #expect(sb.read(sb.cloudFile("f")) == "cloud-version")
        #expect(!sb.exists(sb.localFile("f.backup")))
        #expect(!sb.exists(sb.cloudFile("f.backup")))
    }

    @Test func copyPreservesMtimeSoSecondSyncIsNoOp() async throws {
        let sb = try Sandbox()
        try sb.write(sb.localFile("f"), "v1", mtime: old)
        let mgr = sb.manager(syncing: [sb.localFile("f")])
        await mgr.sync()
        #expect(sb.mtime(sb.cloudFile("f")) == sb.mtime(sb.localFile("f")))
        // Second sync must not ping-pong (no backups created, contents unchanged)
        await mgr.sync()
        #expect(!sb.exists(sb.cloudFile("f.backup")))
        #expect(!sb.exists(sb.localFile("f.backup")))
        #expect(sb.read(sb.cloudFile("f")) == "v1")
    }

    @Test func downloadPreservesMtime() async throws {
        let sb = try Sandbox()
        try sb.write(sb.cloudFile("f"), "v1", mtime: old)
        let mgr = sb.manager(syncing: [sb.localFile("f")])
        await mgr.sync()
        #expect(sb.mtime(sb.localFile("f")) == sb.mtime(sb.cloudFile("f")))
        await mgr.sync()
        #expect(!sb.exists(sb.localFile("f.backup")))
    }

    // MARK: Multiple files / paths

    @Test func syncsMultipleFilesIndependently() async throws {
        let sb = try Sandbox()
        let up = try sb.write(sb.localFile("up"), "U")
        let down = sb.localFile("down")
        try sb.write(sb.cloudFile("down"), "D")
        let skip = sb.localFile("skip")
        let downloaded = await sb.manager(syncing: [up, down, skip]).sync()
        #expect(sb.read(sb.cloudFile("up")) == "U")
        #expect(sb.read(down) == "D")
        #expect(!sb.exists(sb.cloudFile("skip")))
        #expect(downloaded == ["down"])
    }

    @Test func nonNormalizedAbsolutePathsResolve() async throws {
        // Paths go through NSString.expandingTildeInPath; we only use temp paths here
        // (a real "~" would resolve to the real home directory, which tests must not touch).
        let sb = try Sandbox()
        try sb.write(sb.localFile("sub/f"), "x")
        let odd = sb.local.path + "/sub/../sub//f"
        SyncConfig(filesToSync: [odd], syncIntervalMinutes: 5).save(to: sb.configURL)
        let mgr = SyncManager(cloudBaseURL: sb.cloud, configURL: sb.configURL,
                              localConfigURL: sb.localConfigURL, notificationsEnabled: false)
        await mgr.sync()
        #expect(sb.read(sb.cloudFile("f")) == "x")
    }

    @Test func managerCreatesMissingCloudDirectory() async throws {
        let sb = try Sandbox()
        let cloud = sb.root.appendingPathComponent("brand/new/cloud")
        _ = SyncManager(cloudBaseURL: cloud, configURL: sb.configURL,
                        localConfigURL: sb.localConfigURL, notificationsEnabled: false)
        #expect(sb.exists(cloud))
    }
}
