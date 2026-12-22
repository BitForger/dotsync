//
//  ConflictView.swift
//  dotsync
//

import SwiftUI
import UniformTypeIdentifiers

struct ConflictView: View {
    let model: ConflictModel

    var body: some View {
        VStack(spacing: 0) {
            content
            Divider()
            footer
        }
        .frame(minWidth: 600, minHeight: 360)
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .loading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let reason):
            NoticeView(title: "Couldn\u{2019}t read the file", detail: reason)
        case .loaded(let loaded):
            if loaded.matches {
                NoticeView(title: "The versions now match", detail: "This Mac and iCloud have the same content. Nothing is left to choose.")
            } else {
                DiffView(leftTitle: "This Mac", rightTitle: "iCloud",
                         left: loaded.versions.local, right: loaded.versions.cloud, diff: loaded.diff,
                         unavailableAdvice: "Open both to compare them in an editor.")
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let message = model.message {
                Text(message).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if model.loaded?.matches == true {
                    Spacer()
                    Button("Done") { model.done() }
                } else {
                    Button("Open Both in Editor") { Task { await model.openBoth() } }
                        .disabled(!model.canOpen)
                    Spacer()
                    Button("Keep This Mac\u{2019}s Version") { Task { await model.keep(.local) } }
                        .disabled(!model.canKeepThisMac)
                    Button("Use iCloud Version") { Task { await model.keep(.cloud) } }
                        .disabled(!model.canUseICloud)
                }
            }
            if model.loaded?.matches != true {
                Text("The version that is replaced is backed up on this Mac.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
    }

    /// Plain-text dotfiles have no extension, so ask for the app that opens plain text.
    static func openInTextEditor(_ urls: [URL]) async throws {
        guard !urls.isEmpty else { return }
        let workspace = NSWorkspace.shared
        let app = workspace.urlForApplication(toOpen: .plainText)
            ?? workspace.urlForApplication(withBundleIdentifier: "com.apple.TextEdit")
        guard let app else { throw CocoaError(.fileNoSuchFile, userInfo: [NSLocalizedDescriptionKey: "no text editor found"]) }
        try await workspace.open(urls, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }
}
