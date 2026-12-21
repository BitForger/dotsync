//
//  SyncResult.swift
//  dotsync
//

import Foundation

/// What one sync run did. Paths are the configured strings (e.g. "~/.ssh/config").
nonisolated struct SyncResult: Sendable, Equatable {
    struct Failure: Sendable, Equatable {
        let path: String
        let reason: String
    }

    var uploaded: [String] = []
    var downloaded: [String] = []
    /// Both sides differ and neither can be chosen safely. See `SyncManager.resolve`.
    var conflicts: [String] = []
    /// Nothing to copy: missing or empty on both sides.
    var skipped: [String] = []
    /// Waiting for iCloud to download.
    var pending: [String] = []
    var failed: [Failure] = []
    /// iCloud Drive is off; nothing was synced.
    var unavailable = false

    var isSuccess: Bool { problemSummary == nil }

    /// Text describing what went wrong, or nil if nothing did.
    var problemSummary: String? {
        if unavailable { return "iCloud Drive is unavailable" }
        var lines: [String] = []
        if !conflicts.isEmpty {
            lines.append("Conflict: " + conflicts.joined(separator: ", "))
        }
        if !failed.isEmpty {
            lines.append("Failed: " + failed.map { "\($0.path) (\($0.reason))" }.joined(separator: ", "))
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }
}
