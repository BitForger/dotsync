//
//  SettingsView.swift
//  dotsync
//
//  Created by Noah on 2/27/26.
//

import ServiceManagement
import SwiftUI

struct SettingsView: View {
    /// Nil when this build doesn't update itself.
    let updater: Updater?
    @State private var filesToSync: [String] = []
    @State private var newFile: String = ""
    @State private var listError: String?
    @State private var confirmingReset = false
    @State private var isDropTarget = false
    /// No settings exist yet; editing here would create them behind the setup question.
    @State private var notSetUp = false
    @State private var loginItem = LoginItemState()
    @State private var checksForUpdates = false
    @State private var installsUpdates = false
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Files to Sync")
                .font(.headline)
            
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(filesToSync.enumerated()), id: \.offset) { index, file in
                        HStack {
                            Image(systemName: "doc.text")
                                .foregroundStyle(.secondary)
                                .frame(width: 20)
                            
                            Text(file)
                                .font(.system(.body, design: .monospaced))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            
                            Spacer()
                            
                            Button(action: { removeFile(file) }) {
                                Image(systemName: "trash")
                                    .foregroundStyle(.red.opacity(0.8))
                            }
                            .buttonStyle(.plain)
                            .help("Remove file")
                            .disabled(notSetUp)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        
                        if index < filesToSync.count - 1 {
                            Divider()
                                .padding(.leading, 12)
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
            .background {
                RoundedRectangle(cornerRadius: 8)
                    .fill(.ultraThinMaterial)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isDropTarget && !notSetUp ? Color.accentColor : Color.primary.opacity(0.1),
                            lineWidth: isDropTarget && !notSetUp ? 2 : 1)
            }
            .frame(height: CGFloat(filesToSync.count * 37 + 16).clamped(to: 80...200))
            .contentShape(Rectangle())
            .dropDestination(for: URL.self) { urls, _ in
                // Links dragged from a browser are URLs too.
                let paths = urls.filter(\.isFileURL).map(\.path)
                guard !paths.isEmpty, !notSetUp else { return false }
                addPicked(paths)
                return true
            } isTargeted: { isDropTarget = $0 }
            
            HStack {
                TextField("Add file path (e.g., ~/.zshrc)", text: $newFile)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(addFile)
                    .onChange(of: newFile) { _, newValue in
                        // Keep the message while the rejected text is still there.
                        if !newValue.isEmpty { listError = nil }
                    }
                
                Button("Add") {
                    addFile()
                }
                .disabled(newFile.isEmpty || notSetUp)
                
                Button("Choose Files…", action: chooseFiles)
                    .disabled(notSetUp)
            }
            
            if notSetUp {
                Text("Set up DotSync from its menu bar icon before changing this list.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            
            if let listError {
                Text(listError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            
            Divider()
            
            GroupBox("Launch Agent") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        // A custom binding, so refreshing the state never calls register/unregister.
                        Toggle("Start at Login", isOn: Binding(
                            get: { loginItem.isEnabled },
                            set: { loginItem = LaunchAgentManager.setEnabled($0) }
                        ))
                        .toggleStyle(.switch)
                        // The login item is real even in test mode.
                        .disabled(Locations.current.isTestMode)
                        
                        Spacer()
                        
                        if loginItem.isEnabled {
                            Text("Installed")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else if loginItem.requiresApproval {
                            Text("Needs approval")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                    
                    if loginItem.requiresApproval || loginItem.errorMessage != nil {
                        Button("Open Login Items Settings…") {
                            SMAppService.openSystemSettingsLoginItems()
                        }
                    }
                    
                    if let message = loginItem.errorMessage {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    
                    Text("When enabled, DotSync will run in the background and sync your files automatically when you log in.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(4)
            }
            
            if let updater {
                GroupBox("Updates") {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("Check for Updates Automatically", isOn: Binding(
                            get: { checksForUpdates },
                            set: { updater.checksAutomatically = $0; refreshUpdates() }
                        ))
                        .toggleStyle(.switch)
                        
                        Toggle("Install Updates Automatically", isOn: Binding(
                            get: { installsUpdates },
                            set: { updater.installsAutomatically = $0; refreshUpdates() }
                        ))
                        .toggleStyle(.switch)
                        .disabled(!checksForUpdates)
                        
                        Text("You have DotSync \(Self.version). Automatic updates are installed when DotSync quits.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
                }
            }
            
            HStack {
                Button("Reset to Defaults") {
                    confirmingReset = true
                }
                .disabled(notSetUp)
                
                Spacer()
            }
        }
        .padding()
        .frame(width: 480)
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            refresh()
        }
        .alert("Reset the file list to defaults?", isPresented: $confirmingReset) {
            Button("Reset", role: .destructive, action: resetToDefaults)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This replaces the list on every Mac that syncs with this iCloud Drive.")
        }
    }
    
    func refresh() {
        let (config, status) = SyncConfig.read()
        filesToSync = config.filesToSync
        notSetUp = status == .absent
        loginItem = LaunchAgentManager.state()
        refreshUpdates()
    }
    
    /// Sparkle's own window can change these too.
    private func refreshUpdates() {
        guard let updater else { return }
        checksForUpdates = updater.checksAutomatically
        installsUpdates = updater.installsAutomatically
    }
    
    private static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    
    func addFile() {
        // Return in the text field gets here even while Add is disabled.
        let (stored, status) = SyncConfig.read()
        notSetUp = status == .absent
        if notSetUp { return }
        var config = stored
        switch PathValidation.adding(newFile, to: config.filesToSync) {
        case .success(let files):
            config.filesToSync = files
            if save(config) { newFile = "" }
        case .failure(let rejection):
            filesToSync = config.filesToSync
            listError = rejection.message
        }
    }
    
    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.message = "Choose files to sync."
        panel.prompt = "Add"
        panel.directoryURL = Locations.current.home
        panel.showsHiddenFiles = true
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.treatsFilePackagesAsDirectories = true
        // Keep the path of a symlinked dotfile, not the path of its target.
        panel.resolvesAliases = false
        
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            if response == .OK { addPicked(panel.urls.map(\.path)) }
        }
        if let window = NSApp.keyWindow {
            panel.beginSheetModal(for: window, completionHandler: finish)
        } else {
            finish(panel.runModal())
        }
    }
    
    private func addPicked(_ paths: [String]) {
        // Read again: the list may have changed since it was shown.
        var (config, status) = SyncConfig.read()
        notSetUp = status == .absent
        if notSetUp { return }
        let (files, rejected) = PathValidation.addingPicked(paths, to: config.filesToSync)
        if files == config.filesToSync {
            filesToSync = files
        } else {
            config.filesToSync = files
            guard save(config) else { return }
        }
        listError = rejected.isEmpty ? nil : rejected.map { "\($0.path): \($0.reason.message)" }.joined(separator: "\n")
    }
    
    func removeFile(_ file: String) {
        var config = SyncConfig.load()
        config.filesToSync = PathValidation.removing(file, from: config.filesToSync)
        save(config)
    }
    
    func resetToDefaults() {
        var config = SyncConfig.load()
        config.filesToSync = SyncConfig.defaultFiles
        save(config)
    }
    
    /// Saves, then shows what is actually stored.
    @discardableResult
    private func save(_ config: SyncConfig) -> Bool {
        config.save()
        filesToSync = SyncConfig.load().filesToSync
        let saved = filesToSync == config.filesToSync
        listError = saved ? nil : "Couldn't save the change."
        return saved
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}

#Preview {
    SettingsView(updater: nil)
}
