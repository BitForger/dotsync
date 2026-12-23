import Foundation
import Testing
@testable import dotsync

struct BackupTests {

    // MARK: Helpers

    /// Seeds a backup of the home-relative (or "_root/...") `relative` path; `n` is its second.
    @discardableResult
    private func seed(_ sb: Sandbox, _ relative: String, _ content: String, _ n: Int = 1,
                      side: SyncSide = .local) throws -> Backup {
        let name = String(format: "20240101-0000%02d.000-000-", n) + side.rawValue
        try sb.write(sb.backupsURL.appendingPathComponent(relative).appendingPathComponent(name), content)
        return try #require(BackupName.parse(name))
    }

    /// Everything under the sandbox with its content, to prove nothing changed.
    private func snapshot(_ sb: Sandbox) -> [String] {
        sb.allFiles().map { $0 + "=" + (sb.read(sb.root.appendingPathComponent($0)) ?? "") }
    }

    /// A file synced as `v1`, then locally edited to `v2` without syncing. State holds v1's hash.
    private func edited() async throws -> (Sandbox, URL, SyncManager, Backup) {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("f"), "v1")
        let mgr = sb.manager(syncing: [f])
        await mgr.sync()
        let backup = try seed(sb, "f", "v1")
        try sb.write(f, "v2")
        return (sb, f, mgr, backup)
    }

    private func restore(_ mgr: SyncManager, _ f: URL, _ backup: Backup) async throws {
        let shown = try await mgr.versions(of: f.path, backup: backup)
        try await mgr.restore(f.path, from: backup, expecting: shown)
    }

    // MARK: Listing

    @Test func listsFilesSortedWithBackupsNewestFirst() async throws {
        let sb = try Sandbox()
        try seed(sb, "zshrc", "a", 1, side: .cloud)
        try seed(sb, "zshrc", "b", 3)
        try seed(sb, "zshrc", "c", 2)
        try seed(sb, "aliases", "d", 1)
        let files = try await sb.manager(syncingPaths: []).backedUpFiles()

        #expect(files.map(\.path) == ["~/aliases", "~/zshrc"])
        let zshrc = files[1].backups
        #expect(zshrc.map(\.name) == ["20240101-000003.000-000-local", "20240101-000002.000-000-local",
                                      "20240101-000001.000-000-cloud"])
        #expect(zshrc.map(\.side) == [.local, .local, .cloud])
        #expect(zshrc[0].date == Date(timeIntervalSince1970: 1_704_067_203))
    }

    @Test func listsNestedPathsRootAndSyncedFlag() async throws {
        let sb = try Sandbox()
        try seed(sb, ".config/foo", "a")
        try seed(sb, ".config/foo/bar", "b")
        try seed(sb, "_root/etc/hosts", "c")
        try seed(sb, "other", "d")
        let files = try await sb.manager(syncingPaths: ["~/.config/foo", "/etc/hosts"]).backedUpFiles()

        #expect(files.map(\.path) == ["/etc/hosts", "~/.config/foo", "~/.config/foo/bar", "~/other"])
        #expect(files.map(\.isSynced) == [true, true, false, false])
    }

    @Test func ignoresEverythingThatIsNotABackup() async throws {
        let sb = try Sandbox()
        try seed(sb, "f", "a")
        let dir = sb.backupsURL.appendingPathComponent("f")
        for name in [".DS_Store", ".dotsync-tmp-1", "20240101-000001.000-000-both", "20240101-000001.000-000-local.bak",
                     "x20240101-000001.000-000-local", "20241301-000001.000-000-local"] {
            try sb.write(dir.appendingPathComponent(name), "junk")
        }
        try sb.write(sb.backupsURL.appendingPathComponent("20240101-000001.000-000-local"), "no file")
        try sb.write(sb.backupsURL.appendingPathComponent("empty/.DS_Store"), "")
        // A symlinked directory and file are not followed.
        let elsewhere = sb.root.appendingPathComponent("elsewhere")
        try sb.write(elsewhere.appendingPathComponent("20240101-000001.000-000-local"), "x")
        try sb.symlink(sb.backupsURL.appendingPathComponent("linked"), to: elsewhere)
        try sb.symlink(dir.appendingPathComponent("20240101-000002.000-000-local"),
                       to: dir.appendingPathComponent("20240101-000001.000-000-local"))

        let files = try await sb.manager(syncingPaths: []).backedUpFiles()
        #expect(files.map(\.path) == ["~/f"])
        #expect(files[0].backups.map(\.name) == ["20240101-000001.000-000-local"])
    }

    @Test func noBackupsFolderListsNothingAndCreatesNothing() async throws {
        let sb = try Sandbox()
        let mgr = sb.manager(syncingPaths: [])
        let before = sb.allFiles()
        let files = try await mgr.backedUpFiles()
        #expect(files.isEmpty)
        #expect(!sb.exists(sb.backupsURL))
        #expect(sb.allFiles() == before)
    }

    @Test func listsWithoutICloud() async throws {
        let sb = try Sandbox()
        try seed(sb, "f", "a")
        let before = snapshot(sb)
        let mgr = sb.bareManager(cloud: sb.root.appendingPathComponent("CloudDocs/DotSync"))
        #expect(try await mgr.backedUpFiles().map(\.path) == ["~/f"])
        #expect(snapshot(sb) == before)
        #expect(!sb.exists(sb.root.appendingPathComponent("CloudDocs")))
    }

    // MARK: Versions

    @Test func versionsShowsBothAndMissingCurrent() async throws {
        let sb = try Sandbox()
        let backup = try seed(sb, "f", "old")
        let mgr = sb.manager(syncingPaths: ["~/f"])
        #expect(try await mgr.versions(of: "~/f", backup: backup) == BackupVersions(current: nil, backup: Data("old".utf8)))
        try sb.write(sb.localFile("f"), "now")
        #expect(try await mgr.versions(of: "~/f", backup: backup).current == Data("now".utf8))
    }

    @Test func versionsFollowsLocalSymlink() async throws {
        let sb = try Sandbox()
        let real = try sb.write(sb.localFile("dots/real"), "real")
        try sb.symlink(sb.localFile("link"), to: real)
        let backup = try seed(sb, "link", "old")
        let shown = try await sb.manager(syncingPaths: []).versions(of: "~/link", backup: backup)
        #expect(shown.current == Data("real".utf8))
    }

    @Test func versionsRefusesBadNamesAndPrunedBackups() async throws {
        let sb = try Sandbox()
        try sb.write(sb.localFile("f"), "now")
        try sb.write(sb.backupsURL.appendingPathComponent("secret"), "secret")
        let mgr = sb.manager(syncingPaths: [])
        for name in ["../secret", "../../f", "", "/etc/passwd", "20240101-000001.000-000-local/../../secret",
                     "20240101-000001.000-000-both"] {
            let bad = Backup(name: name, date: old, side: .local)
            await #expect(throws: SyncError.invalidPath("not a backup name")) {
                try await mgr.versions(of: "~/f", backup: bad)
            }
        }
        let pruned = try #require(BackupName.parse("20240101-000001.000-000-local"))
        await #expect(throws: SyncError.backupMissing) { try await mgr.versions(of: "~/f", backup: pruned) }
        #expect(SyncError.backupMissing.localizedDescription == "that backup no longer exists")
    }

    @Test func versionsRefusesABackupThatIsASymlink() async throws {
        let sb = try Sandbox()
        let target = try sb.write(sb.root.appendingPathComponent("target"), "other")
        let name = "20240101-000001.000-000-local"
        try sb.symlink(sb.backupsURL.appendingPathComponent("f/" + name), to: target)
        let backup = try #require(BackupName.parse(name))
        await #expect(throws: SyncError.invalidPath("not a regular file")) {
            try await sb.manager(syncingPaths: []).versions(of: "~/f", backup: backup)
        }
    }

    @Test func readingVersionsChangesNothing() async throws {
        let (sb, f, mgr, backup) = try await edited()
        let before = snapshot(sb)
        _ = try await mgr.versions(of: f.path, backup: backup)
        #expect(snapshot(sb) == before)
    }

    // MARK: Restore

    @Test func restoreBacksUpTheReplacedContentThenSyncUploads() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("f"), "v1")
        let mgr = sb.manager(syncing: [f])
        await mgr.sync()
        try sb.write(f, "v2")
        await mgr.sync()
        let state = sb.read(sb.stateURL)
        let backup = try #require(try await mgr.backedUpFiles().first?.backups.first)
        #expect(sb.backups("f") == ["v1"])

        try await restore(mgr, f, backup)

        #expect(sb.read(f) == "v1")
        #expect(sb.backups("f") == ["v1", "v2"])
        #expect(sb.read(sb.cloudFile("f")) == "v2")
        #expect(sb.read(sb.stateURL) == state)
        let result = await mgr.sync()
        #expect(result.uploaded == [f.path])
        #expect(sb.read(sb.cloudFile("f")) == "v1")
    }

    @Test func restoreWithCloudAlsoChangedIsAConflict() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("f"), "v1")
        let mgr = sb.manager(syncing: [f])
        await mgr.sync()
        try sb.write(f, "v2")
        await mgr.sync()
        let backup = try #require(try await mgr.backedUpFiles().first?.backups.first)
        try sb.write(sb.cloudFile("f"), "v3")

        try await restore(mgr, f, backup)
        let result = await mgr.sync()

        #expect(result.conflicts == [f.path])
        #expect(sb.read(f) == "v1")
        #expect(sb.read(sb.cloudFile("f")) == "v3")
    }

    @Test func restoringLastSyncedContentWhileCloudIsNewerConflictsAndResolveClearsMarker() async throws {
        let (sb, f, mgr, backup) = try await edited()
        try sb.write(sb.cloudFile("f"), "v3")

        try await restore(mgr, f, backup)
        #expect(sb.read(sb.stateURL)?.contains("restored") == true)
        let result = await mgr.sync()

        #expect(result.conflicts == [f.path])
        #expect(result.downloaded.isEmpty)
        #expect(sb.read(f) == "v1")
        #expect(sb.read(sb.cloudFile("f")) == "v3")

        try await mgr.resolve(f.path, keeping: .local)
        #expect(sb.read(sb.stateURL)?.contains("restored") == false)
        #expect(sb.read(sb.cloudFile("f")) == "v1")
        #expect(await mgr.sync() == SyncResult(unchanged: [f.path]))
    }

    @Test func restoringLastSyncedContentWithCloudUnchangedSettles() async throws {
        let (sb, f, mgr, backup) = try await edited()
        try await restore(mgr, f, backup)
        #expect(sb.read(sb.stateURL)?.contains("restored") == true)

        #expect(await mgr.sync() == SyncResult(unchanged: [f.path]))
        #expect(sb.read(sb.stateURL)?.contains("restored") == false)
        try sb.write(f, "v4")
        #expect(await mgr.sync().uploaded == [f.path])
        #expect(sb.read(sb.cloudFile("f")) == "v4")
    }

    @Test func staleCurrentIsRefusedWithNothingChanged() async throws {
        let (sb, f, mgr, backup) = try await edited()
        let shown = try await mgr.versions(of: f.path, backup: backup)
        try sb.write(f, "v3")
        let before = snapshot(sb)
        await #expect(throws: SyncError.changedSinceShown) {
            try await mgr.restore(f.path, from: backup, expecting: shown)
        }
        #expect(snapshot(sb) == before)
    }

    @Test func staleBackupIsRefusedWithNothingChanged() async throws {
        let (sb, f, mgr, backup) = try await edited()
        let shown = try await mgr.versions(of: f.path, backup: backup)
        try sb.write(sb.backupsURL.appendingPathComponent("f/" + backup.name), "edited")
        let before = snapshot(sb)
        await #expect(throws: SyncError.changedSinceShown) {
            try await mgr.restore(f.path, from: backup, expecting: shown)
        }
        #expect(snapshot(sb) == before)
    }

    @Test func missingLocalFileIsRecreated() async throws {
        let sb = try Sandbox()
        let backup = try seed(sb, "dir/f", "old")
        let f = sb.localFile("dir/f")
        try await restore(sb.manager(syncingPaths: []), f, backup)
        #expect(sb.read(f) == "old")
        #expect(sb.backups("dir/f") == ["old"])
    }

    @Test func restoreWritesThroughASymlink() async throws {
        let sb = try Sandbox()
        let real = try sb.write(sb.localFile("dots/real"), "real")
        let link = sb.localFile("link")
        try sb.symlink(link, to: real)
        let backup = try seed(sb, "link", "old")
        try await restore(sb.manager(syncingPaths: []), link, backup)
        #expect(sb.isSymlink(link))
        #expect(sb.read(real) == "old")
        #expect(sb.backups("link") == ["old", "real"])
    }

    @Test func restoreKeepsPermissionsAndLocksDownSSH() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("f"), "now")
        try sb.chmod(f, 0o640)
        let ssh = try sb.write(sb.localFile(".ssh/config"), "now")
        try sb.chmod(ssh, 0o644)
        let mgr = sb.manager(syncingPaths: [])
        try await restore(mgr, f, try seed(sb, "f", "old"))
        try await restore(mgr, ssh, try seed(sb, ".ssh/config", "old"))
        #expect(sb.mode(f) == 0o640)
        #expect(sb.mode(ssh) == 0o600)
    }

    @Test func restoreWorksWithoutICloud() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("f"), "now")
        let backup = try seed(sb, "f", "old")
        let mgr = sb.bareManager(cloud: sb.root.appendingPathComponent("CloudDocs/DotSync"))
        try await restore(mgr, f, backup)
        #expect(sb.read(f) == "old")
        #expect(!sb.exists(sb.root.appendingPathComponent("CloudDocs")))
    }

    @Test func restoringTheOldestOfTwentyBackupsWorks() async throws {
        let sb = try Sandbox()
        let f = try sb.write(sb.localFile("f"), "now")
        let backups = try (1...20).map { try seed(sb, "f", "v\($0)", $0) }
        let mgr = sb.manager(syncingPaths: [])
        try await restore(mgr, f, backups[0])
        #expect(sb.read(f) == "v1")
        #expect(sb.backups("f") == (2...20).map { "v\($0)" } + ["now"])
    }

    @Test func equalContentChangesNothing() async throws {
        let (sb, f, mgr, backup) = try await edited()
        try sb.write(f, "v1")
        let before = snapshot(sb)
        try await restore(mgr, f, backup)
        #expect(snapshot(sb) == before)
    }

    @Test func failedBackupBlocksTheRestoreAndLeavesState() async throws {
        let (sb, f, mgr, backup) = try await edited()
        let state = sb.read(sb.stateURL)
        let dir = sb.backupsURL.appendingPathComponent("f")
        try sb.chmod(dir, 0o500)
        defer { try? sb.chmod(dir, 0o700) }
        let shown = try await mgr.versions(of: f.path, backup: backup)

        await #expect(throws: (any Error).self) { try await mgr.restore(f.path, from: backup, expecting: shown) }
        #expect(sb.read(f) == "v2")
        #expect(sb.read(sb.stateURL) == state)
    }

    @Test func testModeRefusesFilesOutsideItsHome() async throws {
        let sb = try Sandbox()
        let outside = try sb.write(sb.root.appendingPathComponent("outside"), "real")
        let backup = try seed(sb, "_root" + outside.path, "old")
        let mgr = SyncManager(cloudBaseURL: sb.cloud, configURL: sb.configURL,
                              localConfigURL: sb.localConfigURL, notificationsEnabled: false,
                              homeURL: sb.local, stateURL: sb.stateURL, backupsURL: sb.backupsURL,
                              confinedToHome: true)
        await #expect(throws: SyncError.outsideTestHome) { try await mgr.versions(of: outside.path, backup: backup) }
        let shown = BackupVersions(current: Data("real".utf8), backup: Data("old".utf8))
        await #expect(throws: SyncError.outsideTestHome) {
            try await mgr.restore(outside.path, from: backup, expecting: shown)
        }
        #expect(sb.read(outside) == "real")
    }
}
