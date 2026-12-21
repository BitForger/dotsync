import Foundation
import Testing
@testable import dotsync

extension Tag {
    @Tag static var knownBug: Self
}

/// A throwaway directory tree. Nothing in the tests touches the real home dir or iCloud.
///
/// root/
///   cloud/            injected "iCloud DotSync" folder (also holds config.json)
///   local/            where "dotfiles" live
///   appsupport/       injected local (legacy) config location
final class Sandbox {
    let root: URL
    let cloud: URL
    let local: URL
    let configURL: URL
    let localConfigURL: URL
    private let fm = FileManager.default

    init() throws {
        root = fm.temporaryDirectory
            .appendingPathComponent("dotsync-tests-\(UUID().uuidString)", isDirectory: true)
            .resolvingSymlinksInPath()
        cloud = root.appendingPathComponent("cloud", isDirectory: true)
        local = root.appendingPathComponent("local", isDirectory: true)
        configURL = cloud.appendingPathComponent("config.json")
        localConfigURL = root.appendingPathComponent("appsupport/config.json")
        for dir in [cloud, local, localConfigURL.deletingLastPathComponent()] {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        precondition(root.path.hasPrefix(fm.temporaryDirectory.resolvingSymlinksInPath().path))
    }

    deinit { try? fm.removeItem(at: root) }

    func localFile(_ name: String) -> URL { local.appendingPathComponent(name) }
    func cloudFile(_ name: String) -> URL { cloud.appendingPathComponent(name) }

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
    func mtime(_ url: URL) -> Date? { try? fm.attributesOfItem(atPath: url.path)[.modificationDate] as? Date }

    func isSymlink(_ url: URL) -> Bool {
        (try? fm.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == .typeSymbolicLink
    }

    func cloudContents() -> [String] {
        ((try? fm.contentsOfDirectory(atPath: cloud.path)) ?? []).sorted()
    }

    /// Saves a config listing `paths` and returns a manager wired to this sandbox.
    func manager(syncing paths: [URL]) -> SyncManager {
        SyncConfig(filesToSync: paths.map(\.path), syncIntervalMinutes: 5).save(to: configURL)
        return SyncManager(cloudBaseURL: cloud, configURL: configURL,
                           localConfigURL: localConfigURL, notificationsEnabled: false)
    }
}

let old = Date(timeIntervalSince1970: 1_700_000_000)
let newer = Date(timeIntervalSince1970: 1_700_100_000)
