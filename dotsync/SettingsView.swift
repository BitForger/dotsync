//
//  SettingsView.swift
//  dotsync
//

import SwiftUI

struct SettingsView: View {
    enum Pane: String {
        case files, general
    }

    let model: SettingsModel
    /// Nil when this build doesn't update itself.
    let updater: Updater?
    /// Reopens on the pane that was used last.
    @AppStorage("SettingsPane") private var pane = Pane.files

    var body: some View {
        Group {
            switch pane {
            case .files: FilesSettingsView(model: model)
            case .general: GeneralSettingsView(model: model, updater: updater)
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Pane", selection: $pane) {
                    Text("Files").tag(Pane.files)
                    Text("General").tag(Pane.general)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
    }
}
