import Foundation
import Testing
@testable import dotsync

@MainActor
struct BackupsModelTests {

    private func backup(_ name: String) -> Backup {
        Backup(name: name, date: Date(timeIntervalSince1970: 1_000), side: .local)
    }

    private func file(_ path: String, _ names: String..., synced: Bool = true) -> BackedUpFile {
        BackedUpFile(path: path, isSynced: synced, backups: names.map(backup))
    }

    private func versions(_ current: String?, _ saved: String) -> BackupVersions {
        BackupVersions(current: current.map { Data($0.utf8) }, backup: Data(saved.utf8))
    }

    private func select(_ path: String, _ name: String) -> BackupsModel.Selection {
        .init(path: path, backupName: name)
    }

    /// Hands out what is set and records what the model asked the engine to do.
    @MainActor final class Fakes {
        var files: [BackedUpFile]
        var listError: Error?
        var loadResults: [String: Result<BackupVersions, Error>] = [:]
        var restoreResults: [Error?] = []
        var restored: [(String, Backup, BackupVersions)] = []
        var didRestore = 0
        var loads: [String] = []
        /// Runs when a restore succeeds, to change what the next read returns.
        var onRestore: () -> Void = {}

        init(_ files: [BackedUpFile]) { self.files = files }

        func model() -> BackupsModel {
            BackupsModel(
                list: { if let error = self.listError { throw error }; return self.files },
                load: { path, backup in
                    self.loads.append(path + "/" + backup.name)
                    return try (self.loadResults[path + "/" + backup.name] ?? .failure(SyncError.unavailable)).get()
                },
                restore: { path, backup, shown in
                    self.restored.append((path, backup, shown))
                    if !self.restoreResults.isEmpty, let error = self.restoreResults.removeFirst() { throw error }
                    self.onRestore()
                },
                didRestore: { self.didRestore += 1 })
        }
    }

    private func ready(_ fakes: Fakes, selecting selection: BackupsModel.Selection? = nil) async -> BackupsModel {
        let model = fakes.model()
        await model.reload()
        if let selection { await model.select(selection).value }
        return model
    }

    @Test func listsFilesAndShowsAListError() async {
        let fakes = Fakes([file("~/.zshrc", "b")])
        let model = await ready(fakes)
        #expect(model.files == .loaded(fakes.files))
        fakes.listError = SyncError.unavailable
        await model.reload()
        #expect(model.files == .failed(SyncError.unavailable.localizedDescription))
    }

    @Test func selectingLoadsTheComparisonForThatBackup() async {
        let fakes = Fakes([file("~/.zshrc", "a", "b")])
        fakes.loadResults["~/.zshrc/b"] = .success(versions("now\n", "old\n"))
        let model = await ready(fakes, selecting: select("~/.zshrc", "b"))
        #expect(model.comparison?.backup.name == "b")
        #expect(model.comparison?.versions == versions("now\n", "old\n"))
        #expect(model.canRestore)
    }

    @Test func theSameBackupNameInAnotherFileIsAnotherSelection() async {
        let fakes = Fakes([file("~/.a", "x"), file("~/.b", "x")])
        fakes.loadResults["~/.a/x"] = .success(versions("1", "2"))
        fakes.loadResults["~/.b/x"] = .success(versions("3", "4"))
        let model = await ready(fakes, selecting: select("~/.a", "x"))
        await model.select(select("~/.b", "x")).value
        #expect(model.comparison?.path == "~/.b")
        #expect(model.comparison?.versions == versions("3", "4"))
    }

    @Test func restoreIsOffUntilAComparisonIsLoadedAndWhenNothingWouldChange() async {
        let fakes = Fakes([file("~/.zshrc", "a")])
        fakes.loadResults["~/.zshrc/a"] = .success(versions("same\n", "same\n"))
        let model = await ready(fakes)
        #expect(!model.canRestore)
        await model.select(select("~/.zshrc", "a")).value
        #expect(model.comparison?.isCurrent == true)
        #expect(!model.canRestore)
        await model.restoreSelected()
        #expect(fakes.restored.isEmpty)
    }

