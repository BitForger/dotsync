//
//  ConflictModel.swift
//  dotsync
//
//  What the conflict window shows and which buttons work. No UI, so it can be tested.
//

import Foundation
import Observation

@MainActor @Observable
final class ConflictModel {
    nonisolated struct Loaded: Equatable {
        let versions: ConflictVersions
        let diff: Result<LineDiff, LineDiff.Unavailable>

        /// Both sides have the same content, so there is nothing left to choose.
        var matches: Bool {
            versions.local == versions.cloud && !(versions.local?.isEmpty ?? true)
        }
    }

    enum Phase: Equatable {
        case loading
        case failed(String)
        case loaded(Loaded)
    }

    let path: String
    private(set) var phase: Phase = .loading
    private(set) var isResolving = false
    /// Shown inline under the content.
    private(set) var message: String?

    private let load: (String) async throws -> ConflictVersions
    private let resolve: (String, SyncSide, ConflictVersions) async throws -> Void
    private let open: ([URL]) async throws -> Void
    /// Called when the conflict is settled: closes the window and syncs.
    private let finish: () -> Void
    private var generation = 0

    init(path: String,
         load: @escaping (String) async throws -> ConflictVersions,
         resolve: @escaping (String, SyncSide, ConflictVersions) async throws -> Void,
         open: @escaping ([URL]) async throws -> Void,
         finish: @escaping () -> Void) {
        self.path = path
        self.load = load
        self.resolve = resolve
        self.open = open
        self.finish = finish
    }

    var loaded: Loaded? {
        if case .loaded(let loaded) = phase { loaded } else { nil }
    }

    var canKeepThisMac: Bool { canKeep(\.local) }
    var canUseICloud: Bool { canKeep(\.cloud) }
    var canOpen: Bool { loaded != nil && !isResolving }

    /// The engine refuses a missing or empty side.
    private func canKeep(_ side: KeyPath<ConflictVersions, Data?>) -> Bool {
        guard let loaded, !isResolving else { return false }
        return !(loaded.versions[keyPath: side]?.isEmpty ?? true)
    }

    /// Reads both sides again. A slower, older read never overwrites a newer one,
    /// and an unchanged result leaves the view alone.
    func reload() async {
        guard !isResolving else { return }
        generation += 1
        let mine = generation
        let next: Phase
        do {
            let versions = try await load(path)
            let (local, cloud) = (versions.local, versions.cloud)
            let diff = await Task.detached { LineDiff.compare(left: local, right: cloud) }.value
            next = .loaded(Loaded(versions: versions, diff: diff))
        } catch {
            next = .failed(error.localizedDescription)
        }
        guard mine == generation, !isResolving, next != phase else { return }
        phase = next
        // It described what was on screen before.
        message = nil
    }

    func keep(_ side: SyncSide) async {
        guard let shown = loaded?.versions, side == .local ? canKeepThisMac : canUseICloud else { return }
        isResolving = true
        message = nil
        // Whatever is still loading predates this choice.
        generation += 1
        do {
            try await resolve(path, side, shown)
            isResolving = false
            finish()
        } catch SyncError.changedSinceShown {
            isResolving = false
            await reload()
            if let loaded, !loaded.matches {
                message = "The file changed, so the view was updated. Check it and choose again."
            }
        } catch {
            isResolving = false
            message = error.localizedDescription
        }
    }

    func openBoth() async {
        guard let versions = loaded?.versions, canOpen else { return }
        let urls = [versions.local.map { _ in versions.localURL }, versions.cloud.map { _ in versions.cloudURL }]
        message = nil
        do {
            try await open(urls.compactMap { $0 })
        } catch {
            message = "Couldn\u{2019}t open the files: \(error.localizedDescription)"
        }
    }

    func done() {
        finish()
    }
}
