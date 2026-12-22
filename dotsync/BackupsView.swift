//
//  BackupsView.swift
//  dotsync
//

import SwiftUI

struct BackupsView: View {
    let model: BackupsModel

    var body: some View {
        HSplitView {
            sidebar
                .frame(minWidth: 220, idealWidth: 260, maxWidth: 300)
            detail
                .frame(minWidth: 480, maxWidth: .infinity)
        }
        .frame(minWidth: 800, minHeight: 400)
    }

    @ViewBuilder private var sidebar: some View {
        switch model.files {
        case .loading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let reason):
            NoticeView(title: "Couldn\u{2019}t list the backups", detail: reason)
        case .loaded(let files):
            if files.isEmpty {
                NoticeView(title: "No backups yet", detail: "DotSync saves a copy here before it replaces a file.")
            } else {
                List(selection: Binding(get: { model.selection }, set: { model.select($0) })) {
                    ForEach(files) { file in
                        Section {
                            ForEach(file.backups) { backup in
                                row(backup)
                                    .tag(BackupsModel.Selection(path: file.path, backupName: backup.name))
                            }
                        } header: {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(file.path).font(.headline)
                                if !file.isSynced {
                                    Text("Not synced").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .disabled(model.isRestoring)
            }
        }
    }

    private func row(_ backup: Backup) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(backup.date.formatted(date: .abbreviated, time: .standard))
            Text(backup.side == .local ? "From this Mac" : "From iCloud")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var detail: some View {
        switch model.detail {
        case .none:
            VStack(spacing: 0) {
                NoticeView(title: "Choose a backup", detail: "Pick a version on the left to compare it with the file on this Mac.")
                if model.message != nil { Divider(); footer }
            }
        case .loading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let reason):
            NoticeView(title: "Couldn\u{2019}t read the backup", detail: reason)
        case .loaded(let comparison):
            VStack(spacing: 0) {
                DiffView(leftTitle: "On This Mac Now",
                         rightTitle: "Backup, " + comparison.backup.date.formatted(date: .abbreviated, time: .standard),
                         left: comparison.versions.current, right: comparison.versions.backup, diff: comparison.diff)
                Divider()
                footer
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let message = model.message {
                Text(message.text)
                    .foregroundStyle(message.isError ? Color.red : Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if model.comparison?.isCurrent == true {
                Text("This Mac already has this version.").foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Restore This Version") { Task { await model.restoreSelected() } }
                    .disabled(!model.canRestore)
            }
            if model.comparison?.isCurrent == false {
                Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
    }

    private var note: String {
        let base = "The version on this Mac now is backed up first."
        return model.selectedFile?.isSynced == true
            ? base + " The next sync sends the restored version to your other Macs."
            : base
    }
}
