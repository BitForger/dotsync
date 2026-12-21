//
//  FileOps.swift
//  dotsync
//
//  Small file system helpers shared by the sync engine and the config.
//

import Foundation

nonisolated enum FileOps {
    /// Type of the item itself (a symlink is not followed). nil only when nothing is there;
    /// any other error throws, so an unreadable file is never mistaken for a missing one.
    static func type(_ path: String) throws -> FileAttributeType? {
        do {
            return try FileManager.default.attributesOfItem(atPath: path)[.type] as? FileAttributeType
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
    }

    static func isDirectory(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    static func mode(_ path: String) -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: path)[.posixPermissions]) as? Int
    }

    /// The file a chain of symlinks points to, which may not exist yet.
    static func followLinks(_ path: String) throws -> String {
        var current = path
        for _ in 0..<32 {
            guard try type(current) == .typeSymbolicLink else { return current }
            let target = try FileManager.default.destinationOfSymbolicLink(atPath: current)
            // Left unnormalized on purpose: the kernel resolves ".." against the real directory.
            current = target.hasPrefix("/") ? target : (current as NSString).deletingLastPathComponent + "/" + target
        }
        throw POSIXError(.ELOOP)
    }

    /// True for an iCloud item whose current content is not on this Mac.
    static func isAwaitingDownload(_ path: String) -> Bool {
        let url = URL(fileURLWithPath: path)
        if (try? type(path)) != nil {
            let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
            guard values?.isUbiquitousItem == true, let status = values?.ubiquitousItemDownloadingStatus else { return false }
            return status != .current
        }
        let placeholder = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).icloud")
        return (try? type(placeholder.path)) != nil
    }

    static func requestDownload(_ path: String) {
        try? FileManager.default.startDownloadingUbiquitousItem(at: URL(fileURLWithPath: path))
    }

    /// Writes to a temp file next to `path`, then renames over it, so `path` always holds
    /// either the old or the new content. Creates missing parent directories.
    static func write(_ data: Data, to path: String, mode: Int) throws {
        let fileManager = FileManager.default
        let directory = (path as NSString).deletingLastPathComponent
        try fileManager.createDirectory(atPath: directory, withIntermediateDirectories: true)

        let temp = directory + "/.dotsync-tmp-\(UUID().uuidString)"
        defer { try? fileManager.removeItem(atPath: temp) }
        // Private until the final mode is set: the content may be a secret.
        guard fileManager.createFile(atPath: temp, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: path])
        }
        try fileManager.setAttributes([.posixPermissions: mode], ofItemAtPath: temp)
        guard rename(temp, path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }
}