    @Test func aMissingCurrentFileCanBeRestored() async {
        let fakes = Fakes([file("~/.zshrc", "a")])
        fakes.loadResults["~/.zshrc/a"] = .success(versions(nil, "old\n"))
        let model = await ready(fakes, selecting: select("~/.zshrc", "a"))
        #expect(model.canRestore)
    }

    @Test func aFailedReadOfTheBackupCannotBeRestored() async {
        let fakes = Fakes([file("~/.zshrc", "a")])
        let model = await ready(fakes, selecting: select("~/.zshrc", "a"))
        #expect(model.detail == .failed(SyncError.unavailable.localizedDescription))
        #expect(!model.canRestore)
    }

    @Test func restoringPassesWhatWasShownThenReloadsAndSyncs() async {
        let fakes = Fakes([file("~/.zshrc", "a")])
        let shown = versions("now\n", "old\n")
        fakes.loadResults["~/.zshrc/a"] = .success(shown)
        fakes.onRestore = {
            fakes.files = [self.file("~/.zshrc", "a", "b")]
            fakes.loadResults["~/.zshrc/a"] = .success(self.versions("old\n", "old\n"))
        }
        let model = await ready(fakes, selecting: select("~/.zshrc", "a"))
        await model.restoreSelected()
        #expect(fakes.restored.count == 1)
        #expect(fakes.restored[0].0 == "~/.zshrc" && fakes.restored[0].1.name == "a" && fakes.restored[0].2 == shown)
        #expect(fakes.didRestore == 1)
        #expect(model.files == .loaded(fakes.files))
        #expect(model.comparison?.isCurrent == true)
        #expect(model.message == .init(text: "Restored.", isError: false))
        #expect(!model.isRestoring)
    }

    @Test func theRestoredMessageSurvivesReloadsButNotAnotherSelection() async {
        let fakes = Fakes([file("~/.zshrc", "a", "b")])
        fakes.loadResults["~/.zshrc/a"] = .success(versions("now", "old"))
        fakes.loadResults["~/.zshrc/b"] = .success(versions("now", "older"))
        let model = await ready(fakes, selecting: select("~/.zshrc", "a"))
        await model.restoreSelected()
        fakes.loadResults["~/.zshrc/a"] = .success(versions("old", "old"))
        await model.reload()
        await model.reload()
        #expect(model.message?.text == "Restored.")
        await model.select(select("~/.zshrc", "b")).value
        #expect(model.message == nil)
    }

    @Test func aChangedFileReloadsAndSaysSo() async {
        let fakes = Fakes([file("~/.zshrc", "a")])
        fakes.loadResults["~/.zshrc/a"] = .success(versions("now", "old"))
        fakes.restoreResults = [SyncError.changedSinceShown]
        let model = await ready(fakes, selecting: select("~/.zshrc", "a"))
        fakes.loadResults["~/.zshrc/a"] = .success(versions("edited", "old"))
        await model.restoreSelected()
        #expect(model.comparison?.versions == versions("edited", "old"))
        #expect(model.message?.text.contains("changed") == true)
        #expect(model.message?.isError == true)
        #expect(fakes.didRestore == 0)
        #expect(model.canRestore)
    }

    @Test func otherErrorsAreShownInline() async {
        let fakes = Fakes([file("~/.zshrc", "a")])
        fakes.loadResults["~/.zshrc/a"] = .success(versions("now", "old"))
        fakes.restoreResults = [SyncError.unavailable]
        let model = await ready(fakes, selecting: select("~/.zshrc", "a"))
        await model.restoreSelected()
        #expect(model.message == .init(text: SyncError.unavailable.localizedDescription, isError: true))
        #expect(fakes.didRestore == 0)
        #expect(model.canRestore)
    }

