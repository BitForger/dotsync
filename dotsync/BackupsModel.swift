//
//  BackupsModel.swift
//  dotsync
//
//  What the backups window shows and when Restore works. No UI, so it can be tested.
//

import Foundation
import Observation

@MainActor @Observable
final class BackupsModel {
    /// Backup names are unique only per file, so both are needed.
    nonisolated struct Selection: Hashable {
        let path: String
        let backupName: String
    }

    /// A backup next to the current file, tied to the file and backup it was read for.
    nonisolated struct Comparison: Equatable {
        let path: String
        let backup: Backup
        let versions: BackupVersions
        let diff: Result<LineDiff, LineDiff.Unavailable>

        var selection: Selection { Selection(path: path, backupName: backup.name) }
        /// Restoring would change nothing.
        var isCurrent: Bool { versions.current == versions.backup }
    }

    enum Files: Equatable {
        case loading
        case failed(String)
        case loaded([BackedUpFile])
    }

    enum Detail: Equatable {
        case none
        case loading
        case failed(String)
        case loaded(Comparison)
    }

    nonisolated struct Message: Equatable {
        let text: String
        let isError: Bool
    }

    private(set) var files: Files = .loading
    private(set) var selection: Selection?
    private(set) var detail: Detail = .none
    private(set) var isRestoring = false
    /// Shown inline by the button. Reloads leave it alone; choosing another backup clears it.
    private(set) var message: Message?

    private let list: () async throws -> [BackedUpFile]
    private let load: (String, Backup) async throws -> BackupVersions
    private let restore: (String, Backup, BackupVersions) async throws -> Void
    /// Called after a restore: the other Macs should get the file.
    private let didRestore: () -> Void
    private var filesGeneration = 0
    private var detailGeneration = 0

    init(list: @escaping () async throws -> [BackedUpFile],
         load: @escaping (String, Backup) async throws -> BackupVersions,
         restore: @escaping (String, Backup, BackupVersions) async throws -> Void,
         didRestore: @escaping () -> Void) {
        self.list = list
        self.load = load
        self.restore = restore
        self.didRestore = didRestore
    }

    var comparison: Comparison? {
        if case .loaded(let comparison) = detail, comparison.selection == selection { comparison } else { nil }
    }

    var selectedFile: BackedUpFile? {
        guard case .loaded(let files) = files else { return nil }
        return files.first { $0.path == selection?.path }
    }

    var canRestore: Bool { comparison != nil && comparison?.isCurrent == false && !isRestoring }

    /// Chooses a backup and reads it. The returned task finishes when the comparison is shown.
    @discardableResult
    func select(_ next: Selection?) -> Task<Void, Never> {
        // The restore is about the one on screen.
        guard next != selection, !isRestoring else { return Task {} }
        selection = next
        message = nil
        detailGeneration += 1
        guard next != nil else {
            detail = .none
            return Task {}
        }
        // Never keep showing the previous backup under a new selection.
        detail = .loading
        return Task { await loadDetail() }
    }

    /// Reads the list and the comparison again. A slower, older read never overwrites
    /// a newer one, an unchanged result leaves the view alone, and a restore is not interrupted.
    func reload() async {
        guard !isRestoring else { return }
        filesGeneration += 1
        let mine = filesGeneration
        let next: Files
        do {
            next = .loaded(try await list())
        } catch {
            next = .failed(error.localizedDescription)
        }
        guard mine == filesGeneration, !isRestoring else { return }
        if next != files { files = next }
        if case .loaded(let all) = next {
            // Only 20 backups are kept per file, so the selected one can be dropped.
            if let selection, !all.contains(where: { $0.path == selection.path && $0.backups.contains { $0.name == selection.backupName } }) {
                self.selection = nil
                detailGeneration += 1
                detail = .none
            }
        } else if selection != nil {
            selection = nil
            detailGeneration += 1
            detail = .none
        }
        await loadDetail()
    }

    private func loadDetail() async {
        guard let wanted = selection, let backup = selectedFile?.backups.first(where: { $0.name == wanted.backupName }) else { return }
        detailGeneration += 1
        let mine = detailGeneration
        let next: Detail
        do {
            let versions = try await load(wanted.path, backup)
            let (current, saved) = (versions.current, versions.backup)
            let diff = await Task.detached { LineDiff.compare(left: current, right: saved) }.value
            next = .loaded(Comparison(path: wanted.path, backup: backup, versions: versions, diff: diff))
        } catch {
            next = .failed(error.localizedDescription)
        }
        guard mine == detailGeneration, selection == wanted, !isRestoring else { return }
        if next != detail { detail = next }
    }

    /// Restores exactly what is on screen.
    func restoreSelected() async {
        guard canRestore, let shown = comparison else { return }
        isRestoring = true
        message = nil
        // Whatever is still loading predates this restore.
        filesGeneration += 1
        detailGeneration += 1
        do {
            try await restore(shown.path, shown.backup, shown.versions)
            isRestoring = false
            message = Message(text: "Restored.", isError: false)
            await reload()
            didRestore()
        } catch SyncError.changedSinceShown {
            isRestoring = false
            await reload()
            if case .failed = files {} else {
                message = Message(text: "The file changed, so the view was updated. Check it and restore again.", isError: true)
            }
        } catch {
            isRestoring = false
            message = Message(text: error.localizedDescription, isError: true)
        }
    }
}
