//
//  SyncManager.swift
//  dotsync
//
//  Created by Noah on 2/27/26.
//

import CryptoKit
import Foundation
import UserNotifications

nonisolated enum SyncSide: String, Sendable {
    case local, cloud
}

/// `<yyyyMMdd-HHmmss.SSS in UTC>-<3 digit sequence>-<local|cloud>`; sorts oldest first.
nonisolated enum BackupName {
    private static var pattern: Regex<(Substring, Substring, Substring)> {
        #/([0-9]{8}-[0-9]{6}\.[0-9]{3})-[0-9]{3}-(local|cloud)/#
    }

    static func formatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyyMMdd-HHmmss.SSS"
        return formatter
    }

    /// nil unless `name` is exactly a backup name.
    static func parse(_ name: String, using formatter: DateFormatter = formatter()) -> Backup? {
        guard let match = name.wholeMatch(of: pattern),
              let date = formatter.date(from: String(match.1)),
              let side = SyncSide(rawValue: String(match.2)) else { return nil }
        return Backup(name: name, date: date, side: side)
    }
}

actor SyncManager {
    static let backupsKeptPerFile = 20
    /// Stands in for a state hash after a restore: equal to no content, so differing sides conflict.
    private static let restoredMarker = "restored"

    var iCloudContainerURL: URL?
    private(set) var lastResult: SyncResult?
    private(set) var lastSyncDate: Date?
    /// From the last config that could be read.
    private(set) var syncIntervalMinutes = 5

    private let cloudURL: URL
    private let homeURL: URL
    /// In test mode, files outside the pretend home are refused so real ones can't be touched.
    private let confinedToHome: Bool
    private let configURL: URL
    private let localConfigURL: URL
    private let stateURL: URL
    private let backupsURL: URL
    private let notify: @Sendable (String) async -> Void

    private var running: Task<SyncResult, Never>?
    private var runID = 0
    private var reportRequested = false
    private var hasCompletedFirstSync = false
    private var reportedProblems: String?

    /// All parameters default to the real locations; tests inject temp directories.
    /// Everything not given is derived from `homeURL` (and the config from `cloudBaseURL`).
    init(cloudBaseURL: URL? = nil,
         configURL: URL? = nil,
         localConfigURL: URL? = nil,
         notificationsEnabled: Bool = true,
         homeURL: URL? = nil,
         stateURL: URL? = nil,
         backupsURL: URL? = nil,
         confinedToHome: Bool? = nil,
         notify: (@Sendable (String) async -> Void)? = nil) {
        let locations = Locations.current
        let home = homeURL ?? locations.home
        let support = home.appendingPathComponent("Library/Application Support/DotSync")
        let cloud = cloudBaseURL
            ?? (homeURL == nil
                ? locations.cloud
                : home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/DotSync"))
        self.confinedToHome = confinedToHome ?? locations.isTestMode

        self.homeURL = home
        self.cloudURL = cloud
        self.iCloudContainerURL = cloud
        self.configURL = configURL ?? cloud.appendingPathComponent(".dotsync/config.json")
        self.localConfigURL = localConfigURL ?? support.appendingPathComponent("config.json")
        self.stateURL = stateURL ?? support.appendingPathComponent("state.json")
        self.backupsURL = backupsURL ?? support.appendingPathComponent("backups")
        self.notify = notify ?? { body in
            if notificationsEnabled { await SyncManager.postNotification(body: body) }
        }
    }

    // MARK: - Setup

    /// The user says no other Mac has DotSync: writes the default settings, unless some
    /// have arrived in the meantime. Returns false if they can't be written yet.
    func setUpAsFirstMac() -> Bool {
        // A run still in flight saw no settings; the next sync must not join it.
        defer { running = nil }
        guard isAvailable else { return false }
        let (config, status) = SyncConfig.read(configURL: configURL, localConfigURL: localConfigURL)
        switch status {
        case .ok: return true
        case .absent: return config.save(to: configURL)
        case .pending, .unreadable: return false
        }
    }

    /// The settings were edited. A run still sending its notification predates that; the next sync must not join it.
    func settingsDidChange() {
        running = nil
    }

    // MARK: - Sync

    /// Calls made while a sync is running share its result. A run sends at most one
    /// notification; with `reportingResult` (the user asked) it always sends one.
    @discardableResult
    func sync(reportingResult: Bool = false) async -> SyncResult {
        if reportingResult { reportRequested = true }
        if let running { return await running.value }
        runID += 1
        let id = runID
        let task = Task {
            let result = self.syncAllFiles()
            self.lastResult = result
            self.lastSyncDate = Date()
            if let body = self.notificationBody(for: result) {
                await self.notify(body)
            }
            if id == self.runID {
                self.running = nil
                // A request that arrived during `notify` was answered by that notification.
                self.reportRequested = false
            }
            return result
        }
        running = task
        return await task.value
    }

    /// Reads both sides of `path` for showing to the user. Changes nothing the user can see.
    func versions(of path: String) throws -> ConflictVersions {
        guard isAvailable else { throw SyncError.unavailable }
        try createCloudFolders()
        let (_, _, pair) = try locate(path, allowCloudSymlink: false)
        return ConflictVersions(path: path,
                                local: try contents(pair.localTarget), cloud: try contents(pair.cloud),
                                localURL: URL(fileURLWithPath: pair.localTarget),
                                cloudURL: URL(fileURLWithPath: pair.cloud))
    }

    /// Settles a conflict: backs up the other side, then replaces it with `side`.
    /// With `shown`, refuses (changing nothing) if either side is no longer what the user saw.
    func resolve(_ path: String, keeping side: SyncSide, expecting shown: ConflictVersions? = nil) throws {
        // A run still sending its notification predates this change; the next sync must not join it.
        defer { running = nil }
        guard isAvailable else { throw SyncError.unavailable }
        try createCloudFolders()

        // Keeping the local version may replace a symlink in the cloud (never follows it).
        let (file, loaded, pair) = try locate(path, allowCloudSymlink: side == .local)
        var state = loaded

        let winner = side == .local ? pair.localTarget : pair.cloud
        let kept: Data?
        if let shown {
            // The bytes compared are the bytes written.
            let local = try contents(pair.localTarget)
            let cloud = try contents(pair.cloud)
            guard local == shown.local, cloud == shown.cloud else { throw SyncError.changedSinceShown }
            kept = side == .local ? local : cloud
        } else {
            kept = try contents(winner)
        }
        guard let data = kept, !data.isEmpty else { throw SyncError.nothingToKeep }
        let target: SyncSide = side == .local ? .cloud : .local
        try copy(data, from: winner, to: target, at: target == .local ? pair.localTarget : pair.cloud, of: file)

        state[file.relative] = hash(data)
        try saveState(state)
    }

    /// The steps `versions` and `resolve` share, up to both sides being located.
    private func locate(_ path: String, allowCloudSymlink: Bool) throws -> (SyncPath, [String: String], Pair) {
        let file = try SyncPath(path, home: homeURL.path)
        let (config, status) = SyncConfig.read(configURL: configURL, localConfigURL: localConfigURL)
        let state = loadState()
        let pair = try prepare(file,
                               migrate: status == .ok && state[file.relative] == nil
                                   && !ambiguousNames(config.filesToSync).contains(file.name.lowercased()),
                               allowCloudSymlink: allowCloudSymlink)
        guard let pair else { throw SyncError.pending }
        return (file, state, pair)
    }

    // MARK: - Restoring backups

    /// Every file with backups on this Mac, sorted by path. Works without iCloud, creates nothing.
    func backedUpFiles() throws -> [BackedUpFile] {
        guard FileOps.isDirectory(backupsURL.path) else { return [] }
        let (config, status) = SyncConfig.read(configURL: configURL, localConfigURL: localConfigURL)
        let synced = status == .ok
            ? Set(config.filesToSync.compactMap { try? SyncPath($0, home: homeURL.path).relative })
            : []
        let formatter = BackupName.formatter()

        var files: [BackedUpFile] = []
        func walk(_ directory: String, relative: String) throws {
            var backups: [Backup] = []
            for name in try FileManager.default.contentsOfDirectory(atPath: directory) {
                let path = directory + "/" + name
                switch try FileOps.type(path) {
                case .typeDirectory?:
                    try walk(path, relative: relative.isEmpty ? name : relative + "/" + name)
                case .typeRegular?:
                    if !relative.isEmpty, let backup = BackupName.parse(name, using: formatter) { backups.append(backup) }
                default:
                    break
                }
            }
            guard !backups.isEmpty else { return }
            let display = relative.hasPrefix("_root/") ? String(relative.dropFirst("_root".count)) : "~/" + relative
            files.append(BackedUpFile(path: display, isSynced: synced.contains(relative),
                                      backups: backups.sorted { $0.name > $1.name }))
        }
        try walk(backupsURL.path, relative: "")
        return files.sorted { $0.path < $1.path }
    }

    /// Reads a backup and the current file for showing to the user. Changes nothing.
    func versions(of path: String, backup: Backup) throws -> BackupVersions {
        try read(path, backup).2
    }

    /// Puts a backup back on this Mac, backing up the current content first. Refuses
    /// (changing nothing) if either is no longer what the user saw. Works without iCloud.
    func restore(_ path: String, from backup: Backup, expecting shown: BackupVersions) throws {
        // A run still in flight predates this change; the next sync must not join it.
        defer { running = nil }
        let (file, target, versions) = try read(path, backup)
        guard versions == shown else { throw SyncError.changedSinceShown }
        guard versions.current != versions.backup else { return }

        // If the next sync would see only the cloud as changed, it would download over the
        // restore. Saved before writing, so a crash in between can only cause a conflict.
        let previous = loadState()
        var state = previous
        if state[file.relative] == hash(versions.backup) {
            state[file.relative] = Self.restoredMarker
            try saveState(state)
        }
        do {
            try copy(versions.backup, from: backupPath(file, backup), to: .local, at: target, of: file)
        } catch {
            if state != previous { try? saveState(previous) }
            throw error
        }
    }

    private func backupPath(_ file: SyncPath, _ backup: Backup) -> String {
        backupsURL.appendingPathComponent(file.relative).path + "/" + backup.name
    }

    /// The steps `versions(of:backup:)` and `restore` share. Never touches iCloud.
    private func read(_ path: String, _ backup: Backup) throws -> (SyncPath, String, BackupVersions) {
        let file = try SyncPath(path, home: homeURL.path)
        // Only the exact format, so the name cannot reach outside the file's backup folder.
        guard BackupName.parse(backup.name) != nil else { throw SyncError.invalidPath("not a backup name") }
        guard let target = try locateLocal(file) else { throw SyncError.pending }

        let location = backupPath(file, backup)
        guard let type = try FileOps.type(location) else { throw SyncError.backupMissing }
        guard type == .typeRegular else { throw SyncError.invalidPath("not a regular file") }
        let saved = try Data(contentsOf: URL(fileURLWithPath: location))
        guard !saved.isEmpty else { throw SyncError.nothingToKeep }
        return (file, target, BackupVersions(current: try contents(target), backup: saved))
    }

    private func syncAllFiles() -> SyncResult {
        var result = SyncResult()
        guard isAvailable else {
            result.unavailable = true
            return result
        }
        let (config, status) = SyncConfig.read(configURL: configURL, localConfigURL: localConfigURL)
        // A Mac that has never synced writes nothing until there are settings to follow:
        // they may exist on another Mac and not have reached this one yet.
        if status == .absent && !FileManager.default.fileExists(atPath: stateURL.path) {
            result.needsSetup = true
            return result
        }
        do {
            try createCloudFolders()
        } catch {
            result.failed.append(.init(path: cloudURL.path, reason: error.localizedDescription))
            return result
        }
        // Without the real file list, syncing could upload files the user removed from it.
        switch status {
        case .ok:
            syncIntervalMinutes = config.syncIntervalMinutes
        case .absent:
            // This Mac has synced before, so the settings were removed: start them again.
            config.save(to: configURL)
        case .pending(let url):
            result.pending.append(url.path)
            return result
        case .unreadable(let url):
            result.failed.append(.init(path: url.path, reason: "config is unreadable"))
            return result
        }

        let ambiguous = ambiguousNames(config.filesToSync)
        var state = loadState()
        var seen: Set<String> = []

        for path in config.filesToSync {
            do {
                let file = try SyncPath(path, home: homeURL.path)
                guard seen.insert(file.relative).inserted else { continue }
                try syncFile(file, configuredAs: path, ambiguous: ambiguous, state: &state, result: &result)
            } catch {
                print("Sync failed for \(path): \(error.localizedDescription)")
                result.failed.append(.init(path: path, reason: error.localizedDescription))
            }
        }

        do {
            try saveState(state)
        } catch {
            result.failed.append(.init(path: stateURL.path, reason: error.localizedDescription))
        }
        return result
    }

    private func syncFile(_ file: SyncPath, configuredAs path: String, ambiguous: Set<String>,
                          state: inout [String: String], result: inout SyncResult) throws {
        // Once this Mac has synced a file, an old flat copy is stale and must not come back.
        let migrate = state[file.relative] == nil && !ambiguous.contains(file.name.lowercased())
        guard let pair = try prepare(file, migrate: migrate) else {
            result.pending.append(path)
            return
        }
        let local = try contents(pair.localTarget)
        let cloud = try contents(pair.cloud)
        let localHasContent = local?.isEmpty == false
        let cloudHasContent = cloud?.isEmpty == false

        func upload(_ data: Data) throws {
            try copy(data, from: pair.localTarget, to: .cloud, at: pair.cloud, of: file)
            state[file.relative] = hash(data)
            result.uploaded.append(path)
        }
        func download(_ data: Data) throws {
            try copy(data, from: pair.cloud, to: .local, at: pair.localTarget, of: file)
            state[file.relative] = hash(data)
            result.downloaded.append(path)
        }

        // An empty file never replaces one with content.
        if let local, localHasContent, !cloudHasContent {
            try upload(local)
        } else if let cloud, cloudHasContent, !localHasContent {
            try download(cloud)
        } else if let local, let cloud, localHasContent, cloudHasContent {
            let localHash = hash(local)
            let cloudHash = hash(cloud)
            if localHash == cloudHash {
                state[file.relative] = localHash
                result.unchanged.append(path)
            } else if state[file.relative] == cloudHash {
                try upload(local)
            } else if state[file.relative] == localHash {
                try download(cloud)
            } else {
                result.conflicts.append(path)
            }
        } else {
            result.skipped.append(path)
        }
    }

    // MARK: - Files

    private struct Pair {
        /// Where the local content really lives: the end of any symlink chain.
        let localTarget: String
        let cloud: String
    }

    /// Locates both sides, copying over an old flat cloud copy if `migrate`. nil means iCloud
    /// still has to download something (the download has been requested).
    private func prepare(_ file: SyncPath, migrate: Bool, allowCloudSymlink: Bool = false) throws -> Pair? {
        var cloud = cloudURL.appendingPathComponent("files").path
        let parts = file.relative.split(separator: "/")
        for (index, part) in ([""] + parts).enumerated() {
            if !part.isEmpty { cloud += "/" + part }
            if try FileOps.type(cloud) == .typeSymbolicLink, !(allowCloudSymlink && index == parts.count) {
                throw SyncError.cloudSymlink
            }
        }

        guard let localTarget = try locateLocal(file) else { return nil }
        if FileOps.isAwaitingDownload(cloud) {
            FileOps.requestDownload(cloud)
            return nil
        }

        // Old flat layout: <cloud>/<basename>. Copied, never removed.
        if try migrate && FileOps.type(cloud) == nil {
            let legacy = cloudURL.appendingPathComponent(file.name).path
            if FileOps.isAwaitingDownload(legacy) {
                FileOps.requestDownload(legacy)
                return nil
            }
            if try FileOps.type(legacy) == .typeRegular, let data = try contents(legacy), !data.isEmpty {
                try FileOps.write(data, to: cloud, mode: file.isInSSHFolder ? 0o600 : FileOps.mode(legacy) ?? 0o644)
            }
        }
        return Pair(localTarget: localTarget, cloud: cloud)
    }

    /// Where the local content really lives (the end of any symlink chain). nil means iCloud
    /// still has to download it (requested). In test mode, refuses anything outside the home.
    private func locateLocal(_ file: SyncPath) throws -> String? {
        let localTarget = try FileOps.followLinks(file.local)
        if confinedToHome {
            for path in [file.local, localTarget] {
                let inside = path.hasPrefix(homeURL.path + "/") && !path.split(separator: "/").contains("..")
                if !inside { throw SyncError.outsideTestHome }
            }
        }
        if FileOps.isAwaitingDownload(localTarget) {
            FileOps.requestDownload(localTarget)
            return nil
        }
        return localTarget
    }

    /// Basenames that do not identify one file in the old flat layout.
    private func ambiguousNames(_ paths: [String]) -> Set<String> {
        let files = paths.compactMap { try? SyncPath($0, home: homeURL.path) }
        let unique = Dictionary(files.map { ($0.relative, $0.name.lowercased()) }, uniquingKeysWith: { first, _ in first })
        let counts = Dictionary(unique.values.map { ($0, 1) }, uniquingKeysWith: +)
        // The old app config was <cloud>/config.json.
        return Set(counts.filter { $0.value > 1 }.keys).union(["config.json"])
    }

    /// nil if missing. Does not follow symlinks: callers pass resolved paths.
    private func contents(_ path: String) throws -> Data? {
        switch try FileOps.type(path) {
        case nil: return nil
        case .typeRegular?: return try Data(contentsOf: URL(fileURLWithPath: path))
        case .typeDirectory?: throw SyncError.isDirectory
        case .typeSymbolicLink?: throw SyncError.cloudSymlink
        default: throw SyncError.invalidPath("not a regular file")
        }
    }

    /// Backs up whatever `side` holds, then atomically replaces it with `data`.
    private func copy(_ data: Data, from source: String, to side: SyncSide, at destination: String,
                      of file: SyncPath) throws {
        let existingType = try FileOps.type(destination)
        if existingType != .typeSymbolicLink, let old = try contents(destination), !old.isEmpty, old != data {
            try backUp(old, of: file, from: side)
        }

        let sshFolder = homeURL.appendingPathComponent(".ssh").path
        let isSecret = file.isInSSHFolder || destination.hasPrefix(sshFolder + "/")
        if side == .local, destination.hasPrefix(sshFolder + "/"), try FileOps.type(sshFolder) == nil {
            try FileManager.default.createDirectory(atPath: sshFolder, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        }

        let existingMode = existingType == .typeRegular ? FileOps.mode(destination) : nil
        let mode = isSecret ? 0o600 : existingMode ?? FileOps.mode(source) ?? 0o644
        try FileOps.write(data, to: destination, mode: mode)
        print("\(side == .local ? "Downloaded" : "Uploaded"): \(file.local)")
    }

    private func backUp(_ data: Data, of file: SyncPath, from side: SyncSide) throws {
        let fileManager = FileManager.default
        let directory = backupsURL.appendingPathComponent(file.relative).path
        try fileManager.createDirectory(atPath: directory, withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o700])

        let stamp = BackupName.formatter().string(from: Date())

        // Names sort oldest first, including several within one millisecond.
        let existing = try fileManager.contentsOfDirectory(atPath: directory)
        var sequence = 0
        var prefix = ""
        repeat {
            prefix = stamp + String(format: "-%03d-", sequence)
            sequence += 1
        } while existing.contains { $0.hasPrefix(prefix) }
        try FileOps.write(data, to: directory + "/" + prefix + side.rawValue, mode: 0o600)

        let backups = try fileManager.contentsOfDirectory(atPath: directory)
            .filter { BackupName.parse($0) != nil }
            .sorted()
        for name in backups.dropLast(Self.backupsKeptPerFile) {
            try? fileManager.removeItem(atPath: directory + "/" + name)
        }
    }

    // MARK: - Cloud folder and state

    /// False when iCloud Drive (the folder that holds ours) is missing. We never create it.
    private var isAvailable: Bool {
        FileOps.isDirectory(cloudURL.deletingLastPathComponent().path)
    }

    private func createCloudFolders() throws {
        try FileManager.default.createDirectory(at: cloudURL.appendingPathComponent(".dotsync"),
                                                withIntermediateDirectories: true)
    }

    /// Hash of each file's content when this Mac last saw both sides match. A missing or
    /// damaged state file only means differing files are reported as conflicts.
    private func loadState() -> [String: String] {
        guard let data = try? Data(contentsOf: stateURL),
              let state = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return state
    }

    private func saveState(_ state: [String: String]) throws {
        try FileOps.write(try JSONEncoder().encode(state), to: stateURL.path, mode: 0o600)
    }

    private func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Notifications

    private func notificationBody(for result: SyncResult) -> String? {
        let requested = reportRequested
        reportRequested = false

        let problems = result.problemSummary
        let isNewProblem = problems != reportedProblems
        reportedProblems = problems
        let isFirstSuccess = !hasCompletedFirstSync && problems == nil && result.pending.isEmpty
        if isFirstSuccess { hasCompletedFirstSync = true }

        if requested { return result.report }
        // Report a problem when it appears or changes, not on every timer tick.
        if let problems, isNewProblem { return problems }
        if isFirstSuccess { return "Initial sync complete" }
        switch result.downloaded.count {
        case 0: return nil
        case 1: return "Downloaded \(result.downloaded[0])"
        default: return "Downloaded \(result.downloaded.count) files"
        }
    }

    private static func postNotification(body: String) async {
        let content = UNMutableNotificationContent()
        content.title = "DotSync"
        content.body = body
        content.sound = .default

        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }
}
