//
//  Updater.swift
//  dotsync
//

import AppKit
import Sparkle
import UserNotifications

/// Checks GitHub Releases for new versions and installs them, using Sparkle. The feed and
/// defaults are in Info.plist; the user's choices are stored by Sparkle itself.
///
/// Updates found by a scheduled check are offered in the menu and in one notification.
/// Sparkle's window opens only once the user asks for it, so it never takes focus.
final class Updater: NSObject {
    private static let notificationID = "update-available"

    /// The version offered in the menu, until the user has dealt with it.
    private(set) var availableVersion: String?
    private var controller: SPUStandardUpdaterController!

    /// Nil in Debug builds (so also in tests and test mode), which must never replace themselves
    /// with a release.
    static func start() -> Updater? {
        #if DEBUG
        nil
        #else
        Updater()
        #endif
    }

    private override init() {
        super.init()
        controller = SPUStandardUpdaterController(
            startingUpdater: true, updaterDelegate: nil, userDriverDelegate: self)
        UNUserNotificationCenter.current().delegate = self
    }

    var checksAutomatically: Bool {
        get { controller.updater.automaticallyChecksForUpdates }
        set { controller.updater.automaticallyChecksForUpdates = newValue }
    }

    var installsAutomatically: Bool {
        get { controller.updater.automaticallyDownloadsUpdates }
        set { controller.updater.automaticallyDownloadsUpdates = newValue }
    }

    func checkNow() {
        controller.checkForUpdates(nil)
    }

    /// Sparkle disables the item while it is busy.
    func menuItem() -> NSMenuItem {
        let item = NSMenuItem(title: MenuStatus.updateItemTitle(availableVersion: availableVersion),
                              action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)),
                              keyEquivalent: "")
        item.target = controller
        return item
    }

    private func postNotification(version: String) {
        let content = UNMutableNotificationContent()
        content.title = "DotSync \(version) is available"
        content.body = "Click to see what\u{2019}s new and install it."
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: Self.notificationID, content: content, trigger: nil))
    }

    private func removeNotification() {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [Self.notificationID])
    }
}

extension Updater: SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem,
                                                              andInImmediateFocus immediateFocus: Bool) -> Bool {
        false
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool,
                                                   forUpdate update: SUAppcastItem,
                                                   state: SPUUserUpdateState) {
        // True when the user asked for the check: Sparkle's window is about to open.
        guard !handleShowingUpdate else { return }
        availableVersion = update.displayVersionString
        postNotification(version: update.displayVersionString)
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        removeNotification()
    }

    func standardUserDriverWillFinishUpdateSession() {
        availableVersion = nil
        removeNotification()
    }
}

extension Updater: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let id = response.notification.request.identifier
        let clicked = response.actionIdentifier == UNNotificationDefaultActionIdentifier
        DispatchQueue.main.async {
            // Sync notifications come here too; clicking those does nothing.
            guard clicked, id == Self.notificationID else { return }
            NSApp.activate(ignoringOtherApps: true)
            self.controller.checkForUpdates(nil)
        }
        completionHandler()
    }
}
