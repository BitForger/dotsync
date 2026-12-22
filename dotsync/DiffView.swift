//
//  DiffView.swift
//  dotsync
//

import SwiftUI

/// Two versions of a file side by side, with changed lines marked.
struct DiffView: View {
    let leftTitle: String
    let rightTitle: String
    let left: Data?
    let right: Data?
    let diff: Result<LineDiff, LineDiff.Unavailable>
    /// Added under the sizes when the versions can't be shown as text.
    var unavailableAdvice: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                heading(leftTitle, data: left)
                heading(rightTitle, data: right)
            }
            Divider()
            switch diff {
            case .success(let diff): rows(diff)
            case .failure(let reason): unavailable(reason)
            }
        }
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
                        cell(row.left, side: leftTitle, marker: "\u{2212}", tint: .red, changed: row.isChanged)
                        cell(row.right, side: rightTitle, marker: "+", tint: .green, changed: row.isChanged)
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

    private func unavailable(_ reason: LineDiff.Unavailable) -> some View {
        func size(_ data: Data?) -> String {
            data.map { ByteCountFormatter.string(fromByteCount: Int64($0.count), countStyle: .file) } ?? "missing"
        }
        let sizes = "\(leftTitle): \(size(left)). \(rightTitle): \(size(right))."
        return NoticeView(
            title: reason == .binary ? "These versions can\u{2019}t be shown as text" : "These versions are too large to compare here",
            detail: unavailableAdvice.map { sizes + "\n" + $0 } ?? sizes)
    }
}

/// A centered title with a line of explanation, for when there is nothing to show.
struct NoticeView: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 6) {
            Text(title).font(.headline)
            Text(detail).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
