//
//  SettingsView.swift
//  dotsync
//
//  Created by Noah on 2/27/26.
//

import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @State private var filesToSync: [String] = []
    @State private var newFile: String = ""
    @State private var listError: String?
    @State private var confirmingReset = false
    /// No settings exist yet; editing here would create them behind the setup question.
    @State private var notSetUp = false
    @State private var loginItem = LoginItemState()
    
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
                    .stroke(Color.primary.opacity(0.1), lineWidth: 1)
            }
            .frame(height: CGFloat(filesToSync.count * 37 + 16).clamped(to: 80...200))
            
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
                    
                    if loginItem.requiresApproval {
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
    }
    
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
    SettingsView()
}
