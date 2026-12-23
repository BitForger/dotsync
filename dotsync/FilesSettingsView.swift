//
//  FilesSettingsView.swift
//  dotsync
//

import SwiftUI

struct FilesSettingsView: View {
    @Bindable var model: SettingsModel
    @State private var isEnteringPath = false
    @State private var isConfirmingReset = false
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        VStack(alignment: .leading) {
            if model.isEditable {
                Text("These files, and this list, are kept the same on all your Macs.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                GroupBox {
                    VStack(spacing: 0) {
                        list
                        Divider()
                        controls.padding(8)
                    }
                }
            } else {
                SettingsUnavailableView(availability: model.availability, setUp: model.actions.setUp)
            }
        }
        .scenePadding()
        .frame(width: SettingsWindow.width, height: 420)
        .sheet(isPresented: $isEnteringPath) { AddPathView(model: model) }
        .alert("Couldn\u{2019}t Update the List", isPresented: isShowingError) {
            Button("OK") {}
        } message: {
            Text(model.errorMessage ?? "")
        }
        .alert("Reset the file list to defaults?", isPresented: $isConfirmingReset) {
            Button("Reset", role: .destructive, action: model.resetFiles)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This replaces the list on every Mac that syncs with this iCloud Drive.")
        }
    }

    private var isShowingError: Binding<Bool> {
        Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })
    }

    private var list: some View {
        List(model.rows, selection: $model.selection) { row in
            FileRow(row: row) { model.actions.reviewConflict(row.path) }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .overlay {
            if model.rows.isEmpty {
                ContentUnavailableView("No Files", systemImage: "doc.badge.plus",
                                       description: Text("Click Add, or drag files here from Finder."))
            }
        }
        .contextMenu(forSelectionType: String.self) { paths in
            if !paths.isEmpty {
                if let path = paths.first, paths.count == 1, FileStatus(of: path, in: model.lastResult) == .conflict {
                    Button("Review Conflict\u{2026}") { model.actions.reviewConflict(path) }
                    Divider()
                }
                Button("Remove from List") { remove(paths) }
            }
        }
        .onDeleteCommand { remove(model.selection) }
        .dropDestination(for: URL.self) { urls, _ in
            // Links dragged from a browser are URLs too.
            let paths = urls.filter(\.isFileURL).map(\.path)
            guard !paths.isEmpty else { return false }
            model.addPicked(paths)
            return true
        }
    }

    private var controls: some View {
        HStack {
            Menu("Add", systemImage: "plus") {
                Button("Choose Files\u{2026}", action: chooseFiles)
                Button("Enter Path\u{2026}") { isEnteringPath = true }
            }
            .fixedSize()

            Button("Remove", systemImage: "minus") { remove(model.selection) }
                .disabled(model.selection.isEmpty)
                .help("Stop syncing the selected files. Existing copies are kept.")

            Spacer()

            if let removed = model.removedDescription {
                Text("Removed \(removed)")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help("Existing copies were kept.")
                Button("Undo", action: undoRemoval)
            }

            Menu("More", systemImage: "ellipsis.circle") {
                Button("Reset File List\u{2026}") { isConfirmingReset = true }
            }
            .labelStyle(.iconOnly)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .labelStyle(.titleAndIcon)
    }

    private func remove(_ paths: Set<String>) {
        guard model.remove(paths) else { return }
        // Only the last removal can be undone.
        undoManager?.removeAllActions(withTarget: model)
        undoManager?.registerUndo(withTarget: model) { model in
            MainActor.assumeIsolated { model.undoRemoval() }
        }
        undoManager?.setActionName("Remove")
    }

    private func undoRemoval() {
        undoManager?.removeAllActions(withTarget: model)
        model.undoRemoval()
    }

    private func chooseFiles() {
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
            if response == .OK { model.addPicked(panel.urls.map(\.path)) }
        }
        if let window = NSApp.keyWindow {
            panel.beginSheetModal(for: window, completionHandler: finish)
        } else {
            finish(panel.runModal())
        }
    }
}

private struct FileRow: View {
    let row: SettingsModel.Row
    let review: () -> Void

    var body: some View {
        LabeledContent {
            HStack {
                Label {
                    Text(row.status.title).lineLimit(1)
                } icon: {
                    Image(systemName: row.status.symbol).foregroundStyle(tint)
                }
                .help(row.status.explanation)

                if row.status == .conflict {
                    Button("Review\u{2026}", action: review)
                }
            }
        } label: {
            Text(row.path)
                .monospaced()
                .lineLimit(1)
                .truncationMode(.middle)
                .help(row.path)
        }
        .padding(.vertical, 4)
        // Otherwise the separator starts at the status text.
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }

    private var tint: Color {
        switch row.status {
        case .conflict: .orange
        case .failed: .red
        case .inSync: .green
        case .notSynced, .waiting, .missing: .secondary
        }
    }
}

private struct SettingsUnavailableView: View {
    let availability: SettingsModel.Availability
    let setUp: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(detail)
        } actions: {
            if availability == .notSetUp {
                Button("Set Up DotSync\u{2026}", action: setUp)
            }
        }
    }

    private var title: String {
        switch availability {
        case .ready: ""
        case .iCloudOff: "iCloud Drive Is Unavailable"
        case .notSetUp: "DotSync Isn\u{2019}t Set Up Yet"
        case .downloading: "Waiting for iCloud"
        case .unreadable: "Couldn\u{2019}t Read the File List"
        }
    }

    private var symbol: String {
        switch availability {
        case .ready, .notSetUp: "laptopcomputer"
        case .iCloudOff: "icloud.slash"
        case .downloading: "icloud.and.arrow.down"
        case .unreadable: "exclamationmark.triangle"
        }
    }

    private var detail: String {
        switch availability {
        case .ready: ""
        case .iCloudOff: "Turn on iCloud Drive in System Settings to sync your files."
        case .notSetUp: "No DotSync settings were found in iCloud Drive."
        case .downloading: "Your file list appears here when it has downloaded."
        case .unreadable: "The DotSync settings in iCloud Drive are damaged or can\u{2019}t be opened."
        }
    }
}

private struct AddPathView: View {
    let model: SettingsModel
    @State private var path = ""
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            TextField("Path:", text: $path, prompt: Text("~/.zshrc"))
                .onSubmit(add)
                .onChange(of: path) { problem = nil }
            Text(problem ?? "The file doesn\u{2019}t have to exist on this Mac yet.")
                .font(.callout)
                .foregroundStyle(problem == nil ? Color.secondary : .red)
                .fixedSize(horizontal: false, vertical: true)
        }
        .scenePadding()
        .frame(width: 400)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", role: .cancel) { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Add", action: add).disabled(path.isEmpty)
            }
        }
    }

    private func add() {
        problem = model.add(path)
        if problem == nil { dismiss() }
    }
}
