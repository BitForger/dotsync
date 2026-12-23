import Foundation
import Testing
@testable import dotsync

@MainActor
struct SettingsModelTests {
    private final class Counter { var changes = 0 }

    private func model(_ sb: Sandbox, files: [String]? = nil, interval: Int = 5,
                       counter: Counter = Counter()) -> SettingsModel {
        if let files {
            SyncConfig(filesToSync: files, syncIntervalMinutes: interval).save(to: sb.configURL)
        }
        return SettingsModel(actions: .init(settingsChanged: { counter.changes += 1 }),
                             configURL: sb.configURL, localConfigURL: sb.localConfigURL, home: sb.local.path)
    }

    private func stored(_ sb: Sandbox) -> SyncConfig {
        SyncConfig.load(configURL: sb.configURL, localConfigURL: sb.localConfigURL)
    }

    @Test func removingAndUndoingKeepsOrderAndOtherChanges() throws {
        let sb = try Sandbox()
        let counter = Counter()
        let model = model(sb, files: ["~/a", "~/b", "~/c", "~/d"], interval: 9, counter: counter)
        #expect(model.remove(["~/b", "~/d"]))
        #expect(stored(sb).filesToSync == ["~/a", "~/c"])
        #expect(model.removedDescription == "2 files")

        // Another Mac adds a file before the undo.
        SyncConfig(filesToSync: ["~/a", "~/c", "~/new"], syncIntervalMinutes: 9).save(to: sb.configURL)
        model.undoRemoval()
        #expect(stored(sb).filesToSync == ["~/a", "~/b", "~/c", "~/d", "~/new"])
        #expect(stored(sb).syncIntervalMinutes == 9)
        #expect(model.removedDescription == nil)
        #expect(counter.changes == 2)
    }

    @Test func undoDoesNotDuplicateAFileAddedAgain() throws {
        let sb = try Sandbox()
        let model = model(sb, files: ["~/a", "~/b"])
        model.remove(["~/a"])
        #expect(model.add("~/a") == nil)
        model.undoRemoval()
        #expect(stored(sb).filesToSync == ["~/b", "~/a"])
    }

    @Test func rejectedPathChangesNothing() throws {
        let sb = try Sandbox()
        let counter = Counter()
        let model = model(sb, files: ["~/a"], counter: counter)
        #expect(model.add("a") == PathValidation.Rejection.relative.message)
        model.addPicked([sb.localFile("a").path])
        #expect(model.errorMessage?.contains("already in the list") == true)
        #expect(counter.changes == 0)
    }

    @Test func intervalIsSavedAndKeepsTheFiles() throws {
        let sb = try Sandbox()
        let model = model(sb, files: ["~/a"], interval: 7)
        #expect(model.intervalChoices == [1, 5, 7, 15, 30, 60])
        model.setInterval(30)
        #expect(stored(sb).syncIntervalMinutes == 30)
        #expect(stored(sb).filesToSync == ["~/a"])
    }

    @Test func settingsThatCannotBeEditedAreNotShownOrReplaced() throws {
        let sb = try Sandbox()
        let missing = model(sb)
        #expect(missing.availability == .notSetUp)
        #expect(missing.rows.isEmpty)
        #expect(missing.add("~/a") != nil)
        #expect(!sb.exists(sb.configURL))

        try sb.write(sb.configURL, "not json")
        let damaged = model(sb)
        #expect(damaged.availability == .unreadable)
        damaged.resetFiles()
        #expect(sb.read(sb.configURL) == "not json")

        let off = SettingsModel(configURL: sb.root.appendingPathComponent("gone/DotSync/.dotsync/config.json"),
                                localConfigURL: sb.localConfigURL, home: sb.local.path)
        #expect(off.availability == .iCloudOff)
    }

    @Test func statusFollowsTheSyncResult() throws {
        let result = SyncResult(uploaded: ["up"], downloaded: ["down"], unchanged: ["same"], conflicts: ["both"],
                                skipped: ["none"], pending: ["wait"], failed: [.init(path: "bad", reason: "why")])
        let expected: [(String, FileStatus)] = [
            ("up", .inSync), ("down", .inSync), ("same", .inSync), ("both", .conflict),
            ("none", .missing), ("wait", .waiting), ("bad", .failed("why")), ("other", .notSynced),
        ]
        for (path, status) in expected { #expect(FileStatus(of: path, in: result) == status) }
        #expect(FileStatus(of: "up", in: nil) == .notSynced)
        // A run stopped by its settings says nothing about the files.
        #expect(FileStatus(of: "up", in: SyncResult(pending: ["/config.json"])) == .notSynced)
    }

    @Test func anUnchangedFileIsReportedAsInSync() async throws {
        let sb = try Sandbox()
        try sb.write(sb.localFile("a"), "x")
        let manager = sb.manager(syncingPaths: ["~/a"])
        await manager.sync()
        #expect(await manager.sync().unchanged == ["~/a"])
    }
}
