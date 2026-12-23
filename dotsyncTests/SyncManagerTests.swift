import Foundation
import Testing
@testable import dotsync

struct SyncManagerTests {

    // MARK: Upload / download basics

    @Test func uploadsWhenCloudMissing() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("zshrc"), "export A=1")
        let result = await sb.manager(syncing: [f]).sync()
        #expect(sb.read(sb.cloudFile("zshrc")) == "export A=1")
        #expect(result.uploaded == [f.path])
        #expect(result.downloaded.isEmpty)
        #expect(result.isSuccess)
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
        let result = await sb.manager(syncingPaths: ["~/vimrc"]).sync()
        #expect(sb.read(sb.localFile("vimrc")) == "set nu")
        #expect(result.downloaded == ["~/vimrc"])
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
        let result = await sb.manager(syncing: [sb.localFile("ghost")]).sync()
        #expect(result.skipped == [sb.localFile("ghost").path])
        #expect(!sb.exists(sb.localFile("ghost")))
        #expect(!sb.exists(sb.cloudFile("ghost")))
    }

    @Test func bothEmptyIsSkipped() async throws {
        let sb = try Sandbox()
        try sb.write(sb.localFile("f"), "")
        try sb.write(sb.cloudFile("f"), "")
        let result = await sb.manager(syncing: [sb.localFile("f")]).sync()
        #expect(result.skipped.count == 1)
        #expect(sb.read(sb.localFile("f")) == "")
        #expect(sb.read(sb.cloudFile("f")) == "")
    }

    // MARK: Change detection by content

    @Test func localChangeUploadsAndBacksUpCloud() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("f"), "old")
        let mgr = sb.manager(syncing: [f])
        await mgr.sync()
        // An older mtime must not matter.
        try sb.write(f, "new", mtime: old)
        let result = await mgr.sync()
        #expect(result.uploaded == [f.path])
        #expect(sb.read(sb.cloudFile("f")) == "new")
        #expect(sb.backups("f") == ["old"])
    }

    @Test func cloudChangeDownloadsAndBacksUpLocal() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("f"), "old")
        let mgr = sb.manager(syncing: [f])
        await mgr.sync()
        try sb.write(sb.cloudFile("f"), "new", mtime: old)
        let result = await mgr.sync()
        #expect(result.downloaded == [f.path])
        #expect(sb.read(f) == "new")
        #expect(sb.backups("f") == ["old"])
    }

    @Test func bothChangedIsConflictAndTouchesNeither() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("f"), "base")
        let mgr = sb.manager(syncing: [f])
        await mgr.sync()
        try sb.write(f, "mine")
        try sb.write(sb.cloudFile("f"), "theirs")
        for _ in 0..<2 {
            let result = await mgr.sync()
            #expect(result.conflicts == [f.path])
            #expect(!result.isSuccess)
            #expect(sb.read(f) == "mine")
            #expect(sb.read(sb.cloudFile("f")) == "theirs")
        }
        #expect(sb.backups("f").isEmpty)
    }

    @Test func differingWithNoRecordedStateIsConflict() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("f"), "local-version", mtime: old)
        try sb.write(sb.cloudFile("f"), "cloud-version", mtime: old)
        let result = await sb.manager(syncing: [f]).sync()
        #expect(result.conflicts == [f.path])
        #expect(sb.read(f) == "local-version")
        #expect(sb.read(sb.cloudFile("f")) == "cloud-version")
    }

    @Test func equalContentIsRecordedSoLaterChangesPropagate() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("f"), "same")
        try sb.write(sb.cloudFile("f"), "same")
        let first = await sb.manager(syncing: [f]).sync()
        #expect(first == SyncResult(unchanged: [f.path]))
        try sb.write(sb.cloudFile("f"), "newer on the other Mac")
        // A new manager: the state comes from disk.
        let second = await sb.bareManager().sync()
        #expect(second.downloaded == [f.path])
    }

    @Test func secondSyncAfterCopyIsNoOp() async throws {
        let sb = try Sandbox()
        let up = try sb.write(sb.localFile("up"), "U")
        try sb.write(sb.cloudFile("down"), "D")
        let mgr = sb.manager(syncing: [up, sb.localFile("down")])
        await mgr.sync()
        let again = await mgr.sync()
        #expect(again == SyncResult(unchanged: [up.path, sb.localFile("down").path]))
        #expect(sb.backups("up").isEmpty)
        #expect(sb.backups("down").isEmpty)
    }

    @Test func leavesNoStrayFiles() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("f"), "v1")
        let mgr = sb.manager(syncing: [f])
        await mgr.sync()
        try sb.write(f, "v2")
        await mgr.sync()
        #expect(!sb.allFiles().contains { $0.contains("dotsync-tmp") || $0.hasSuffix(".backup") })
    }

    // MARK: Resolve

    private func conflicted() async throws -> (Sandbox, URL, SyncManager) {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("f"), "mine")
        try sb.write(sb.cloudFile("f"), "theirs")
        let mgr = sb.manager(syncing: [f])
        let result = await mgr.sync()
        #expect(result.conflicts == [f.path])
        return (sb, f, mgr)
    }

    @Test func resolveKeepingLocal() async throws {
        let (sb, f, mgr) = try await conflicted()
        try await mgr.resolve(f.path, keeping: .local)
        #expect(sb.read(f) == "mine")
        #expect(sb.read(sb.cloudFile("f")) == "mine")
        #expect(sb.backups("f") == ["theirs"])
        #expect(await mgr.sync() == SyncResult(unchanged: [f.path]))
    }

    @Test func resolveKeepingCloud() async throws {
        let (sb, f, mgr) = try await conflicted()
        try await mgr.resolve(f.path, keeping: .cloud)
        #expect(sb.read(f) == "theirs")
        #expect(sb.read(sb.cloudFile("f")) == "theirs")
        #expect(sb.backups("f") == ["mine"])
        #expect(await mgr.sync() == SyncResult(unchanged: [f.path]))
    }

    @Test func resolveRefusesMissingWinner() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("f"), "mine")
        let mgr = sb.manager(syncing: [f])
        await #expect(throws: SyncError.nothingToKeep) { try await mgr.resolve(f.path, keeping: .cloud) }
        #expect(sb.read(f) == "mine")
    }

    // MARK: Versions and guarded resolve

    @Test func versionsReturnsBothSides() async throws {
        let (sb, f, mgr) = try await conflicted()
        let versions = try await mgr.versions(of: f.path)
        #expect(versions == ConflictVersions(path: f.path, local: Data("mine".utf8), cloud: Data("theirs".utf8),
                                             localURL: f, cloudURL: sb.cloudFile("f")))
    }

    @Test func versionsFollowsALocalSymlink() async throws {
        let sb = try Sandbox()
        let target = try sb.write(sb.root.appendingPathComponent("dotfiles/real"), "mine")
        let f = sb.localFile("f")
        try sb.symlink(f, to: target)
        try sb.write(sb.cloudFile("f"), "theirs")
        let mgr = sb.manager(syncing: [f])
        let versions = try await mgr.versions(of: f.path)
        #expect(versions.local == Data("mine".utf8))
        #expect(versions.localURL == target)
        #expect(versions.cloudURL == sb.cloudFile("f"))
    }

    @Test func versionsReportsAMissingSideAsNil() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("f"), "mine")
        let mgr = sb.manager(syncing: [f])
        let versions = try await mgr.versions(of: f.path)
        #expect(versions.local == Data("mine".utf8))
        #expect(versions.cloud == nil)
    }

    @Test func versionsThrowsWhenUnavailable() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("f"), "x")
        let mgr = sb.bareManager(cloud: sb.root.appendingPathComponent("CloudDocs/DotSync"))
        await #expect(throws: SyncError.unavailable) { try await mgr.versions(of: f.path) }
    }

    @Test func versionsThrowsWhilePending() async throws {
        let sb = try Sandbox()
        try sb.write(sb.localFile(".f.icloud"), "placeholder")
        try sb.write(sb.cloudFile("f"), "cloud")
        let mgr = sb.manager(syncing: [sb.localFile("f")])
        await #expect(throws: SyncError.pending) { try await mgr.versions(of: sb.localFile("f").path) }
    }

    @Test func versionsRefusesACloudSymlink() async throws {
        let (sb, f, mgr) = try await conflicted()
        let outside = try sb.write(sb.root.appendingPathComponent("outside"), "secret")
        try FileManager.default.removeItem(at: sb.cloudFile("f"))
        try sb.symlink(sb.cloudFile("f"), to: outside)
        await #expect(throws: SyncError.cloudSymlink) { try await mgr.versions(of: f.path) }
    }

    @Test func versionsWritesNothing() async throws {
        let (sb, f, mgr) = try await conflicted()
        let files = sb.allFiles()
        let state = sb.read(sb.stateURL)
        _ = try await mgr.versions(of: f.path)
        #expect(sb.allFiles() == files)
        #expect(sb.read(f) == "mine")
        #expect(sb.read(sb.cloudFile("f")) == "theirs")
        #expect(sb.read(sb.stateURL) == state)
        #expect(sb.backups("f").isEmpty)
    }

    @Test func resolveWithMatchingExpectationWorks() async throws {
        for side in [SyncSide.local, .cloud] {
            let (sb, f, mgr) = try await conflicted()
            let shown = try await mgr.versions(of: f.path)
            try await mgr.resolve(f.path, keeping: side, expecting: shown)
            #expect(sb.read(f) == (side == .local ? "mine" : "theirs"))
            #expect(sb.read(sb.cloudFile("f")) == (side == .local ? "mine" : "theirs"))
            #expect(sb.backups("f") == [side == .local ? "theirs" : "mine"])
        }
    }

    @Test func resolveWithStaleExpectationChangesNothing() async throws {
        for changed in [SyncSide.local, .cloud] {
            for keeping in [SyncSide.local, .cloud] {
                let (sb, f, mgr) = try await conflicted()
                let shown = try await mgr.versions(of: f.path)
                try sb.write(changed == .local ? f : sb.cloudFile("f"), "edited since")
                let files = sb.allFiles()
                let state = sb.read(sb.stateURL)
                await #expect(throws: SyncError.changedSinceShown) {
                    try await mgr.resolve(f.path, keeping: keeping, expecting: shown)
                }
                #expect(sb.allFiles() == files)
                #expect(sb.read(f) == (changed == .local ? "edited since" : "mine"))
                #expect(sb.read(sb.cloudFile("f")) == (changed == .cloud ? "edited since" : "theirs"))
                #expect(sb.read(sb.stateURL) == state)
                #expect(sb.backups("f").isEmpty)
            }
        }
    }

    // MARK: Backups

    @Test func keepsTheLastTwentyBackups() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("f"), "v0")
        let mgr = sb.manager(syncing: [f])
        for i in 0...25 {
            try sb.write(f, "v\(i)")
            await mgr.sync()
        }
        #expect(sb.backups("f") == (5...24).map { "v\($0)" })
    }

    @Test func failedBackupBlocksTheOverwrite() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("f"), "v1")
        let mgr = sb.manager(syncing: [f])
        await mgr.sync()
        try sb.write(sb.backupsURL, "a file where the backup folder should be")
        try sb.write(sb.cloudFile("f"), "v2")
        let result = await mgr.sync()
        #expect(result.failed.map(\.path) == [f.path])
        #expect(sb.read(f) == "v1")
    }

    // MARK: Permissions

    @Test func keepsExistingDestinationPermissions() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("script"), "v1")
        try sb.chmod(f, 0o750)
        let mgr = sb.manager(syncing: [f])
        await mgr.sync()
        #expect(sb.mode(sb.cloudFile("script")) == 0o750)
        try sb.write(sb.cloudFile("script"), "v2")
        try sb.chmod(sb.cloudFile("script"), 0o644)
        await mgr.sync()
        #expect(sb.read(f) == "v2")
        #expect(sb.mode(f) == 0o750)
    }

    @Test func sshFilesArePrivate() async throws {
        let sb = try Sandbox()
        try sb.write(sb.cloudFile(".ssh/config"), "Host x")
        try sb.chmod(sb.cloudFile(".ssh/config"), 0o644)
        let mgr = sb.manager(syncingPaths: ["~/.ssh/config"])
        await mgr.sync()
        #expect(sb.mode(sb.localFile(".ssh")) == 0o700)
        #expect(sb.mode(sb.localFile(".ssh/config")) == 0o600)

        try sb.chmod(sb.localFile(".ssh/config"), 0o644)
        try sb.write(sb.cloudFile(".ssh/config"), "Host y")
        await mgr.sync()
        #expect(sb.mode(sb.localFile(".ssh/config")) == 0o600)
        let backup = sb.backupsURL.appendingPathComponent(".ssh/config")
        let names = try FileManager.default.contentsOfDirectory(atPath: backup.path)
        #expect(names.map { sb.mode(backup.appendingPathComponent($0)) } == [0o600])
    }

    // MARK: Paths

    @Test func pathsOutsideHomeGoUnderRoot() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.root.appendingPathComponent("etc/hosts"), "h")
        await sb.manager(syncing: [f]).sync()
        #expect(sb.read(sb.cloudFile("_root" + f.path)) == "h")
    }

    @Test func normalizesDotsAndSlashes() async throws {
        let sb = try Sandbox()
        try sb.write(sb.localFile("sub/f"), "x")
        await sb.manager(syncingPaths: [sb.local.path + "/./sub//f", "~/sub/f"]).sync()
        #expect(sb.read(sb.cloudFile("sub/f")) == "x")
    }

    @Test(arguments: ["", "  ", "~", "~/", "relative/file", "~other/file", "~/a/../f", "~/dir", "~/dir/", "~/_root/x"])
    func rejectsBadPaths(path: String) async throws {
        let sb = try Sandbox()
        try sb.write(sb.localFile("dir/inner"), "x")
        try sb.write(sb.localFile("f"), "x")
        let result = await sb.manager(syncingPaths: [path]).sync()
        #expect(result.failed.map(\.path) == [path])
        #expect(result.uploaded.isEmpty)
    }

    @Test func oneBadFileDoesNotStopTheOthers() async throws {
        let sb = try Sandbox()
        try sb.write(sb.localFile("good"), "x")
        let result = await sb.manager(syncingPaths: ["bad", "~/good"]).sync()
        #expect(result.failed.map(\.path) == ["bad"])
        #expect(result.uploaded == ["~/good"])
    }

    // MARK: Symlinks

    @Test func doesNotFollowSymlinkInCloud() async throws {
        let sb = try Sandbox()
        let outside = try sb.write(sb.root.appendingPathComponent("outside"), "secret")
        try sb.symlink(sb.cloudFile("f"), to: outside)
        try sb.symlink(sb.cloudFile("dir"), to: sb.root)
        let result = await sb.manager(syncingPaths: ["~/f", "~/dir/outside"]).sync()
        #expect(result.failed.count == 2)
        #expect(!sb.exists(sb.localFile("f")))
        #expect(!sb.exists(sb.localFile("dir/outside")))
    }

    @Test func resolveKeepingLocalReplacesCloudSymlinkWithoutFollowingIt() async throws {
        let sb = try Sandbox()
        let outside = try sb.write(sb.root.appendingPathComponent("outside"), "untouched")
        try sb.symlink(sb.cloudFile("f"), to: outside)
        let f = try sb.write(sb.localFile("f"), "mine")
        try await sb.manager(syncing: [f]).resolve(f.path, keeping: .local)
        #expect(!sb.isSymlink(sb.cloudFile("f")))
        #expect(sb.read(sb.cloudFile("f")) == "mine")
        #expect(sb.read(outside) == "untouched")
    }

    @Test func writesThroughRelativeAndDanglingSymlinks() async throws {
        let sb = try Sandbox()
        try FileManager.default.createSymbolicLink(atPath: sb.localFile("link").path,
                                                   withDestinationPath: "../dotfiles/missing")
        try sb.write(sb.cloudFile("link"), "cloud")
        await sb.manager(syncing: [sb.localFile("link")]).sync()
        #expect(sb.isSymlink(sb.localFile("link")))
        #expect(sb.read(sb.root.appendingPathComponent("dotfiles/missing")) == "cloud")
    }

    // MARK: iCloud placeholders

    @Test func localPlaceholderIsNotTreatedAsMissing() async throws {
        let sb = try Sandbox()
        try sb.write(sb.localFile(".f.icloud"), "placeholder")
        try sb.write(sb.cloudFile("f"), "cloud")
        let result = await sb.manager(syncing: [sb.localFile("f")]).sync()
        #expect(result.pending.count == 1)
        #expect(!sb.exists(sb.localFile("f")))
    }

    @Test func undownloadedConfigSyncsNothing() async throws {
        let sb = try Sandbox()
        try sb.write(sb.localFile(".zshrc"), "x")
        try sb.write(sb.cloud.appendingPathComponent(".dotsync/.config.json.icloud"), "placeholder")
        let result = await sb.bareManager().sync()
        #expect(result.pending == [sb.configURL.path])
        #expect(!sb.exists(sb.cloudFile(".zshrc")))
    }

    @Test func corruptConfigSyncsNothingAndReportsIt() async throws {
        let sb = try Sandbox()
        try sb.write(sb.localFile(".zshrc"), "x")
        try sb.write(sb.configURL, "nope")
        let result = await sb.bareManager().sync()
        #expect(result.failed.map(\.path) == [sb.configURL.path])
        #expect(!sb.exists(sb.cloudFile(".zshrc")))
    }

    // MARK: Availability

    @Test func syncCreatesCloudFolderWhenCloudDocsExists() async throws {
        let sb = try Sandbox()
        let cloud = sb.root.appendingPathComponent("DotSync2")
        let manager = sb.bareManager(cloud: cloud)
        #expect(await manager.setUpAsFirstMac())
        let result = await manager.sync()
        #expect(!result.unavailable)
        #expect(sb.exists(cloud.appendingPathComponent(".dotsync/config.json")))
    }

    @Test func missingCloudDocsIsUnavailableAndNeverCreated() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile(".zshrc"), "x")
        let cloudDocs = sb.root.appendingPathComponent("CloudDocs")
        let mgr = sb.bareManager(cloud: cloudDocs.appendingPathComponent("DotSync"))
        let result = await mgr.sync()
        #expect(result.unavailable)
        #expect(!result.isSuccess)
        await #expect(throws: SyncError.unavailable) { try await mgr.resolve(f.path, keeping: .local) }
        #expect(!sb.exists(cloudDocs))
    }

    // MARK: Migration from the flat layout

    @Test func migratesFlatCopiesByCopying() async throws {
        let sb = try Sandbox()
        try sb.write(sb.legacyFile(".zshrc"), "from the old layout")
        let result = await sb.manager(syncingPaths: ["~/.zshrc"]).sync()
        #expect(result.downloaded == ["~/.zshrc"])
        #expect(sb.read(sb.cloudFile(".zshrc")) == "from the old layout")
        #expect(sb.read(sb.legacyFile(".zshrc")) == "from the old layout")
    }

    @Test func migratedCopyThatDiffersIsAConflict() async throws {
        let sb = try Sandbox()
        try sb.write(sb.localFile(".zshrc"), "mine")
        try sb.write(sb.legacyFile(".zshrc"), "theirs")
        let result = await sb.manager(syncingPaths: ["~/.zshrc"]).sync()
        #expect(result.conflicts == ["~/.zshrc"])
        #expect(sb.read(sb.localFile(".zshrc")) == "mine")
    }

    @Test func existingNewCopyIsNotReplacedByFlatCopy() async throws {
        let sb = try Sandbox()
        try sb.write(sb.legacyFile("f"), "stale")
        try sb.write(sb.cloudFile("f"), "current")
        await sb.manager(syncingPaths: ["~/f"]).sync()
        #expect(sb.read(sb.localFile("f")) == "current")
    }

    @Test func flatCopyIsNotBroughtBackAfterThisMacHasSynced() async throws {
        let sb = try Sandbox()
        try sb.write(sb.legacyFile("f"), "stale")
        let f = try sb.write(sb.localFile("f"), "current")
        try sb.write(sb.cloudFile("f"), "current")
        let mgr = sb.manager(syncing: [f])
        await mgr.sync()
        try FileManager.default.removeItem(at: sb.cloudFile("f"))
        await mgr.sync()
        #expect(sb.read(f) == "current")
        #expect(sb.read(sb.cloudFile("f")) == "current")
    }

    @Test func ambiguousBasenameIsNotMigrated() async throws {
        let sb = try Sandbox()
        try sb.write(sb.legacyFile("config"), "whose?")
        let result = await sb.manager(syncingPaths: ["~/a/config", "~/b/config"]).sync()
        #expect(result.skipped == ["~/a/config", "~/b/config"])
        #expect(!sb.exists(sb.cloudFile("a/config")))
        #expect(!sb.exists(sb.localFile("b/config")))
    }

    @Test func flatSymlinkAndPlaceholderAreNotFollowedOrOverwritten() async throws {
        let sb = try Sandbox()
        let outside = try sb.write(sb.root.appendingPathComponent("outside"), "secret")
        try sb.symlink(sb.legacyFile("link"), to: outside)
        try sb.write(sb.legacyFile(".later.icloud"), "placeholder")
        try sb.write(sb.localFile("later"), "local")
        let result = await sb.manager(syncingPaths: ["~/link", "~/later"]).sync()
        #expect(result.skipped == ["~/link"])
        #expect(result.pending == ["~/later"])
        #expect(!sb.exists(sb.localFile("link")))
        #expect(!sb.exists(sb.cloudFile("later")))
    }

    // MARK: Results, notifications, coalescing

    @Test func sameNamedFilesStayDistinct() async throws {
        let sb = try Sandbox()
        try sb.write(sb.localFile("a/config"), "A")
        try sb.write(sb.cloudFile("b/config"), "B")
        let result = await sb.manager(syncingPaths: ["~/a/config", "~/b/config"]).sync()
        #expect(result.uploaded == ["~/a/config"])
        #expect(result.downloaded == ["~/b/config"])
    }

    @Test func notificationsReflectTheResult() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("f"), "mine")
        try sb.write(sb.cloudFile("f"), "theirs")
        let log = Log()
        let mgr = sb.manager(syncingPaths: [f.path]) { await log.add($0) }
        await mgr.sync()
        await mgr.sync()   // same problem: not repeated
        #expect(await log.messages == ["Conflict: \(f.path)"])
        try await mgr.resolve(f.path, keeping: .local)
        await mgr.sync()
        #expect(await log.messages == ["Conflict: \(f.path)", "Initial sync complete"])
    }

    @Test func concurrentSyncsCoalesce() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("f"), "x")
        let log = Log()
        let (gate, open) = AsyncStream.makeStream(of: Void.self)
        let (started, didStart) = AsyncStream.makeStream(of: Void.self)
        let mgr = sb.manager(syncingPaths: [f.path]) { message in
            await log.add(message)
            didStart.yield()
            for await _ in gate { break }
        }
        async let first = mgr.sync()
        for await _ in started { break }
        // The first run is now suspended; a second caller must join it.
        async let second = mgr.sync()
        try await Task.sleep(for: .milliseconds(100))
        open.yield()
        open.finish()
        let results = await [first, second]
        #expect(results[0].uploaded == [f.path])
        #expect(results[1] == results[0])
        #expect(await log.messages.count == 1)
    }

    @Test func requestedRunSendsExactlyOneNotification() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("f"), "mine")
        try sb.write(sb.cloudFile("f"), "theirs")
        let log = Log()
        let mgr = sb.manager(syncingPaths: [f.path]) { await log.add($0) }
        await mgr.sync(reportingResult: true)
        await mgr.sync()                        // automatic: already reported
        await mgr.sync(reportingResult: true)   // asked again: answered again
        #expect(await log.messages == ["Conflict: \(f.path)", "Conflict: \(f.path)"])
    }

    @Test func requestedFirstRunReportsOnceInsteadOfInitialSync() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("f"), "x")
        let log = Log()
        let mgr = sb.manager(syncingPaths: [f.path]) { await log.add($0) }
        await mgr.sync(reportingResult: true)
        await mgr.sync()
        #expect(await log.messages == ["Sync completed: 1 uploaded"])
    }

    @Test func requestJoiningASendingRunDoesNotLeakIntoTheNextOne() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("f"), "x")
        let gate = Gate()
        let mgr = sb.manager(syncingPaths: [f.path]) { await gate.send($0) }
        async let first = mgr.sync()
        for await _ in gate.started { break }
        async let second = mgr.sync(reportingResult: true)
        try await Task.sleep(for: .milliseconds(100))
        gate.open()
        _ = await (first, second)
        await mgr.sync()
        #expect(await gate.log.messages == ["Initial sync complete"])
    }

    @Test func syncAfterResolveDoesNotJoinAnOlderRun() async throws {
        let (sb, f, _) = try await conflicted()
        let gate = Gate()
        let mgr = sb.manager(syncingPaths: [f.path]) { await gate.send($0) }
        async let first = mgr.sync()
        for await _ in gate.started { break }
        try await mgr.resolve(f.path, keeping: .local)
        async let second = mgr.sync()
        try await Task.sleep(for: .milliseconds(100))
        gate.open()
        let results = await [first, second]
        #expect(results[0].conflicts == [f.path])
        #expect(results[1].conflicts.isEmpty)
        #expect(await mgr.lastResult == results[1])
    }

    @Test func exposesLastRunAndConfiguredInterval() async throws {
        let sb = try Sandbox()
        SyncConfig(filesToSync: [], syncIntervalMinutes: 42).save(to: sb.configURL)
        let mgr = sb.bareManager()
        #expect(await mgr.lastResult == nil)
        let result = await mgr.sync()
        #expect(await mgr.lastResult == result)
        #expect(await mgr.lastSyncDate != nil)
        #expect(await mgr.syncIntervalMinutes == 42)

        // An unreadable config keeps the interval last read.
        try sb.write(sb.configURL, "nope")
        await mgr.sync()
        #expect(await mgr.syncIntervalMinutes == 42)
    }
}

/// The first notification stays "in flight" until `open()`.
private struct Gate: Sendable {
    let log = Log()
    let started: AsyncStream<Void>
    private let didStart: AsyncStream<Void>.Continuation
    private let release: AsyncStream<Void>
    private let releaser: AsyncStream<Void>.Continuation

    init() {
        (started, didStart) = AsyncStream.makeStream(of: Void.self)
        (release, releaser) = AsyncStream.makeStream(of: Void.self)
    }

    func send(_ message: String) async {
        guard await log.add(message) == 1 else { return }
        didStart.yield()
        for await _ in release { break }
    }

    func open() { releaser.finish() }
}

private actor Log {
    var messages: [String] = []
    @discardableResult
    func add(_ message: String) -> Int {
        messages.append(message)
        return messages.count
    }
}
