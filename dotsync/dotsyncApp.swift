//
//  dotsyncApp.swift
//  dotsync
//
//  Created by Noah on 2/27/26.
//

import SwiftUI
import AppKit
import UserNotifications

@main
struct DotSyncApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var statusItem: NSStatusItem!
    var syncManager: SyncManager!
    var syncTimer: Timer?
    var settingsWindow: NSWindow?
    var windowCloseHandler: WindowCloseHandler?
    private var updater: Updater?
    private var lastResult: SyncResult?
    private var lastSyncDate: Date?
    private var hasAskedAboutSetup = false
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Never touch real files / menu bar / notifications when hosting unit tests.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || ProcessInfo.processInfo.environment["XCTestBundlePath"] != nil {
            return
        }

        // A test-mode copy may run next to the real app.
        if !Locations.current.isTestMode && shouldTerminateBecauseAnotherInstanceIsRunning() {
            NSApp.terminate(nil)
            return
        }

        // Request notification authorization
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
            if let error = error {
                print("Notification authorization error: \(error.localizedDescription)")
            }
        }
        
        updater = Updater.start()
        syncManager = SyncManager()
        setupMenuBar()
        scheduleSync(everyMinutes: 5)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
        
        // Initial sync on launch
        runSync()
    }
    
    func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        updateStatusIcon()
        
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        menuNeedsUpdate(menu)
    }
    
    /// Rebuilt each time the menu opens, so it shows the latest result.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        
        if Locations.current.isTestMode {
            menu.addItem(NSMenuItem(title: "Test mode: \(Locations.current.home.lastPathComponent)", action: nil, keyEquivalent: ""))
            menu.addItem(NSMenuItem(title: "Open Test Home", action: #selector(openTestHome), keyEquivalent: ""))
            menu.addItem(NSMenuItem.separator())
        }
        
        let time = lastSyncDate?.formatted(date: .abbreviated, time: .shortened)
        for line in MenuStatus.lines(for: lastResult, time: time) {
            // No action, so the item is shown disabled.
            menu.addItem(NSMenuItem(title: line, action: nil, keyEquivalent: ""))
        }
        if lastResult?.needsSetup == true {
            menu.addItem(NSMenuItem(title: "Set Up as First Mac\u{2026}", action: #selector(askAboutSetup), keyEquivalent: ""))
        }
        for path in lastResult?.conflicts ?? [] {
            let item = NSMenuItem(title: "Conflict: \(path)", action: nil, keyEquivalent: "")
            let choices = NSMenu()
            for (title, side) in [("Keep this Mac\u{2019}s version", SyncSide.local), ("Use iCloud version", .cloud)] {
                let choice = NSMenuItem(title: title, action: #selector(resolveConflict), keyEquivalent: "")
                choice.representedObject = ConflictChoice(path: path, side: side)
                choices.addItem(choice)
            }
            item.submenu = choices
            menu.addItem(item)
        }
        
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Sync Now", action: #selector(syncNow), keyEquivalent: "s"))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Open Settings…", action: #selector(openSettings), keyEquivalent: ","))
        menu.addItem(NSMenuItem(title: "Open iCloud Folder", action: #selector(openICloudFolder), keyEquivalent: "o"))
        if let updater {
            menu.addItem(updater.menuItem())
        }
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(quit), keyEquivalent: "q"))
    }
    
    private func updateStatusIcon() {
        let icon = MenuStatus.icon(for: lastResult)
        let image = NSImage(named: icon.rawValue)
        image?.accessibilityDescription = icon.accessibilityDescription
        statusItem.button?.image = image
    }
    
    /// Arms the periodic sync, leaving a timer that already has this interval alone.
    private func scheduleSync(everyMinutes minutes: Int) {
        let interval = SyncSchedule.interval(minutes: minutes)
        guard syncTimer?.timeInterval != interval else { return }
        syncTimer?.invalidate()
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.runSync() }
        }
        // .common also fires while a menu is open.
        RunLoop.main.add(timer, forMode: .common)
        syncTimer = timer
    }
    
    /// Every sync goes through here so the menu, icon and timer follow the result.
    private func runSync(reportingResult: Bool = false) {
        Task {
            await syncManager.sync(reportingResult: reportingResult)
            lastResult = await syncManager.lastResult
            lastSyncDate = await syncManager.lastSyncDate
            updateStatusIcon()
            scheduleSync(everyMinutes: await syncManager.syncIntervalMinutes)
            // Once per launch; after that the menu item is there.
            if lastResult?.needsSetup == true && !hasAskedAboutSetup {
                hasAskedAboutSetup = true
                askAboutSetup()
            }
        }
    }
    
    @objc func askAboutSetup() {
        let alert = NSAlert()
        alert.messageText = "Is this your first Mac with DotSync?"
        alert.informativeText = "No DotSync settings were found in iCloud Drive. If you already use DotSync on another Mac, "
            + "they may not have downloaded yet, and DotSync will wait for them without changing anything."
        // The first button is the default, so Return picks the one that writes nothing.
        alert.addButton(withTitle: "No, Wait for iCloud")
        alert.addButton(withTitle: "Yes, Set Up This Mac")
        
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        
        Task {
            if await !syncManager.setUpAsFirstMac() {
                let failure = NSAlert()
                failure.alertStyle = .warning
                failure.messageText = "Couldn\u{2019}t set up DotSync"
                failure.informativeText = "Check that iCloud Drive is turned on and has finished downloading, then try again."
                NSApp.activate(ignoringOtherApps: true)
                failure.runModal()
            }
            runSync()
        }
    }
    
    @objc func openTestHome() {
        NSWorkspace.shared.open(Locations.current.home)
    }
    
    @objc func didWake() {
        runSync()
    }
    
    @objc func syncNow() {
        runSync(reportingResult: true)
    }
    
    @objc func resolveConflict(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? ConflictChoice else { return }
        let keepingLocal = choice.side == .local
        let alert = NSAlert()
        alert.messageText = keepingLocal
            ? "Keep this Mac\u{2019}s version of \(choice.path)?"
            : "Use the iCloud version of \(choice.path)?"
        alert.informativeText = (keepingLocal
            ? "It replaces the version in iCloud, which your other Macs sync from."
            : "It replaces the file on this Mac.")
            + " The other version is backed up in \(backupsFolderDescription) on this Mac."
        alert.addButton(withTitle: keepingLocal ? "Keep This Mac\u{2019}s Version" : "Use iCloud Version")
        alert.addButton(withTitle: "Cancel")
        
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        
        Task {
            do {
                try await syncManager.resolve(choice.path, keeping: choice.side)
            } catch {
                let failure = NSAlert()
                failure.alertStyle = .warning
                failure.messageText = "Couldn\u{2019}t resolve \(choice.path)"
                failure.informativeText = error.localizedDescription
                NSApp.activate(ignoringOtherApps: true)
                failure.runModal()
            }
            runSync()
        }
    }
    
    private var backupsFolderDescription: String {
        Locations.current.isTestMode
            ? Locations.current.support.appendingPathComponent("backups").path
            : "~/Library/Application Support/DotSync/backups"
    }
    
    @objc func openSettings() {
        if let window = settingsWindow {
            window.makeKeyAndOrderFront(nil)
        } else {
            let settingsView = SettingsView(updater: updater)
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 500, height: 420),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.title = "DotSync Settings"
            window.contentView = NSHostingView(rootView: settingsView)
            window.center()
            window.isReleasedWhenClosed = false
            
            // Clear our reference when window closes
            let handler = WindowCloseHandler { [weak self] in
                self?.settingsWindow = nil
                self?.windowCloseHandler = nil
                // The file list may have changed; don't keep offering removed files.
                self?.runSync()
            }
            windowCloseHandler = handler
            window.delegate = handler
            
            settingsWindow = window
            window.makeKeyAndOrderFront(nil)
        }
        
        NSApp.activate(ignoringOtherApps: true)
    }
    
    @objc func openICloudFolder() {
        Task {
            if let url = await syncManager.iCloudContainerURL {
                NSWorkspace.shared.open(url)
            }
        }
    }
    
    
    @objc func quit() {
        NSApplication.shared.terminate(nil)
    }

    private func shouldTerminateBecauseAnotherInstanceIsRunning() -> Bool {
        guard let bundleIdentifier = Bundle.main.bundleIdentifier else {
            return false
        }

        func instance(_ app: NSRunningApplication) -> AppInstance {
            AppInstance(launchDate: app.launchDate, pid: app.processIdentifier)
        }
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let others = NSRunningApplication
            .runningApplications(withBundleIdentifier: bundleIdentifier)
            .filter { $0.processIdentifier != currentPID && !$0.isTerminated }

        // Asked of LaunchServices like the others, so every instance compares the same values.
        let current = AppInstance(launchDate: NSRunningApplication.current.launchDate, pid: currentPID)
        guard current.shouldExit(others: others.map(instance)) else { return false }
        others.min { ($0.launchDate ?? .distantPast) < ($1.launchDate ?? .distantPast) }?.activate()
        return true
    }
}

/// What a conflict menu item stands for.
private struct ConflictChoice {
    let path: String
    let side: SyncSide
}

// Helper class to handle window close events
class WindowCloseHandler: NSObject, NSWindowDelegate {
    let onClose: () -> Void
    
    init(onClose: @escaping () -> Void) {
        self.onClose = onClose
        super.init()
    }
    
    func windowWillClose(_ notification: Notification) {
        onClose()
    }
}

