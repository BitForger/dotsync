//
//  LineDiff.swift
//  dotsync
//

import Foundation

/// A side-by-side comparison of two texts, line by line. No UI, so it can be tested.
nonisolated struct LineDiff: Sendable, Equatable {
    nonisolated struct Line: Sendable, Equatable {
        /// Counted from 1.
        let number: Int
        let text: String
    }

    /// One row of the side-by-side view. A side is nil where it has no matching line.
    nonisolated struct Row: Sendable, Equatable, Identifiable {
        let id: Int
        let left: Line?
        let right: Line?
        let isChanged: Bool
    }

    /// Why two versions can't be shown as text.
    nonisolated enum Unavailable: Error, Equatable {
        case binary, tooLarge
    }

    let rows: [Row]

    static let maxBytes = 1_048_576
    static let maxLines = 5_000

    /// A missing side counts as empty. Lines are compared byte for byte, line ending included.
    static func compare(left: Data?, right: Data?) -> Result<LineDiff, Unavailable> {
        let left = left ?? Data()
        let right = right ?? Data()
        // Size first, so nothing big is decoded.
        guard left.count <= maxBytes, right.count <= maxBytes,
              lineCount(left) <= maxLines, lineCount(right) <= maxLines else { return .failure(.tooLarge) }
        for data in [left, right] where data.contains(0) || String(data: data, encoding: .utf8) == nil {
            return .failure(.binary)
        }

        // Each line keeps its terminator, so a missing final newline shows as a change.
        let leftLines = split(left)
        let rightLines = split(right)

        // Equal lines get equal numbers, which keeps the diff itself cheap.
        var numbers: [[UInt8]: Int] = [:]
        func ids(_ lines: [[UInt8]]) -> [Int] {
            lines.map { line in
                if let id = numbers[line] { return id }
                numbers[line] = numbers.count
                return numbers.count - 1
            }
        }
        let a = ids(leftLines)
        let b = ids(rightLines)

        var prefix = 0
        while prefix < a.count, prefix < b.count, a[prefix] == b[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < a.count - prefix, suffix < b.count - prefix,
              a[a.count - 1 - suffix] == b[b.count - 1 - suffix] { suffix += 1 }

        var removed: Set<Int> = []
        var inserted: Set<Int> = []
        for change in b[prefix..<(b.count - suffix)].difference(from: a[prefix..<(a.count - suffix)]) {
            switch change {
            case .remove(let offset, _, _): removed.insert(prefix + offset)
            case .insert(let offset, _, _): inserted.insert(prefix + offset)
            }
        }

        var rows: [Row] = []
        func line(_ lines: [[UInt8]], _ index: Int) -> Line {
            var bytes = lines[index][...]
            if bytes.last == 0x0A { bytes = bytes.dropLast() }
            if bytes.last == 0x0D { bytes = bytes.dropLast() }
            return Line(number: index + 1, text: String(decoding: bytes, as: UTF8.self))
        }
        var i = 0
        var j = 0
        while i < a.count || j < b.count {
            if i < a.count, j < b.count, !removed.contains(i), !inserted.contains(j) {
                rows.append(Row(id: rows.count, left: line(leftLines, i), right: line(rightLines, j), isChanged: false))
                i += 1
                j += 1
                continue
            }
            // A run of changes: pair removed and added lines in order.
            var lefts: [Int] = []
            var rights: [Int] = []
            while i < a.count, removed.contains(i) { lefts.append(i); i += 1 }
            while j < b.count, inserted.contains(j) { rights.append(j); j += 1 }
            for k in 0..<max(lefts.count, rights.count) {
                rows.append(Row(id: rows.count,
                                left: k < lefts.count ? line(leftLines, lefts[k]) : nil,
                                right: k < rights.count ? line(rightLines, rights[k]) : nil,
                                isChanged: true))
            }
        }
        return .success(LineDiff(rows: rows))
    }

    private static func lineCount(_ data: Data) -> Int {
        var count = 0
        for byte in data where byte == 0x0A { count += 1 }
        return data.last == 0x0A || data.isEmpty ? count : count + 1
    }

    /// Splits after each \n (not on Characters, which treat \r\n as one).
    private static func split(_ data: Data) -> [[UInt8]] {
        var lines: [[UInt8]] = []
        var current: [UInt8] = []
        for byte in data {
            current.append(byte)
            if byte == 0x0A {
                lines.append(current)
                current = []
            }
        }
        if !current.isEmpty { lines.append(current) }
        return lines
    }
}
