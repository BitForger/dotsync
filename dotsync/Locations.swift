//
//  Locations.swift
//  dotsync
//

import Foundation

/// Where DotSync reads and writes. Debug builds can be pointed at a pretend home folder and a
/// pretend iCloud Drive for testing by hand (see scripts/test-mode.sh). Release builds cannot.
nonisolated struct Locations: Sendable {
    let home: URL
    let cloud: URL
    let isTestMode: Bool

    /// Settings kept on this Mac only: state and backups.
    var support: URL { home.appendingPathComponent("Library/Application Support/DotSync") }

    static let current = Locations(environment: ProcessInfo.processInfo.environment)

    init(environment: [String: String],
         realHome: URL = FileManager.default.homeDirectoryForCurrentUser) {
        #if DEBUG
        if let root = environment["DOTSYNC_TEST_ROOT"] {
            // Never fall back to the real files when test mode was asked for.
            precondition(root.hasPrefix("/"), "DOTSYNC_TEST_ROOT must be an absolute path")
            let base = URL(fileURLWithPath: root)
            home = base.appendingPathComponent(environment["DOTSYNC_TEST_MAC"] ?? "mac-a")
            cloud = base.appendingPathComponent("icloud/DotSync")
            isTestMode = true
            return
        }
        #endif
        home = realHome
        cloud = realHome.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/DotSync")
        isTestMode = false
    }
}
