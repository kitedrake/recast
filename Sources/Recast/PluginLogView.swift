import AppKit
import RecastCore
import SwiftUI

/// Window › Plugin Log: what Recast did with Audio Units (the installed list read, each plugin loaded for a file and
/// where it runs, failures, windows opened), newest first.
struct PluginLogView: View {
    @Environment(AppModel.self) private var model
    @State private var copied = false

    var body: some View {
        Group {
            if model.pluginLog.isEmpty {
                ContentUnavailableView("Nothing logged yet", systemImage: "list.bullet.rectangle",
                                       description: Text("Audio Unit activity appears here: the installed list read from macOS, plugins loading for each file, and anything that goes wrong."))
            } else {
                List(model.pluginLog.reversed()) { entry in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: symbol(entry.kind))
                            .foregroundStyle(color(entry.kind))
                            .frame(width: 16)
                            .accessibilityLabel(entry.kind.rawValue)
                        Text(entry.date, format: .dateTime.hour().minute().second())
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Text(entry.message)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.callout)
                }
            }
        }
        .frame(minWidth: 520, minHeight: 280)
        .toolbar {
            ToolbarItemGroup {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(model.pluginLog.map(\.line).joined(separator: "\n") + "\n", forType: .string)
                    copied = true
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .help("Copies the log as text. It names your files and plugins.")
                .disabled(model.pluginLog.isEmpty)
                Button { PluginLog.shared.clear() } label: { Label("Clear", systemImage: "trash") }
                    .disabled(model.pluginLog.isEmpty)
            }
        }
        .onChange(of: model.pluginLog.count) { copied = false }
    }

    private func symbol(_ kind: PluginLog.Entry.Kind) -> String {
        switch kind {
        case .info: "info.circle"
        case .warning: "exclamationmark.triangle.fill"
        case .error: "exclamationmark.octagon.fill"
        }
    }

    private func color(_ kind: PluginLog.Entry.Kind) -> Color {
        switch kind {
        case .info: .secondary
        case .warning: .orange
        case .error: .red
        }
    }
}

/// Opens the Plugin Log window (a view, so it can reach the openWindow action from a menu).
struct ShowPluginLogButton: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Show Plugin Log") {
            openWindow(id: "plugin-log")
            NSApp.activate()
        }
    }
}
