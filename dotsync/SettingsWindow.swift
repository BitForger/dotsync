//
//  SettingsWindow.swift
//  dotsync
//

import AppKit
import SwiftUI

enum SettingsWindow {
    static let width: CGFloat = 560

    static func make(model: SettingsModel, updater: Updater?) -> NSWindow {
        let controller = NSHostingController(rootView: SettingsView(model: model, updater: updater))
        controller.sizingOptions = .preferredContentSize
        // Gives the window the toolbar declared in SettingsView.
        controller.sceneBridgingOptions = .toolbars

        let window = NSWindow(contentViewController: controller)
        window.title = "DotSync Settings"
        // Settings windows can't be minimized or resized.
        window.styleMask = [.titled, .closable]
        // The title above, the panes centered below it.
        window.toolbarStyle = .expanded
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }
}
