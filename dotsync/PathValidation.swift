//
//  PathValidation.swift
//  dotsync
//

import Foundation

/// Rules for editing the list of synced files. No UI and no config access, so it can be tested.
nonisolated enum PathValidation {
    nonisolated enum Rejection: Error, Equatable {
        case empty, relative, parentReference, rootOrHome, directory, duplicate

        var message: String {
            switch self {
            case .empty: "Enter a file path."
            case .relative: "Use a path that starts with ~/ or /."
            case .parentReference: "Paths can't contain \"..\"."
            case .rootOrHome: "Choose a file, not the root or home folder."
            case .directory: "That's a folder. Only files can be synced."
            case .duplicate: "That file is already in the list."
            }
        }
    }

    /// Returns `files` with the trimmed `input` appended, or why it was rejected.
    /// A file that doesn't exist is accepted: it may arrive from another Mac.
    static func adding(_ input: String,
                       to files: [String],
                       home: String = Locations.current.home.path) -> Result<[String], Rejection> {
        appending(input.trimmingCharacters(in: .whitespacesAndNewlines), to: files, home: home)
    }

    /// Adds every acceptable path picked or dropped by the user, spelled with `~` where possible so it
    /// works on Macs with another user name. Names are kept exactly, including outer spaces.
    static func addingPicked(_ paths: [String],
                             to files: [String],
                             home: String = Locations.current.home.path)
        -> (files: [String], rejected: [(path: String, reason: Rejection)]) {
        var files = files
        var rejected: [(path: String, reason: Rejection)] = []
        for path in paths {
            let path = abbreviated(path, home: home)
            switch appending(path, to: files, home: home) {
            case .success(let updated): files = updated
            case .failure(let reason): rejected.append((path, reason))
            }
        }
        return (files, rejected)
    }

    private static func appending(_ path: String, to files: [String], home: String) -> Result<[String], Rejection> {
        if path.isEmpty { return .failure(.empty) }
        if path.split(separator: "/").contains("..") { return .failure(.parentReference) }
        if path != "~" && !path.hasPrefix("~/") && !path.hasPrefix("/") { return .failure(.relative) }

        let full = expanded(path, home: home)
        if full == "/" || full == expanded(home, home: home) { return .failure(.rootOrHome) }

        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: full, isDirectory: &isDirectory)
        if path.hasSuffix("/") || (exists && isDirectory.boolValue) { return .failure(.directory) }

        if files.contains(where: { expanded($0, home: home) == full }) { return .failure(.duplicate) }
        return .success(files + [path])
    }

    /// Removes every entry spelled exactly like `file`.
    static func removing(_ file: String, from files: [String]) -> [String] {
        files.filter { $0 != file }
    }

    private static func abbreviated(_ path: String, home: String) -> String {
        path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    /// Absolute form used for comparisons: `~` expanded, empty and "." components dropped.
    private static func expanded(_ path: String, home: String) -> String {
        var path = path
        if path == "~" || path.hasPrefix("~/") {
            path = home + path.dropFirst()
        }
        return "/" + path.split(separator: "/").filter { $0 != "." }.joined(separator: "/")
    }
}
