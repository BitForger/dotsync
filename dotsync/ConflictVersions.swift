//
//  ConflictVersions.swift
//  dotsync
//

import Foundation

/// Both sides of a conflicted file as they were when read, for showing to the user.
nonisolated struct ConflictVersions: Sendable, Equatable {
    /// As configured, e.g. `~/.zshrc`.
    let path: String
    /// nil when that side is missing.
    let local: Data?
    let cloud: Data?
    /// Where each side's content really lives (symlinks followed on this Mac).
    let localURL: URL
    let cloudURL: URL
}
