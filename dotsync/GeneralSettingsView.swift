//
//  GeneralSettingsView.swift
//  dotsync
//

import ServiceManagement
import SwiftUI

struct GeneralSettingsView: View {
    let model: SettingsModel
    /// Nil when this build doesn't update itself.
    let updater: Updater?
    @State private var loginItem = LoginItemState()
    @State private var checksForUpdates = false
    @State private var installsUpdates = false

    var body: some View {
        Form {
            Section("Syncing") {
                Picker(selection: Binding(get: { model.intervalMinutes }, set: { model.setInterval($0) })) {
                    ForEach(model.intervalChoices, id: \.self) { minutes in
                        Text(Duration.seconds(minutes * 60), format: .units(allowed: [.hours, .minutes], width: .wide))
                    }
                } label: {
                    Text("Sync every")
                    Text("Applies to all your Macs.")
                }
                .disabled(!model.isEditable)

                LabeledContent {
                    Button("Sync Now", action: model.actions.syncNow)
                } label: {
                    Text("Last sync")
                    Text(lastSync)
                }
            }

            Section("This Mac") {
                // A custom binding, so refreshing the state never calls register/unregister.
                Toggle("Start at login", isOn: Binding(
                    get: { loginItem.isEnabled },
                    set: { loginItem = LaunchAgentManager.setEnabled($0) }
                ))
                // The login item is real even in test mode.
                .disabled(Locations.current.isTestMode)

                if loginItem.requiresApproval || loginItem.errorMessage != nil {
                    LabeledContent {
                        Button("Open Login Items\u{2026}") { SMAppService.openSystemSettingsLoginItems() }
                    } label: {
                        Label(loginItem.errorMessage ?? "Allow DotSync in System Settings to finish turning this on.",
                              systemImage: "exclamationmark.triangle")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            if let updater {
                Section("Updates") {
                    Toggle("Check for updates automatically", isOn: Binding(
                        get: { checksForUpdates },
                        set: { updater.checksAutomatically = $0; refresh() }
                    ))
                    Toggle(isOn: Binding(
                        get: { installsUpdates },
                        set: { updater.installsAutomatically = $0; refresh() }
                    )) {
                        Text("Install updates automatically")
                        Text("Updates are installed when DotSync quits.")
                    }
                    .disabled(!checksForUpdates)

                    LabeledContent("Version \(Self.version)") {
                        Button("Check for Updates\u{2026}", action: updater.checkNow)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: SettingsWindow.width)
        .onAppear(perform: refresh)
        // The login item can change in System Settings, and the update choices in Sparkle's window.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            refresh()
        }
    }

    private var lastSync: String {
        switch model.availability {
        case .iCloudOff: "iCloud Drive is unavailable"
        case .notSetUp, .downloading: "Waiting for settings from iCloud"
        case .unreadable: "The settings in iCloud couldn\u{2019}t be read"
        case .ready: model.lastSyncDate?.formatted(date: .abbreviated, time: .shortened) ?? "Not synced yet"
        }
    }

    private func refresh() {
        loginItem = LaunchAgentManager.state()
        guard let updater else { return }
        checksForUpdates = updater.checksAutomatically
        installsUpdates = updater.installsAutomatically
    }

    private static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
}