    @Test func aSelectedBackupThatIsGoneIsClearedWithoutAnError() async {
        let fakes = Fakes([file("~/.zshrc", "a")])
        fakes.loadResults["~/.zshrc/a"] = .success(versions("now", "old"))
        let model = await ready(fakes, selecting: select("~/.zshrc", "a"))
        fakes.files = [file("~/.zshrc", "b")]
        await model.reload()
        #expect(model.selection == nil)
        #expect(model.detail == .none)
        #expect(model.message == nil)
        #expect(!model.canRestore)
    }

    @Test func anUnchangedReloadKeepsTheSelectionAndComparison() async {
        let fakes = Fakes([file("~/.zshrc", "a")])
        fakes.loadResults["~/.zshrc/a"] = .success(versions("now", "old"))
        let model = await ready(fakes, selecting: select("~/.zshrc", "a"))
        let before = model.detail
        await model.reload()
        #expect(model.selection == select("~/.zshrc", "a"))
        #expect(model.detail == before)
        #expect(model.comparison != nil)
    }

    @Test func aSlowLoadForAnotherSelectionNeverShowsOrRestores() async {
        let fakes = Fakes([file("~/.zshrc", "a", "b")])
        var releaseSlow: CheckedContinuation<Void, Never>?
        var calls = 0
        let slow = versions("now", "slow")
        let fast = versions("now", "fast")
        let model = BackupsModel(
            list: { fakes.files },
            load: { _, backup in
                calls += 1
                if backup.name == "a" {
                    await withCheckedContinuation { releaseSlow = $0 }
                    return slow
                }
                return fast
            },
            restore: { _, backup, shown in fakes.restored.append(("", backup, shown)) },
            didRestore: {})
        await model.reload()
        let first = model.select(select("~/.zshrc", "a"))
        while releaseSlow == nil { await Task.yield() }
        #expect(model.comparison == nil)
        #expect(!model.canRestore)
        await model.select(select("~/.zshrc", "b")).value
        releaseSlow?.resume()
        await first.value
        #expect(model.comparison?.versions == fast)
        await model.restoreSelected()
        #expect(fakes.restored.count == 1)
        #expect(fakes.restored[0].1.name == "b" && fakes.restored[0].2 == fast)
    }

    @Test func aReloadDoesNotRunOverARestore() async {
        let fakes = Fakes([file("~/.zshrc", "a")])
        fakes.loadResults["~/.zshrc/a"] = .success(versions("now", "old"))
        var releaseRestore: CheckedContinuation<Void, Never>?
        var listCalls = 0
        let model = BackupsModel(
            list: { listCalls += 1; return fakes.files },
            load: { _, _ in versions("now", "old") },
            restore: { _, _, _ in await withCheckedContinuation { releaseRestore = $0 } },
            didRestore: {})
        await model.reload()
        await model.select(select("~/.zshrc", "a")).value
        let restoring = Task { await model.restoreSelected() }
        while releaseRestore == nil { await Task.yield() }
        #expect(model.isRestoring && !model.canRestore)
        let before = listCalls
        await model.reload()
        #expect(listCalls == before)
        model.select(nil)
        #expect(model.selection != nil)
        releaseRestore?.resume()
        await restoring.value
        #expect(!model.isRestoring)
    }

    @Test func anOlderListNeverOverwritesANewerOne() async {
        var releaseSlow: CheckedContinuation<Void, Never>?
        var calls = 0
        let old = [file("~/.old", "a")]
        let new = [file("~/.new", "a")]
        let model = BackupsModel(
            list: {
                calls += 1
                if calls == 1 {
                    await withCheckedContinuation { releaseSlow = $0 }
                    return old
                }
                return new
            },
            load: { _, _ in versions("", "") }, restore: { _, _, _ in }, didRestore: {})
        let first = Task { await model.reload() }
        while releaseSlow == nil { await Task.yield() }
        await model.reload()
        releaseSlow?.resume()
        await first.value
        #expect(model.files == .loaded(new))
    }
}
