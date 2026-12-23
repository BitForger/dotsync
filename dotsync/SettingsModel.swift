//
//  SettingsModel.swift
//  dotsync
//
//  The file list and sync interval shown in Settings. No UI, so it can be tested.
//

import Foundation
import Observation

@MainActor @Observable
final class SettingsModel {
    /// Whether the shared settings can be shown and changed.
    nonisolated enum Availability: Equatable {
        case ready, iCloudOff, notSetUp, downloading, unreadable
    }

    nonisolated struct Row: Identifiable, Equatable {
        let path: String
        let status: FileStatus
        var id: String { path }
    }

    /// What the app does on behalf of the window.
    struct Actions {
        /// The settings were changed here, so sync with the new ones.
        var settingsChanged: () -> Void = {}
        var syncNow: () -> Void = {}
        var reviewConflict: (String) -> Void = { _ in }
        var setUp: () -> Void = {}
    }

    private struct Removal {
        let entries: [(index: Int, path: String)]
    }

    static let intervals = [1, 5, 15, 30, 60]

    private(set) var availability = Availability.ready
    private(set) var files: [String] = []
    private(set) var intervalMinutes = 5
    private(set) var lastResult: SyncResult?
    private(set) var lastSyncDate: Date?
    var selection: Set<String> = []
    /// Shown in an alert.
    var errorMessage: String?
    private var removal: Removal?

    let actions: Actions
    private let configURL: URL
    private let localConfigURL: URL
    private let home: String

    init(actions: Actions? = nil, configURL: URL? = nil, localConfigURL: URL? = nil, home: String? = nil) {
        self.actions = actions ?? Actions()
        self.configURL = configURL ?? SyncConfig.configURL
        self.localConfigURL = localConfigURL ?? SyncConfig.localConfigURL
        self.home = home ?? Locations.current.home.path
        reload()
    }

    var isEditable: Bool { availability == .ready }

    var rows: [Row] {
        // A list edited by hand can repeat a path; rows need unique ones.
        var seen: Set<String> = []
        return files.filter { seen.insert($0).inserted }
            .map { Row(path: $0, status: FileStatus(of: $0, in: lastResult)) }
    }

    /// Includes an interval set by hand, so the picker always shows the real one.
    var intervalChoices: [Int] { Set(Self.intervals + [intervalMinutes]).sorted() }

    /// "~/.zshrc" or "3 files", while the last removal can be undone.
    var removedDescription: String? {
        guard let paths = removal?.entries.map(\.path), let first = paths.first else { return nil }
        return paths.count == 1 ? first : "\(paths.count) files"
    }

    // MARK: - Reading

    /// Shows what is stored now; it may have changed on another Mac.
    func reload() {
        _ = readConfig()
    }

    func syncFinished(_ result: SyncResult?, at date: Date?) {
        lastResult = result
        lastSyncDate = date
        reload()
    }

    /// nil when the stored settings can't be edited; what is read then is only a stand-in.
    private func readConfig() -> SyncConfig? {
        guard SyncConfig.isCloudAvailable(for: configURL) else {
            show(nil, .iCloudOff)
            return nil
        }
        let (config, status) = SyncConfig.read(configURL: configURL, localConfigURL: localConfigURL)
        switch status {
        case .ok:
            show(config, .ready)
            return config
        case .absent: show(nil, .notSetUp)
        case .pending: show(nil, .downloading)
        case .unreadable: show(nil, .unreadable)
        }
        return nil
    }

    private func show(_ config: SyncConfig?, _ availability: Availability) {
        self.availability = availability
        files = config?.filesToSync ?? []
        if let config { intervalMinutes = max(config.syncIntervalMinutes, 1) }
        selection.formIntersection(files)
    }

    // MARK: - Editing

    /// Adds a typed path. Returns why it couldn't, or nil.
    func add(_ input: String) -> String? {
        guard var config = readConfig() else { return Self.saveFailure }
        switch PathValidation.adding(input, to: config.filesToSync, home: home) {
        case .success(let files):
            config.filesToSync = files
            return save(config) ? nil : Self.saveFailure
        case .failure(let rejection):
            return rejection.message
        }
    }

    /// Adds files picked in a panel or dropped on the list.
    func addPicked(_ paths: [String]) {
        guard var config = readConfig() else { return }
        let (files, rejected) = PathValidation.addingPicked(paths, to: config.filesToSync, home: home)
        if files != config.filesToSync {
            config.filesToSync = files
            guard save(config) else {
                errorMessage = Self.saveFailure
                return
            }
        }
        if !rejected.isEmpty {
            errorMessage = rejected.map { "\($0.path): \($0.reason.message)" }.joined(separator: "\n")
        }
    }

    /// Returns whether anything was removed.
    @discardableResult
    func remove(_ paths: Set<String>) -> Bool {
        guard var config = readConfig() else { return false }
        let entries = config.filesToSync.enumerated()
            .filter { paths.contains($0.element) }
            .map { (index: $0.offset, path: $0.element) }
        guard !entries.isEmpty else { return false }
        config.filesToSync.removeAll { paths.contains($0) }
        guard save(config) else {
            errorMessage = Self.saveFailure
            return false
        }
        removal = Removal(entries: entries)
        return true
    }

    /// Puts the last removed files back where they were, keeping any other change made since.
    func undoRemoval() {
        guard let removal, var config = readConfig() else { return }
        for entry in removal.entries {
            let others = config.filesToSync
            // Skips a file that was added again in the meantime, in any spelling.
            if case .failure(.duplicate) = PathValidation.adding(entry.path, to: others, home: home) { continue }
            config.filesToSync.insert(entry.path, at: min(entry.index, others.count))
        }
        if save(config) {
            self.removal = nil
        } else {
            errorMessage = Self.saveFailure
        }
    }

    func resetFiles() {
        guard var config = readConfig() else { return }
        config.filesToSync = SyncConfig.defaultFiles
        if save(config) {
            removal = nil
        } else {
            errorMessage = Self.saveFailure
        }
    }

    func setInterval(_ minutes: Int) {
        guard minutes != intervalMinutes, var config = readConfig() else { return }
        config.syncIntervalMinutes = minutes
        if !save(config) { errorMessage = Self.saveFailure }
    }

    private static let saveFailure = "The change couldn\u{2019}t be saved. Check that iCloud Drive is turned on, then try again."

    private func save(_ config: SyncConfig) -> Bool {
        let saved = config.save(to: configURL)
        reload()
        if saved { actions.settingsChanged() }
        return saved
    }
}
