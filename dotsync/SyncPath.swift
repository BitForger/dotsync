//
//  SyncPath.swift
//  dotsync
//

import Foundation

/// A configured path, resolved to where it lives locally and under `<cloud>/files/`.
nonisolated struct SyncPath {
    let local: String
    /// Relative to home, or "_root/..." for paths outside it.
    let relative: String

    var name: String { (local as NSString).lastPathComponent }
    var isInSSHFolder: Bool { relative.lowercased().hasPrefix(".ssh/") }

    init(_ path: String, home: String) throws {
        guard !path.trimmingCharacters(in: .whitespaces).isEmpty else { throw SyncError.invalidPath("empty path") }
        let expanded = path == "~" || path.hasPrefix("~/") ? home + path.dropFirst() : path
        guard expanded.hasPrefix("/") else { throw SyncError.invalidPath("not an absolute or ~/ path") }

        let parts = expanded.split(separator: "/").map(String.init).filter { $0 != "." }
        guard !parts.contains("..") else { throw SyncError.invalidPath("path contains \"..\"") }
        guard !path.hasSuffix("/"), !parts.isEmpty else { throw SyncError.isDirectory }

        let homeParts = home.split(separator: "/").map(String.init)
        if parts.starts(with: homeParts) {
            let rest = parts.dropFirst(homeParts.count)
            guard let first = rest.first else { throw SyncError.isDirectory }
            // Reserved for paths outside home.
            guard first != "_root" else { throw SyncError.invalidPath("\"_root\" is reserved") }
            relative = rest.joined(separator: "/")
        } else {
            relative = "_root/" + parts.joined(separator: "/")
        }
        local = "/" + parts.joined(separator: "/")
    }
}

nonisolated enum SyncError: LocalizedError, Equatable {
    case invalidPath(String)
    case isDirectory
    case cloudSymlink
    case unavailable
    case pending
    case nothingToKeep
    case outsideTestHome
    case changedSinceShown
    case backupMissing

    var errorDescription: String? {
        switch self {
        case .invalidPath(let reason): return reason
        case .isDirectory: return "is a directory"
        case .cloudSymlink: return "the iCloud copy is a symlink"
        case .unavailable: return "iCloud Drive is unavailable"
        case .pending: return "still downloading from iCloud"
        case .nothingToKeep: return "the version to keep is missing or empty"
        case .outsideTestHome: return "outside the test home folder"
        case .changedSinceShown: return "the file changed after it was shown"
        case .backupMissing: return "that backup no longer exists"
        }
    }
}
