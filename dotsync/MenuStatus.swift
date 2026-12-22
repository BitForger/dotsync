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

    static func updateItemTitle(availableVersion: String?) -> String {
        availableVersion.map { "Update Available: \($0)\u{2026}" } ?? "Check for Updates\u{2026}"
    }

    /// A pending download resolves itself, so it doesn't change the icon.
    static func icon(for result: SyncResult?) -> MenuBarIcon {
        guard let result else { return .ready }
        if result.unavailable { return .offline }
        return result.isSuccess ? .ready : .attention
    }
}

/// Raw values are image names in the asset catalog, written by branding/generate.swift.
nonisolated enum MenuBarIcon: String, CaseIterable {
    case ready = "MenuBarReady"
    /// The user has to do something.
    case attention = "MenuBarAttention"
    case offline = "MenuBarOffline"

    var accessibilityDescription: String {
        switch self {
        case .ready: "DotSync"
        case .attention: "DotSync needs attention"
        case .offline: "DotSync: iCloud Drive is unavailable"
        }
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
