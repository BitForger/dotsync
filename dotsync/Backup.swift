//
//  Backup.swift
//  dotsync
//

import Foundation

/// One earlier version of a file, saved before DotSync replaced it.
nonisolated struct Backup: Sendable, Hashable, Identifiable {
    /// File name in the backup folder. Unique per file, and sorts oldest first.
    let name: String
    let date: Date
    /// Which side held this content when it was replaced.
    let side: SyncSide

    var id: String { name }
}

/// A file that has backups on this Mac. It may no longer be in the synced list.
nonisolated struct BackedUpFile: Sendable, Hashable, Identifiable {
    /// `~/...`, or absolute outside home.
    let path: String
    /// Whether it is in the synced list, so a restored version reaches other Macs.
    let isSynced: Bool
    /// Newest first, never empty.
    let backups: [Backup]

    var id: String { path }
}

/// A backup next to what is on this Mac now, as they were when read.
nonisolated struct BackupVersions: Sendable, Equatable {
    /// nil when the file is missing.
    let current: Data?
    let backup: Data
}
