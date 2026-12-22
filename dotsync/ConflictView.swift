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
            notice("Couldn\u{2019}t read the file", reason)
        case .loaded(let loaded):
            if loaded.matches {
                notice("The versions now match", "This Mac and iCloud have the same content. Nothing is left to choose.")
            } else {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        heading("This Mac", data: loaded.versions.local)
                        heading("iCloud", data: loaded.versions.cloud)
                    }
                    Divider()
                    switch loaded.diff {
                    case .success(let diff): rows(diff)
                    case .failure(let reason): unavailable(reason, loaded.versions)
                    }
                }
            }
        }
    }

    private func notice(_ title: String, _ detail: String) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.headline)
            Text(detail).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func heading(_ title: String, data: Data?) -> some View {
        let state = data == nil ? " (Missing)" : data!.isEmpty ? " (Empty)" : ""
        return Text(title + state)
            .font(.headline)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func rows(_ diff: LineDiff) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(diff.rows) { row in
                    HStack(alignment: .top, spacing: 0) {
                        cell(row.left, side: "This Mac", marker: "\u{2212}", tint: .red, changed: row.isChanged)
                        cell(row.right, side: "iCloud", marker: "+", tint: .green, changed: row.isChanged)
                    }
                }
            }
            .textSelection(.enabled)
        }
    }

    private func cell(_ line: LineDiff.Line?, side: String, marker: String, tint: Color, changed: Bool) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text(line.map { String($0.number) } ?? "")
                .foregroundStyle(.secondary)
                .frame(width: 36, alignment: .trailing)
            Text(changed && line != nil ? marker : " ")
                .foregroundStyle(.secondary)
            // An empty Text has no height, which would collapse a blank line.
            Text(line.map { $0.text.isEmpty ? " " : $0.text } ?? " ")
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(.body, design: .monospaced))
        .padding(.horizontal, 6)
        .padding(.vertical, 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(changed && line != nil ? tint.opacity(0.18) : .clear)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line.map { "\(side), line \($0.number)\(changed ? ", changed" : ""): \($0.text.isEmpty ? "blank" : $0.text)" } ?? "")
        .accessibilityHidden(line == nil)
    }

    private func unavailable(_ reason: LineDiff.Unavailable, _ versions: ConflictVersions) -> some View {
        func size(_ data: Data?) -> String {
            data.map { ByteCountFormatter.string(fromByteCount: Int64($0.count), countStyle: .file) } ?? "missing"
        }
        return notice(
            reason == .binary ? "These versions can\u{2019}t be shown as text" : "These versions are too large to compare here",
            "This Mac: \(size(versions.local)). iCloud: \(size(versions.cloud)).\nOpen both to compare them in an editor.")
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
