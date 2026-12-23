//
//  SyncConfig.swift
//  dotsync
//
//  Created by Noah on 2/27/26.
//


import Foundation

nonisolated struct SyncConfig: Sendable {
    var filesToSync: [String]
    var syncIntervalMinutes: Int

    static let defaultFiles = [
        "~/.zshrc",
        "~/.zprofile",
        "~/.gitconfig",
        "~/.vimrc",
        "~/.ssh/config"
    ]

    static var configURL: URL {
        Locations.current.cloud.appendingPathComponent(".dotsync/config.json")
    }

    static var localConfigURL: URL {
        Locations.current.support.appendingPathComponent("config.json")
    }

    /// Whether the returned config is the real one (`ok`) or a stand-in that must not be synced or saved.
    enum Status: Equatable {
        case ok
        /// There is no config anywhere. It may still be on its way from another Mac.
        case absent
        case pending(URL)
        case unreadable(URL)
    }

    /// Loads the config. `configURL`/`localConfigURL` default to the real iCloud / Application Support
    /// locations; tests inject temp URLs. Never creates directories.
    static func load(configURL: URL? = nil, localConfigURL: URL? = nil) -> SyncConfig {
        read(configURL: configURL, localConfigURL: localConfigURL).config
    }

    static func read(configURL: URL? = nil, localConfigURL: URL? = nil) -> (config: SyncConfig, status: Status) {
        let url = configURL ?? SyncConfig.configURL
        let local = Slot(localConfigURL ?? SyncConfig.localConfigURL)
        let standIn = local.config ?? SyncConfig(filesToSync: defaultFiles, syncIntervalMinutes: 5)

        switch Slot(url) {
        case .decoded(let config, _):
            return (config, .ok)
        case .pending:
            return (standIn, .pending(url))
        case .unreadable:
            return (standIn, .unreadable(url))
        case .absent:
            break
        }

        // Old flat layout: <cloud>/config.json. Copied, never removed.
        if let legacy = legacyCloudURL(for: url) {
            switch Slot(legacy) {
            case .decoded(let config, let data):
                write(data, ifDirectoryExistsFor: url)
                return (config, .ok)
            case .pending:
                return (standIn, .pending(legacy))
            case .unreadable:
                return (standIn, .unreadable(legacy))
            case .absent:
                break
            }
        }

        // A config from a version that only stored it on this Mac.
        if let config = local.config {
            if let data = try? JSONEncoder().encode(config) {
                write(data, ifDirectoryExistsFor: url)
            }
            return (config, .ok)
        }

        return (standIn, .absent)
    }

    /// Returns false, leaving the disk untouched, if iCloud Drive is off or the existing config
    /// is unreadable or not downloaded.
    @discardableResult
    func save(to url: URL? = nil) -> Bool {
        let url = url ?? SyncConfig.configURL
        guard SyncConfig.isCloudAvailable(for: url) else { return false }

        switch Slot(url) {
        case .pending, .unreadable:
            return false
        case .absent:
            // Creating the new file now would hide an old config that has not arrived yet.
            if let legacy = SyncConfig.legacyCloudURL(for: url), case .pending = Slot(legacy) { return false }
        case .decoded:
            break
        }

        do {
            let data = try JSONEncoder().encode(self)
            try FileOps.write(data, to: url.path, mode: FileOps.mode(url.path) ?? 0o644)
            return true
        } catch {
            print("Could not save config: \(error.localizedDescription)")
            return false
        }
    }

    private static func write(_ data: Data, ifDirectoryExistsFor url: URL) {
        guard FileOps.isDirectory(url.deletingLastPathComponent().path) else { return }
        try? FileOps.write(data, to: url.path, mode: 0o644)
    }

    /// False when iCloud Drive (the folder that holds ours) is missing.
    static func isCloudAvailable(for configURL: URL) -> Bool {
        FileOps.isDirectory(cloudFolder(of: configURL).deletingLastPathComponent().path)
    }

    private static func cloudFolder(of configURL: URL) -> URL {
        let parent = configURL.deletingLastPathComponent()
        return parent.lastPathComponent == ".dotsync" ? parent.deletingLastPathComponent() : parent
    }

    private static func legacyCloudURL(for configURL: URL) -> URL? {
        guard configURL.deletingLastPathComponent().lastPathComponent == ".dotsync" else { return nil }
        let legacy = cloudFolder(of: configURL).appendingPathComponent("config.json")
        // Never follow a symlink found in the cloud folder.
        return (try? FileOps.type(legacy.path)) == .typeSymbolicLink ? nil : legacy
    }

    private enum Slot {
        case absent
        case pending
        case unreadable
        case decoded(SyncConfig, Data)

        init(_ url: URL) {
            if FileOps.isAwaitingDownload(url.path) {
                FileOps.requestDownload(url.path)
                self = .pending
                return
            }
            do {
                switch try FileOps.type(url.path) {
                case nil:
                    self = .absent
                case .typeRegular?:
                    let data = try Data(contentsOf: url)
                    self = .decoded(try JSONDecoder().decode(SyncConfig.self, from: data), data)
                default:
                    self = .unreadable
                }
            } catch {
                self = .unreadable
            }
        }

        var config: SyncConfig? {
            if case .decoded(let config, _) = self { return config }
            return nil
        }
    }
}

// MARK: - Codable

nonisolated extension SyncConfig: Codable {}
