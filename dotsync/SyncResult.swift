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
    /// Already the same on both sides.
    var unchanged: [String] = []
    /// Both sides differ and neither can be chosen safely. See `SyncManager.resolve`.
    var conflicts: [String] = []
    /// Nothing to copy: missing or empty on both sides.
    var skipped: [String] = []
    /// Waiting for iCloud to download.
    var pending: [String] = []
    var failed: [Failure] = []
    /// iCloud Drive is off; nothing was synced.
    var unavailable = false
    /// This Mac has never synced and found no settings, so it is waiting to be told what to do.
    var needsSetup = false

    var isSuccess: Bool { problemSummary == nil }

    /// Text describing what went wrong, or nil if nothing did.
    var problemSummary: String? {
        if unavailable { return "iCloud Drive is unavailable" }
        if needsSetup { return "Waiting for settings from iCloud. If this is your first Mac, set it up from the menu." }
        var lines: [String] = []
        if !conflicts.isEmpty {
            lines.append("Conflict: " + conflicts.joined(separator: ", "))
        }
        if !failed.isEmpty {
            lines.append("Failed: " + failed.map { "\($0.path) (\($0.reason))" }.joined(separator: ", "))
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// What a run the user asked for reports. Says "completed" only if every file was handled.
    var report: String {
        var lines = problemSummary.map { [$0] } ?? []
        if !unavailable && !pending.isEmpty {
            lines.append("Waiting for download: " + pending.joined(separator: ", "))
        }
        if !lines.isEmpty { return lines.joined(separator: "\n") }

        var counts: [String] = []
        if !uploaded.isEmpty { counts.append("\(uploaded.count) uploaded") }
        if !downloaded.isEmpty { counts.append("\(downloaded.count) downloaded") }
        return "Sync completed: " + (counts.isEmpty ? "no changes" : counts.joined(separator: ", "))
    }
}
