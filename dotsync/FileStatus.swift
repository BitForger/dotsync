//
//  FileStatus.swift
//  dotsync
//

import Foundation

/// How one listed file did in the last sync, as shown in Settings.
nonisolated enum FileStatus: Equatable {
    /// The last run didn't get to it, or there hasn't been one.
    case notSynced
    case inSync
    case conflict
    case waiting
    /// Nothing to copy on this Mac or in iCloud.
    case missing
    case failed(String)

    init(of path: String, in result: SyncResult?) {
        guard let result else { self = .notSynced; return }
        if let failure = result.failed.first(where: { $0.path == path }) {
            self = .failed(failure.reason)
        } else if result.conflicts.contains(path) {
            self = .conflict
        } else if result.pending.contains(path) {
            self = .waiting
        } else if result.skipped.contains(path) {
            self = .missing
        } else if [result.unchanged, result.uploaded, result.downloaded].contains(where: { $0.contains(path) }) {
            self = .inSync
        } else {
            self = .notSynced
        }
    }

    var title: String {
        switch self {
        case .notSynced: "Not synced yet"
        case .inSync: "In sync"
        case .conflict: "Conflict"
        case .waiting: "Waiting for iCloud"
        case .missing: "Missing or empty"
        case .failed(let reason): "Failed: \(reason)"
        }
    }

    var symbol: String {
        switch self {
        case .notSynced: "clock"
        case .inSync: "checkmark.circle"
        case .conflict: "exclamationmark.triangle.fill"
        case .waiting: "icloud.and.arrow.down"
        case .missing: "questionmark.circle"
        case .failed: "xmark.octagon.fill"
        }
    }

    var explanation: String {
        switch self {
        case .notSynced: "This file is included in the next sync."
        case .inSync: "This Mac and iCloud had the same content at the last sync."
        case .conflict: "This Mac and iCloud have different versions. Choose which one to keep."
        case .waiting: "iCloud is still downloading this file."
        case .missing: "The file is missing or empty both on this Mac and in iCloud."
        case .failed(let reason): reason
        }
    }
}
