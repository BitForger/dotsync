import Foundation
import ServiceManagement
import Testing
@testable import dotsync

struct PathValidationTests {

    private func add(_ input: String, to files: [String] = [], home: URL) -> Result<[String], PathValidation.Rejection> {
        PathValidation.adding(input, to: files, home: home.path)
    }

    @Test func trimsWhitespaceAndAppends() throws {
        let sb = try Sandbox()
        #expect(add("  ~/.zshrc \n", to: ["/a"], home: sb.local) == .success(["/a", "~/.zshrc"]))
    }

    @Test(arguments: [
        ("", PathValidation.Rejection.empty),
        ("   \n", .empty),
        ("zshrc", .relative),
        ("./zshrc", .relative),
        ("~other/.zshrc", .relative),
        ("~/a/../b", .parentReference),
        ("/a/..", .parentReference),
        ("..", .parentReference),
        ("/", .rootOrHome),
        ("//./", .rootOrHome),
        ("~", .rootOrHome),
        ("~/", .rootOrHome),
        ("~/.", .rootOrHome),
        ("~/not-there/", .directory),
    ])
    func rejects(input: String, reason: PathValidation.Rejection) throws {
        let sb = try Sandbox()
        #expect(add(input, home: sb.local) == .failure(reason))
    }

    @Test func rejectsHomeSpelledOut() throws {
        let sb = try Sandbox()
        #expect(add(sb.local.path, home: sb.local) == .failure(.rootOrHome))
    }

    @Test func rejectsExistingDirectoryAndLinkToDirectory() throws {
        let sb = try Sandbox()
        let dir = sb.localFile("dir")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: sb.localFile("link"), withDestinationURL: dir)
        #expect(add("~/dir", home: sb.local) == .failure(.directory))
        #expect(add(sb.localFile("link").path, home: sb.local) == .failure(.directory))
    }

    @Test func acceptsExistingAndNotYetExistingFiles() throws {
        let sb = try Sandbox()
        try sb.write(sb.localFile("here"), "x")
        #expect(add("~/here", home: sb.local) == .success(["~/here"]))
        #expect(add("~/.not/yet", home: sb.local) == .success(["~/.not/yet"]))
    }

    @Test func rejectsDuplicatesInEitherSpelling() throws {
        let sb = try Sandbox()
        let full = sb.localFile("x").path
        #expect(add("~/x", to: ["~/x"], home: sb.local) == .failure(.duplicate))
        #expect(add(full, to: ["~/x"], home: sb.local) == .failure(.duplicate))
        #expect(add("~/x", to: [full], home: sb.local) == .failure(.duplicate))
        #expect(add("~//./x", to: ["~/x"], home: sb.local) == .failure(.duplicate))
    }

    @Test func pickedFilesAreAbbreviatedOnlyInsideHome() throws {
        let sb = try Sandbox()
        let home = sb.local.path
        let result = PathValidation.addingPicked([home + "/.ssh/config", home + "-other/x", "/etc/hosts"],
                                                 to: ["~/.zshrc"], home: home)
        #expect(result.files == ["~/.zshrc", "~/.ssh/config", home + "-other/x", "/etc/hosts"])
        #expect(result.rejected.isEmpty)
    }

    @Test func pickedFilesKeepTheirExactNames() throws {
        let sb = try Sandbox()
        let result = PathValidation.addingPicked([sb.localFile("notes ").path], to: [], home: sb.local.path)
        #expect(result.files == ["~/notes "])
    }

    @Test func rejectedPicksDoNotStopTheOthers() throws {
        let sb = try Sandbox()
        try FileManager.default.createDirectory(at: sb.localFile("dir"), withIntermediateDirectories: true)
        let picked = ["a", "dir", "b", "c"].map { sb.localFile($0).path }
        let result = PathValidation.addingPicked(picked, to: [sb.localFile("a").path], home: sb.local.path)
        #expect(result.files == [sb.localFile("a").path, "~/b", "~/c"])
        #expect(result.rejected.map(\.path) == ["~/a", "~/dir"])
        #expect(result.rejected.map(\.reason) == [.duplicate, .directory])
    }

    @Test func removeOnlyDropsThatEntry() {
        // The list passed in is the freshly loaded one, so entries synced from elsewhere survive.
        #expect(PathValidation.removing("/b", from: ["/a", "/b", "/synced", "/b"]) == ["/a", "/synced"])
        #expect(PathValidation.removing("/gone", from: ["/a"]) == ["/a"])
    }
}

private final class FakeLoginItem: LoginItemService {
    var status: SMAppService.Status
    var statusAfterCall: SMAppService.Status
    var error: Error?
    private(set) var calls: [String] = []

    init(_ status: SMAppService.Status, then after: SMAppService.Status, error: Error? = nil) {
        self.status = status
        self.statusAfterCall = after
        self.error = error
    }

    func register() throws { try call("register") }
    func unregister() throws { try call("unregister") }

    private func call(_ name: String) throws {
        calls.append(name)
        status = statusAfterCall
        if let error { throw error }
    }
}

@MainActor
struct LoginItemTests {
    private let failure = NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "nope"])

    @Test func readingStateNeverRegisters() {
        let item = FakeLoginItem(.requiresApproval, then: .enabled)
        #expect(LaunchAgentManager.state(of: item) == LoginItemState(requiresApproval: true))
        #expect(item.calls.isEmpty)
    }

    @Test func enableAndDisable() {
        let on = FakeLoginItem(.notRegistered, then: .enabled)
        #expect(LaunchAgentManager.setEnabled(true, service: on) == LoginItemState(isEnabled: true))
        #expect(on.calls == ["register"])
        let off = FakeLoginItem(.enabled, then: .notRegistered)
        #expect(LaunchAgentManager.setEnabled(false, service: off) == LoginItemState())
        #expect(off.calls == ["unregister"])
    }

    @Test func failedRegisterStaysOffAndReportsError() {
        let item = FakeLoginItem(.notRegistered, then: .notRegistered, error: failure)
        let state = LaunchAgentManager.setEnabled(true, service: item)
        #expect(!state.isEnabled)
        #expect(state.errorMessage?.contains("nope") == true)
        #expect(state.errorMessage?.contains("remove it there") == true)
    }

    @Test func failedUnregisterStaysOnAndReportsError() {
        let item = FakeLoginItem(.enabled, then: .enabled, error: failure)
        let state = LaunchAgentManager.setEnabled(false, service: item)
        #expect(state.isEnabled)
        #expect(state.errorMessage?.contains("nope") == true)
        #expect(state.errorMessage?.contains("remove it there") == false)
    }

    @Test func approvalNeededIsNotShownAsEnabled() {
        let item = FakeLoginItem(.notRegistered, then: .requiresApproval, error: failure)
        #expect(LaunchAgentManager.setEnabled(true, service: item) == LoginItemState(requiresApproval: true))
    }

    @Test func silentNonEffectIsReported() {
        let item = FakeLoginItem(.notFound, then: .notFound)
        #expect(LaunchAgentManager.setEnabled(true, service: item).errorMessage != nil)
    }
}
