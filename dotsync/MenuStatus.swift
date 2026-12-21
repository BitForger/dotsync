//
//  MenuStatus.swift
//  dotsync
//
//  Decisions behind the menu bar item and the app lifecycle. No UI, so they can be tested.
//

import Foundation

nonisolated enum MenuStatus {
    /// The informational lines at the top of the menu. `time` is when the last run finished.
    static func lines(for result: SyncResult?, time: String?) -> [String] {
        guard let result, let time else { return ["Not synced yet"] }
        if result.unavailable { return ["iCloud Drive is unavailable"] }
        if result.needsSetup { return ["Waiting for settings from iCloud"] }

        var lines: [String] = []
        if !result.conflicts.isEmpty {
            let count = result.conflicts.count
            lines.append(count == 1 ? "1 conflict: choose a version below" : "\(count) conflicts: choose versions below")
        }
        lines += result.failed.map { "Failed: \($0.path) (\($0.reason))" }
        lines += result.pending.map { "Waiting for download: \($0)" }
        return lines.isEmpty ? ["Last synced \(time)"] : lines
    }

    /// Whether the user has to do something. A pending download resolves itself.
    static func needsAttention(_ result: SyncResult?) -> Bool {
        result.map { !$0.isSuccess } ?? false
    }

    static func symbolName(needsAttention: Bool) -> String {
        needsAttention ? "exclamationmark.triangle" : "arrow.triangle.2.circlepath.circle"
    }
}

nonisolated enum SyncSchedule {
    static func interval(minutes: Int) -> TimeInterval {
        TimeInterval(max(minutes, 1)) * 60
    }
}

/// Which of several running copies of the app stays: the one that launched first.
nonisolated struct AppInstance: Sendable {
    let launchDate: Date?
    let pid: Int32

    /// A total order every copy agrees on, so exactly one of them survives.
    /// An unknown launch date counts as oldest; the process ID breaks ties.
    private func isOlder(than other: AppInstance) -> Bool {
        (launchDate ?? .distantPast, pid) < (other.launchDate ?? .distantPast, other.pid)
    }

    func shouldExit(others: [AppInstance]) -> Bool {
        others.contains { $0.isOlder(than: self) }
    }
}
