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
        .commands {
            // The scene above is empty; Command-comma opens the real window.
            CommandGroup(replacing: .appSettings) {
                Button("Settings\u{2026}") { appDelegate.openSettings() }
                    .keyboardShortcut(",")
            }
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var statusItem: NSStatusItem!
    var syncManager: SyncManager!
    var syncTimer: Timer?
    private var settings: (window: NSWindow, handler: WindowCloseHandler, model: SettingsModel)?
    /// One window per conflicted file; the handler is the window's delegate, which doesn't retain it.
    private var conflictWindows: [String: (window: NSWindow, handler: WindowCloseHandler)] = [:]
    private var backupsWindow: (window: NSWindow, handler: WindowCloseHandler)?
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
            let item = NSMenuItem(title: "Conflict: \(path)\u{2026}", action: #selector(openConflict), keyEquivalent: "")
            item.representedObject = path
            menu.addItem(item)
        }
        
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Sync Now", action: #selector(syncNow), keyEquivalent: "s"))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ","))
        menu.addItem(NSMenuItem(title: "Open iCloud Folder", action: #selector(openICloudFolder), keyEquivalent: "o"))
        menu.addItem(NSMenuItem(title: "Restore a Backup\u{2026}", action: #selector(openBackups), keyEquivalent: ""))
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
    
    /// Every sync goes through here so the menu, icon, timer and Settings follow the result.
    func runSync(reportingResult: Bool = false, settingsChanged: Bool = false) {
        Task {
            if settingsChanged { await syncManager.settingsDidChange() }
            await syncManager.sync(reportingResult: reportingResult)
            lastResult = await syncManager.lastResult
            lastSyncDate = await syncManager.lastSyncDate
            updateStatusIcon()
            settings?.model.syncFinished(lastResult, at: lastSyncDate)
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
    
    @objc func openConflict(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        showConflict(path)
    }
    
    private func showConflict(_ path: String) {
        if let window = conflictWindows[path]?.window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        
        let manager = syncManager!
        let model = ConflictModel(
            path: path,
            load: { try await manager.versions(of: $0) },
            resolve: { try await manager.resolve($0, keeping: $1, expecting: $2) },
            open: ConflictView.openInTextEditor,
            finish: { [weak self] in
                self?.conflictWindows[path]?.window.close()
                self?.runSync()
            })
        let window = makeWindow(title: "Conflict: \(path)", size: NSSize(width: 900, height: 600),
                                minSize: NSSize(width: 600, height: 360), content: ConflictView(model: model))
        
        let handler = WindowCloseHandler(
            onClose: { [weak self] in self?.conflictWindows[path] = nil },
            onBecomeKey: { Task { await model.reload() } })
        window.delegate = handler
        conflictWindows[path] = (window, handler)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        Task { await model.reload() }
    }
    
    @objc func openBackups() {
        if let window = backupsWindow?.window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        
        let manager = syncManager!
        let model = BackupsModel(
            list: { try await manager.backedUpFiles() },
            load: { try await manager.versions(of: $0, backup: $1) },
            restore: { try await manager.restore($0, from: $1, expecting: $2) },
            didRestore: { [weak self] in self?.runSync() })
        let window = makeWindow(title: "Backups", size: NSSize(width: 1000, height: 600),
                                minSize: NSSize(width: 800, height: 400), content: BackupsView(model: model))
        
        let handler = WindowCloseHandler(
            onClose: { [weak self] in self?.backupsWindow = nil },
            onBecomeKey: { Task { await model.reload() } })
        window.delegate = handler
        backupsWindow = (window, handler)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        Task { await model.reload() }
    }
    
    private func makeWindow<Content: View>(title: String, size: NSSize, minSize: NSSize, content: Content) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = title
        window.contentView = NSHostingView(rootView: content)
        window.contentMinSize = minSize
        window.center()
        window.isReleasedWhenClosed = false
        return window
    }
    
    @objc func openSettings() {
        if let window = settings?.window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        
        let model = SettingsModel(actions: .init(
            settingsChanged: { [weak self] in self?.runSync(settingsChanged: true) },
            syncNow: { [weak self] in self?.syncNow() },
            reviewConflict: { [weak self] in self?.showConflict($0) },
            setUp: { [weak self] in self?.askAboutSetup() }))
        model.syncFinished(lastResult, at: lastSyncDate)
        let window = SettingsWindow.make(model: model, updater: updater)
        
        let handler = WindowCloseHandler(
            onClose: { [weak self] in self?.settings = nil },
            onBecomeKey: { model.reload() })
        window.delegate = handler
        settings = (window, handler, model)
        window.makeKeyAndOrderFront(nil)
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

// Helper class to handle window close events
class WindowCloseHandler: NSObject, NSWindowDelegate {
    let onClose: () -> Void
    let onBecomeKey: (() -> Void)?
    
    init(onClose: @escaping () -> Void, onBecomeKey: (() -> Void)? = nil) {
        self.onClose = onClose
        self.onBecomeKey = onBecomeKey
        super.init()
    }
    
    func windowDidBecomeKey(_ notification: Notification) {
        onBecomeKey?()
    }
    
    func windowWillClose(_ notification: Notification) {
        onClose()
    }
}

