import Foundation
import Testing
@testable import dotsync

struct LineDiffTests {
    private func rows(_ left: String?, _ right: String?) throws -> [LineDiff.Row] {
        try LineDiff.compare(left: left.map { Data($0.utf8) }, right: right.map { Data($0.utf8) }).get().rows
    }

    /// Row summary: "=" unchanged, "~" changed; then left and right as "number:text" or "-".
    private func describe(_ rows: [LineDiff.Row]) -> [String] {
        func side(_ line: LineDiff.Line?) -> String { line.map { "\($0.number):\($0.text)" } ?? "-" }
        return rows.map { "\($0.isChanged ? "~" : "=") \(side($0.left)) | \(side($0.right))" }
    }

    @Test func identicalTextHasNoChangedRows() throws {
        let result = try rows("a\nb\n", "a\nb\n")
        #expect(describe(result) == ["= 1:a | 1:a", "= 2:b | 2:b"])
        #expect(result.map(\.id) == [0, 1])
    }

    @Test func emptyDataHasNoRows() throws {
        #expect(try rows("", "").isEmpty)
        #expect(try rows(nil, nil).isEmpty)
    }

    @Test func aMissingSideCountsAsEmpty() throws {
        #expect(describe(try rows(nil, "a\nb")) == ["~ - | 1:a", "~ - | 2:b"])
        #expect(describe(try rows("a\n", nil)) == ["~ 1:a | -"])
        #expect(try rows(nil, "") .isEmpty)
    }

    @Test func insertion() throws {
        #expect(describe(try rows("a\nc\n", "a\nb\nc\n")) == ["= 1:a | 1:a", "~ - | 2:b", "= 2:c | 3:c"])
    }

    @Test func deletion() throws {
        #expect(describe(try rows("a\nb\nc\n", "a\nc\n")) == ["= 1:a | 1:a", "~ 2:b | -", "= 3:c | 2:c"])
    }

    @Test func replacementWithUnevenCounts() throws {
        #expect(describe(try rows("a\nx\ny\nz\nd\n", "a\nP\nQ\nd\n"))
                == ["= 1:a | 1:a", "~ 2:x | 2:P", "~ 3:y | 3:Q", "~ 4:z | -", "= 5:d | 4:d"])
        #expect(describe(try rows("a\nx\nd\n", "a\nP\nQ\nR\nd\n"))
                == ["= 1:a | 1:a", "~ 2:x | 2:P", "~ - | 3:Q", "~ - | 4:R", "= 3:d | 5:d"])
    }

    @Test func aChangeInTheMiddleKeepsLineNumbers() throws {
        let left = (1...10).map { "line \($0)" }.joined(separator: "\n") + "\n"
        let right = left.replacingOccurrences(of: "line 5\n", with: "five\nfive and a half\n")
        let result = try rows(left, right)
        #expect(result.count == 11)
        #expect(describe(result)[3] == "= 4:line 4 | 4:line 4")
        #expect(describe(result)[4] == "~ 5:line 5 | 5:five")
        #expect(describe(result)[5] == "~ - | 6:five and a half")
        #expect(describe(result)[6] == "= 6:line 6 | 7:line 6")
        #expect(describe(result)[10] == "= 10:line 10 | 11:line 10")
    }

    @Test func lineEndingsDifferenceIsAChange() throws {
        let result = try rows("a\r\nb\r\n", "a\nb\n")
        #expect(describe(result) == ["~ 1:a | 1:a", "~ 2:b | 2:b"])
        #expect(try rows("a\r\nb\n", "a\r\nb\n").allSatisfy { !$0.isChanged })
    }

    @Test func finalNewlineOnlyIsAChangeOnTheLastRow() throws {
        #expect(describe(try rows("a\nb\n", "a\nb")) == ["= 1:a | 1:a", "~ 2:b | 2:b"])
        #expect(describe(try rows("a", "a\n")) == ["~ 1:a | 1:a"])
        #expect(describe(try rows("a\n", "a\n\n")) == ["= 1:a | 1:a", "~ - | 2:"])
    }

    @Test func unicodeNormalizationDifferenceIsAChange() throws {
        let composed = "caf\u{E9}\n"
        let decomposed = "cafe\u{301}\n"
        #expect(composed == decomposed)
        #expect(try rows(composed, decomposed).map(\.isChanged) == [true])
    }

    @Test func nulMeansBinary() {
        let result = LineDiff.compare(left: Data([0x61, 0x00, 0x62]), right: Data("a".utf8))
        #expect(result == .failure(.binary))
        #expect(LineDiff.compare(left: Data("a".utf8), right: Data([0])) == .failure(.binary))
    }

    @Test func invalidUTF8MeansBinary() {
        #expect(LineDiff.compare(left: Data([0xFF, 0xFE, 0x41]), right: nil) == .failure(.binary))
    }

    @Test func tooManyBytesIsTooLarge() {
        let big = Data(repeating: 0x61, count: LineDiff.maxBytes + 1)
        #expect(LineDiff.compare(left: big, right: nil) == .failure(.tooLarge))
        #expect(LineDiff.compare(left: nil, right: big) == .failure(.tooLarge))
        #expect(throws: Never.self) { try LineDiff.compare(left: big.dropLast(), right: nil).get() }
    }

    @Test func tooManyLinesIsTooLarge() {
        let lines = { (n: Int) in Data(String(repeating: "\n", count: n).utf8) }
        #expect(LineDiff.compare(left: lines(LineDiff.maxLines + 1), right: nil) == .failure(.tooLarge))
        #expect(LineDiff.compare(left: nil, right: lines(LineDiff.maxLines + 1)) == .failure(.tooLarge))
        #expect((try? LineDiff.compare(left: lines(LineDiff.maxLines), right: nil).get().rows.count) == LineDiff.maxLines)
        // No final newline: the last line still counts.
        let unterminated = Data((String(repeating: "\n", count: LineDiff.maxLines) + "x").utf8)
        #expect(LineDiff.compare(left: unterminated, right: nil) == .failure(.tooLarge))
    }

    @Test func entirelyDifferentMaximumSizeFilesAreFast() throws {
        let left = Data((0..<LineDiff.maxLines).map { "left \($0)\n" }.joined().utf8)
        let right = Data((0..<LineDiff.maxLines).map { "right \($0)\n" }.joined().utf8)
        let start = ContinuousClock.now
        let rows = try LineDiff.compare(left: left, right: right).get().rows
        let elapsed = ContinuousClock.now - start
        print("worst-case diff time: \(elapsed)")
        #expect(rows.count == LineDiff.maxLines)
        #expect(rows.allSatisfy { $0.isChanged })
        #expect(elapsed < .seconds(2))
    }
}
