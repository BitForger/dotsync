import Foundation
import Testing
@testable import dotsync

@MainActor
struct ConflictModelTests {

    private func versions(_ local: String?, _ cloud: String?) -> ConflictVersions {
        ConflictVersions(path: "~/.zshrc", local: local.map { Data($0.utf8) }, cloud: cloud.map { Data($0.utf8) },
                         localURL: URL(fileURLWithPath: "/home/.zshrc"), cloudURL: URL(fileURLWithPath: "/icloud/.zshrc"))
    }

    /// Hands out `reads` in order and records what the model asked the engine to do.
    @MainActor final class Fakes {
        var reads: [Result<ConflictVersions, Error>]
        var resolveResults: [Error?] = []
        var resolved: [(SyncSide, ConflictVersions)] = []
        var opened: [[URL]] = []
        var finished = 0
        var openError: Error?

        init(_ reads: [Result<ConflictVersions, Error>]) { self.reads = reads }

        func model() -> ConflictModel {
            ConflictModel(
                path: "~/.zshrc",
                load: { _ in
                    let next = self.reads.count > 1 ? self.reads.removeFirst() : self.reads[0]
                    return try next.get()
                },
                resolve: { _, side, shown in
                    self.resolved.append((side, shown))
                    if !self.resolveResults.isEmpty, let error = self.resolveResults.removeFirst() { throw error }
                },
                open: { urls in
                    self.opened.append(urls)
                    if let error = self.openError { throw error }
                },
                finish: { self.finished += 1 })
        }
    }

    @Test func loadsAndEnablesBothChoices() async {
        let fakes = Fakes([.success(versions("a\n", "b\n"))])
        let model = fakes.model()
        #expect(model.phase == .loading)
        #expect(!model.canKeepThisMac && !model.canOpen)
        await model.reload()
        #expect(model.loaded != nil)
        #expect(model.canKeepThisMac && model.canUseICloud && model.canOpen)
    }

    @Test func aMissingOrEmptySideCannotBeKept() async {
        let fakes = Fakes([.success(versions(nil, "b\n"))])
        let model = fakes.model()
        await model.reload()
        #expect(!model.canKeepThisMac && model.canUseICloud)
        fakes.reads = [.success(versions("a\n", ""))]
        await model.reload()
        #expect(model.canKeepThisMac && !model.canUseICloud)
        await model.keep(.cloud)
        #expect(fakes.resolved.isEmpty)
    }

    @Test func keepingPassesTheShownVersionsAndFinishes() async throws {
        let shown = versions("a\n", "b\n")
        let fakes = Fakes([.success(shown)])
        let model = fakes.model()
        await model.reload()
        await model.keep(.local)
        #expect(fakes.resolved.count == 1)
        #expect(fakes.resolved[0].0 == .local)
        #expect(fakes.resolved[0].1 == shown)
        #expect(fakes.finished == 1)
        #expect(!model.isResolving)
    }

    @Test func aChangedFileReloadsAndAllowsChoosingAgain() async {
        let fakes = Fakes([.success(versions("a\n", "b\n")), .success(versions("a2\n", "b\n"))])
        fakes.resolveResults = [SyncError.changedSinceShown]
        let model = fakes.model()
        await model.reload()
        await model.keep(.cloud)
        #expect(fakes.finished == 0)
        #expect(model.loaded?.versions == versions("a2\n", "b\n"))
        #expect(model.message?.contains("changed") == true)
        #expect(model.canKeepThisMac && model.canUseICloud)
        fakes.reads = [.success(versions("b\n", "b\n"))]
        await model.reload()
        #expect(model.message == nil)
    }

    @Test func aFailedReloadAfterAChangeDoesNotClaimTheViewWasUpdated() async {
        let fakes = Fakes([.success(versions("a\n", "b\n")), .failure(SyncError.pending)])
        fakes.resolveResults = [SyncError.changedSinceShown]
        let model = fakes.model()
        await model.reload()
        await model.keep(.local)
        #expect(model.phase == .failed(SyncError.pending.localizedDescription))
        #expect(model.message == nil)
    }

    @Test func otherErrorsAreShownInline() async {
        let fakes = Fakes([.success(versions("a\n", "b\n"))])
        fakes.resolveResults = [SyncError.unavailable]
        let model = fakes.model()
        await model.reload()
        await model.keep(.local)
        #expect(model.message == SyncError.unavailable.localizedDescription)
        #expect(fakes.finished == 0)
        #expect(model.canKeepThisMac)
    }

    @Test func identicalContentOffersDone() async {
        let fakes = Fakes([.success(versions("a\n", "b\n"))])
        let model = fakes.model()
        await model.reload()
        #expect(model.loaded?.matches == false)
        fakes.reads = [.success(versions("same\n", "same\n"))]
        await model.reload()
        #expect(model.loaded?.matches == true)
        model.done()
        #expect(fakes.finished == 1)
    }

    @Test func twoEmptySidesDoNotCountAsMatching() async {
        let fakes = Fakes([.success(versions("", ""))])
        let model = fakes.model()
        await model.reload()
        #expect(model.loaded?.matches == false)
    }

    @Test func aFailedReadIsShown() async {
        let fakes = Fakes([.failure(SyncError.unavailable)])
        let model = fakes.model()
        await model.reload()
        #expect(model.phase == .failed(SyncError.unavailable.localizedDescription))
        #expect(!model.canKeepThisMac && !model.canOpen)
    }

    @Test func anOlderReadNeverOverwritesANewerOne() async {
        let slow = versions("old\n", "b\n")
        let fast = versions("new\n", "b\n")
        var releaseSlow: CheckedContinuation<Void, Never>?
        var calls = 0
        let model = ConflictModel(
            path: "~/.zshrc",
            load: { _ in
                calls += 1
                if calls == 1 {
                    await withCheckedContinuation { releaseSlow = $0 }
                    return slow
                }
                return fast
            },
            resolve: { _, _, _ in }, open: { _ in }, finish: {})
        let first = Task { await model.reload() }
        while releaseSlow == nil { await Task.yield() }
        await model.reload()
        releaseSlow?.resume()
        await first.value
        #expect(model.loaded?.versions == fast)
    }

    @Test func opensOnlyTheSidesThatExist() async {
        let fakes = Fakes([.success(versions("a\n", nil))])
        let model = fakes.model()
        await model.reload()
        await model.openBoth()
        #expect(fakes.opened == [[URL(fileURLWithPath: "/home/.zshrc")]])
        #expect(model.message == nil)
    }

    @Test func aFailureToOpenIsShown() async {
        let fakes = Fakes([.success(versions("a\n", "b\n"))])
        fakes.openError = CocoaError(.fileNoSuchFile)
        let model = fakes.model()
        await model.reload()
        await model.openBoth()
        #expect(model.message != nil)
    }
}
