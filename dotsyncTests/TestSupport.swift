import Foundation
import Testing
@testable import dotsync

extension Tag {
    @Tag static var regression: Self
}

/// A throwaway directory tree. Nothing in the tests touches the real home dir or iCloud.
///
/// root/                 stands in for CloudDocs' parent of `cloud`
///   cloud/              injected "iCloud DotSync" folder
///     .dotsync/         app config
///     files/            synced copies
///   home/               injected home directory, where "dotfiles" live
///   appsupport/         injected legacy config, state file and backups
final class Sandbox {
    let root: URL
    let cloud: URL
    let local: URL
    let configURL: URL
    let localConfigURL: URL
    let stateURL: URL
    let backupsURL: URL
    private let fm = FileManager.default

    init() throws {
        root = fm.temporaryDirectory
            .appendingPathComponent("dotsync-tests-\(UUID().uuidString)", isDirectory: true)
            .resolvingSymlinksInPath()
        cloud = root.appendingPathComponent("cloud", isDirectory: true)
        local = root.appendingPathComponent("home", isDirectory: true)
        configURL = cloud.appendingPathComponent(".dotsync/config.json")
        localConfigURL = root.appendingPathComponent("appsupport/config.json")
        stateURL = root.appendingPathComponent("appsupport/state.json")
        backupsURL = root.appendingPathComponent("appsupport/backups", isDirectory: true)
        for dir in [configURL.deletingLastPathComponent(), local, localConfigURL.deletingLastPathComponent()] {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        precondition(root.path.hasPrefix(fm.temporaryDirectory.resolvingSymlinksInPath().path))
    }

    deinit { try? fm.removeItem(at: root) }

    func localFile(_ name: String) -> URL { local.appendingPathComponent(name) }
    /// The synced copy of the home-relative path `name`.
    func cloudFile(_ name: String) -> URL { cloud.appendingPathComponent("files").appendingPathComponent(name) }
    /// A file in the old flat layout.
    func legacyFile(_ name: String) -> URL { cloud.appendingPathComponent(name) }

    /// Writes a file (creating parents) and optionally sets its mtime.
    @discardableResult
    func write(_ url: URL, _ content: String, mtime: Date? = nil) throws -> URL {
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try content.write(to: url, atomically: false, encoding: .utf8)
        if let mtime { try fm.setAttributes([.modificationDate: mtime], ofItemAtPath: url.path) }
        return url
    }

    func read(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }
    func exists(_ url: URL) -> Bool { fm.fileExists(atPath: url.path) }

    func mode(_ url: URL) -> Int? { (try? fm.attributesOfItem(atPath: url.path)[.posixPermissions]) as? Int }
    func chmod(_ url: URL, _ mode: Int) throws {
        try fm.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
    }

    func symlink(_ link: URL, to target: URL) throws {
        try fm.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: link, withDestinationURL: target)
    }

    func isSymlink(_ url: URL) -> Bool {
        (try? fm.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == .typeSymbolicLink
    }

    /// Contents of the backups of the home-relative path `name`, oldest first.
    func backups(_ name: String) -> [String] {
        let dir = backupsURL.appendingPathComponent(name)
        return ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).sorted()
            .compactMap { read(dir.appendingPathComponent($0)) }
    }

    /// Every file under root, for checking that nothing stray was left behind.
    func allFiles() -> [String] {
        (fm.enumerator(atPath: root.path)?.allObjects as? [String] ?? []).sorted()
    }

    /// Saves a config listing `paths` and returns a manager wired to this sandbox.
    func manager(syncing paths: [URL]) -> SyncManager {
        manager(syncingPaths: paths.map(\.path))
    }

    func manager(syncingPaths paths: [String],
                 notify: (@Sendable (String) async -> Void)? = nil) -> SyncManager {
        SyncConfig(filesToSync: paths, syncIntervalMinutes: 5).save(to: configURL)
        return bareManager(notify: notify)
    }

    /// A manager that leaves the config on disk as it is.
    func bareManager(cloud: URL? = nil, notify: (@Sendable (String) async -> Void)? = nil) -> SyncManager {
        SyncManager(cloudBaseURL: cloud ?? self.cloud,
                    configURL: cloud == nil ? configURL : nil,
                    localConfigURL: localConfigURL, notificationsEnabled: false,
                    homeURL: local, stateURL: stateURL, backupsURL: backupsURL, notify: notify)
    }
}

let old = Date(timeIntervalSince1970: 1_700_000_000)
let newer = Date(timeIntervalSince1970: 1_700_100_000)
