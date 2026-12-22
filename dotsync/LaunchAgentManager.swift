//
//  LaunchAgentManager.swift
//  dotsync
//
//  Created by Noah on 2/27/26.
//

import Foundation
import ServiceManagement

/// The part of `SMAppService` used here, so tests never touch the real login item.
protocol LoginItemService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItemService {}

struct LoginItemState: Equatable {
    var isEnabled = false
    var requiresApproval = false
    var errorMessage: String?
}

struct LaunchAgentManager {

    static func state(of service: LoginItemService = SMAppService.mainApp) -> LoginItemState {
        let status = service.status
        return LoginItemState(isEnabled: status == .enabled,
                              requiresApproval: status == .requiresApproval)
    }

    /// Registers or unregisters, then reports what the system says now, which may differ from the request.
    static func setEnabled(_ enabled: Bool,
                           service: LoginItemService = SMAppService.mainApp) -> LoginItemState {
        var failure: Error?
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            failure = error
        }

        var result = state(of: service)
        // Needing approval explains itself in the UI, even if register() also threw.
        if result.isEnabled != enabled && !result.requiresApproval {
            let action = enabled ? "enable" : "disable"
            result.errorMessage = "Couldn't \(action) start at login."
                + (failure.map { " \($0.localizedDescription)" } ?? "")
            if enabled {
                // macOS reports a leftover entry from an older copy only as "Operation not permitted".
                result.errorMessage! += " If DotSync is already listed in Login Items settings,"
                    + " remove it there and try again."
            }
        }
        return result
    }
}
