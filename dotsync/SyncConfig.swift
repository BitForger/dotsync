//
//  SyncConfig.swift
//  dotsync
//
//  Created by Noah on 2/27/26.
//


import Foundation

struct SyncConfig: Sendable {
    var filesToSync: [String]
    var syncIntervalMinutes: Int
    
    nonisolated static let defaultFiles = [
        "~/.zshrc",
        "~/.zprofile",
        "~/.gitconfig",
        "~/.vimrc",
        "~/.ssh/config"
    ]
    
    nonisolated static var configURL: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let iCloudFolder = home
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
            .appendingPathComponent("DotSync")
        
        // Create folder if needed
        if !FileManager.default.fileExists(atPath: iCloudFolder.path) {
            try? FileManager.default.createDirectory(at: iCloudFolder, withIntermediateDirectories: true)
        }
        
        return iCloudFolder.appendingPathComponent("config.json")
    }
    
    nonisolated static var localConfigURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let appFolder = appSupport.appendingPathComponent("DotSync")
        try? FileManager.default.createDirectory(at: appFolder, withIntermediateDirectories: true)
        return appFolder.appendingPathComponent("config.json")
    }
    
    /// Loads the config. `configURL`/`localConfigURL` default to the real iCloud / Application Support
    /// locations; tests inject temp URLs.
    nonisolated static func load(configURL: URL? = nil, localConfigURL: URL? = nil) -> SyncConfig {
        let configURL = configURL ?? SyncConfig.configURL
        if let data = try? Data(contentsOf: configURL),
           let config = try? JSONDecoder().decode(SyncConfig.self, from: data) {
            return config
        }
        
        let localConfigURL = localConfigURL ?? SyncConfig.localConfigURL
        if let data = try? Data(contentsOf: localConfigURL),
           let config = try? JSONDecoder().decode(SyncConfig.self, from: data) {
            // Migrate local config to iCloud
            config.save(to: configURL)
            return config
        }
        
        // Create default config
        let defaultConfig = SyncConfig(filesToSync: self.defaultFiles, syncIntervalMinutes: 5)
        defaultConfig.save(to: configURL)
        return defaultConfig
    }
    
    nonisolated func save(to url: URL? = nil) {
        if let data = try? JSONEncoder().encode(self) {
            try? data.write(to: url ?? SyncConfig.configURL)
        }
    }
}

// MARK: - Codable

nonisolated extension SyncConfig: Codable {}

