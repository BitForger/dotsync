import AppKit
import Testing
@testable import dotsync

struct MenuStatusTests {

    private func lines(_ result: SyncResult?) -> [String] {
        MenuStatus.lines(for: result, time: "3:42 PM")
    }

    @Test func beforeTheFirstRun() {
        #expect(MenuStatus.lines(for: nil, time: nil) == ["Not synced yet"])
        #expect(MenuStatus.icon(for: nil) == .ready)
    }

    @Test func successShowsTheTime() {
        let result = SyncResult(uploaded: ["~/a"], skipped: ["~/b"])
        #expect(lines(result) == ["Last synced 3:42 PM"])
        #expect(MenuStatus.icon(for: result) == .ready)
    }

    @Test func unavailableICloud() {
        let result = SyncResult(unavailable: true)
        #expect(lines(result) == ["iCloud Drive is unavailable"])
        #expect(MenuStatus.icon(for: result) == .offline)
    }

    @Test func listsEveryProblem() {
        let result = SyncResult(conflicts: ["~/a"], pending: ["~/c"],
                                failed: [.init(path: "~/b", reason: "is a directory")])
        #expect(lines(result) == ["1 conflict: choose a version below",
                                  "Failed: ~/b (is a directory)",
                                  "Waiting for download: ~/c"])
        #expect(lines(SyncResult(conflicts: ["~/a", "~/b"])) == ["2 conflicts: choose versions below"])
        #expect(MenuStatus.icon(for: result) == .attention)
    }

    @Test func theUpdateItemNamesAnAvailableVersion() {
        #expect(MenuStatus.updateItemTitle(availableVersion: nil) == "Check for Updates\u{2026}")
        #expect(MenuStatus.updateItemTitle(availableVersion: "27.3") == "Update Available: 27.3\u{2026}")
    }

    /// Tests, test mode and local Debug builds must not replace themselves with a release.
    @Test func debugBuildsHaveNoUpdater() {
        #expect(Updater.start() == nil)
    }

    @Test func aPendingDownloadNeedsNoAttention() {
        let result = SyncResult(pending: ["~/c"])
        #expect(lines(result) == ["Waiting for download: ~/c"])
        #expect(MenuStatus.icon(for: result) == .ready)
    }

    @Test func aMacWaitingForSetupNeedsAttention() {
        #expect(MenuStatus.icon(for: SyncResult(needsSetup: true)) == .attention)
    }

    @Test(arguments: MenuBarIcon.allCases)
    func everyIconIsATemplateImage(icon: MenuBarIcon) throws {
        let image = try #require(NSImage(named: icon.rawValue))
        #expect(image.isTemplate)
        #expect(image.size == NSSize(width: 18, height: 18))
    }

    @Test func onlyTheOfflineIconIsDimmed() throws {
        for icon in MenuBarIcon.allCases {
            let image = try #require(NSImage(named: icon.rawValue))
            let bitmap = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
            var strongest: CGFloat = 0
            for x in 0..<bitmap.pixelsWide {
                for y in 0..<bitmap.pixelsHigh {
                    strongest = max(strongest, bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0)
                }
            }
            #expect((strongest < 0.5) == (icon == .offline))
        }
    }

    @Test func reportSaysCompletedOnlyWhenEverythingWasHandled() {
        #expect(SyncResult().report == "Sync completed: no changes")
        #expect(SyncResult(uploaded: ["a"], downloaded: ["b", "c"]).report == "Sync completed: 1 uploaded, 2 downloaded")
        let problems = [
            SyncResult(uploaded: ["a"], conflicts: ["b"]),
            SyncResult(failed: [.init(path: "b", reason: "r")]),
            SyncResult(pending: ["b"]),
            SyncResult(unavailable: true),
        ]
        for result in problems {
            #expect(!result.report.contains("completed"))
        }
        #expect(SyncResult(conflicts: ["a"], pending: ["b"]).report == "Conflict: a\nWaiting for download: b")
    }
}

struct LifecycleTests {

    @Test(arguments: [(-3, 60.0), (0, 60.0), (1, 60.0), (5, 300.0), (90, 5400.0)])
    func intervalIsAtLeastOneMinute(minutes: Int, seconds: Double) {
        #expect(SyncSchedule.interval(minutes: minutes) == seconds)
    }

    @Test func hugeIntervalDoesNotOverflow() {
        #expect(SyncSchedule.interval(minutes: .max) > 0)
    }

    @Test(arguments: [
        (AppInstance(launchDate: old, pid: 20), AppInstance(launchDate: newer, pid: 10)),
        (AppInstance(launchDate: old, pid: 10), AppInstance(launchDate: old, pid: 20)),
        (AppInstance(launchDate: nil, pid: 10), AppInstance(launchDate: nil, pid: 20)),
        (AppInstance(launchDate: nil, pid: 20), AppInstance(launchDate: old, pid: 10)),
    ])
    func onlyTheNewerInstanceExits(older: AppInstance, newest: AppInstance) {
        #expect(!older.shouldExit(others: [newest]))
        #expect(newest.shouldExit(others: [older]))
    }

    @Test func aLoneInstanceStays() {
        #expect(!AppInstance(launchDate: old, pid: 1).shouldExit(others: []))
    }
}
