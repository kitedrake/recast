import AppKit
import RecastCore
import SwiftUI

/// The floating glass bar: format, quality, destination and the Convert button.
struct ConvertBar: View {
    @Environment(AppModel.self) private var model
    @State private var naming = false
    @State private var presetName = ""

    /// How much the bar gives up so that every control stays inside a narrow window (the settings open, say).
    private enum Fit {
        /// Everything in full.
        case full
        /// The Convert button shows only its symbol.
        case compact
        /// The destination does too.
        case tight
        /// Smaller gaps, no format symbol, a long quality cut short and only the essentials of the result.
        case tightest
    }

    var body: some View {
        GlassEffectContainer {
            ViewThatFits(in: .horizontal) {
                bar(.full)
                bar(.compact)
                bar(.tight)
                bar(.tightest)
            }
            .glassEffect(.regular, in: .capsule)
        }
        .alert("Save Preset", isPresented: $naming) {
            TextField("Name", text: $presetName)
            Button("Save") { model.savePreset(named: presetName) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saves the format, quality, audio, processing, volume and tag settings. Where files go isn't part of a preset.")
        }
    }

    private func bar(_ fit: Fit) -> some View {
        HStack(spacing: fit == .tightest ? 6 : 10) {
            formatMenu(fit)
            qualityMenu(fit)
            destinationMenu(fit)
            Spacer(minLength: 6)
            summary(fit)
            convertButton(fit)
        }
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
    }

    private func formatMenu(_ fit: Fit) -> some View {
        Menu {
            Button {
                model.settings.keepFormat = true
            } label: {
                if model.settings.keepFormat { Image(systemName: "checkmark") }
                Text("Same as Source")
                Text("Each file keeps its format. For processing.")
            }
            Section("Lossless") {
                ForEach(OutputFormat.lossless) { format in formatButton(format) }
            }
            Section("Compressed") {
                ForEach(OutputFormat.compressed) { format in formatButton(format) }
            }
            Divider()
            Menu("Presets") {
                ForEach(Preset.builtIn) { preset in presetButton(preset) }
                if !model.userPresets.isEmpty {
                    Divider()
                    ForEach(model.userPresets) { preset in presetButton(preset) }
                }
                Divider()
                Button("Save Current Settings as Preset…") {
                    presetName = ""
                    naming = true
                }
                if !model.userPresets.isEmpty {
                    Menu("Delete Preset") {
                        ForEach(model.userPresets) { preset in
                            Button(preset.name) { model.deletePreset(preset) }
                        }
                    }
                }
            }
        } label: {
            let label = Label(model.settings.keepFormat ? "Same Format" : model.settings.format.title,
                              systemImage: model.settings.keepFormat ? "equal.circle" : model.settings.format.isLossless ? "waveform" : "waveform.path")
                .fontWeight(.semibold)
            if fit == .tightest { label.labelStyle(.titleOnly) } else { label }
        }
        .menuStyle(.button)
        .buttonStyle(.glass)
        .fixedSize()
        .help("Output format")
        .disabled(model.isConverting)
    }

    private func formatButton(_ format: OutputFormat) -> some View {
        Button {
            model.settings.keepFormat = false
            model.settings.format = format
        } label: {
            if !model.settings.keepFormat, model.settings.format == format { Image(systemName: "checkmark") }
            Text(format.title)
            Text(format.summary)
        }
    }

    private func presetButton(_ preset: Preset) -> some View {
        Button {
            model.apply(preset)
        } label: {
            if model.isCurrent(preset) { Image(systemName: "checkmark") }
            Text(preset.name)
        }
    }

    private func qualityMenu(_ fit: Fit) -> some View {
        let settings = model.settings
        return Menu {
            if settings.keepFormat {
                Text("Lossless files keep their bit depth, compressed files about their bit rate.")
            }
            ForEach(settings.keepFormat ? [] : settings.format.qualityChoices) { choice in
                Button {
                    model.settings = choice.applied(to: model.settings)
                } label: {
                    if choice.isSelected(in: settings) { Image(systemName: "checkmark") }
                    Text(choice.title)
                    if !choice.detail.isEmpty { Text(choice.detail) }
                }
            }
            Divider()
            Button("Custom…") { model.showInspector = true }
        } label: {
            Text(settings.qualitySummary)
                .lineLimit(1)
                .frame(maxWidth: fit == .tightest ? 100 : nil)
        }
        .menuStyle(.button)
        .buttonStyle(.glass)
        .fixedSize(horizontal: fit != .tightest, vertical: true)
        .help("Quality: \(settings.qualitySummary)")
        .disabled(model.isConverting)
    }

    private func destinationMenu(_ fit: Fit) -> some View {
        Menu {
            Button {
                model.settings.destination = .nextToOriginal
            } label: {
                if model.settings.destination == .nextToOriginal { Image(systemName: "checkmark") }
                Text("Next to Originals")
            }
            if !model.recentFolders.isEmpty {
                Section("Folders") {
                    ForEach(model.recentFolders, id: \.self) { path in
                        Button {
                            model.useFolder(path)
                        } label: {
                            if model.settings.destination == .folder && model.settings.folderPath == path { Image(systemName: "checkmark") }
                            Text(FileManager.default.displayName(atPath: path))
                            Text((path as NSString).abbreviatingWithTildeInPath)
                        }
                    }
                }
            }
            Button("Choose Folder…") { model.chooseFolder() }
            Divider()
            Toggle("Keep Folder Structure", isOn: Binding(get: { model.settings.keepFolderStructure },
                                                          set: { model.settings.keepFolderStructure = $0 }))
                .disabled(model.settings.destination != .folder)
            Picker("If a File Exists", selection: Binding(get: { model.settings.collision }, set: { model.settings.collision = $0 })) {
                ForEach(CollisionPolicy.allCases) { Text($0.title).tag($0) }
            }
            if model.settings.destination == .folder, let path = model.settings.folderPath {
                Divider()
                Button("Show Folder in Finder") { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
            }
        } label: {
            let label = Label(model.destinationTitle, systemImage: model.settings.destination == .folder ? "folder" : "arrow.turn.down.right")
            if fit == .tight || fit == .tightest {
                label.labelStyle(.iconOnly)
            } else {
                label.lineLimit(1).frame(maxWidth: 170)
            }
        }
        .menuStyle(.button)
        .buttonStyle(.glass)
        .fixedSize()
        .help(model.settings.destination == .folder ? (model.settings.folderPath.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? "")
              : "Converted files are saved next to each original")
        .disabled(model.isConverting)
    }

    @ViewBuilder private func summary(_ fit: Fit) -> some View {
        if let summary = model.summary, !model.isConverting {
            HStack(spacing: 8) {
                // The rows show the same, so the narrowest bar keeps only a warning and the link.
                if fit != .tightest || summary.outputs.isEmpty {
                    Text(summaryText(summary))
                        .font(.callout)
                        .foregroundStyle(summary.failed > 0 ? .orange : .secondary)
                        .lineLimit(1)
                        .fixedSize()
                } else if summary.failed > 0 {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .help(summaryText(summary))
                        .accessibilityLabel(summaryText(summary))
                }
                if !summary.outputs.isEmpty {
                    Button("Show") { model.revealOutputs() }
                        .buttonStyle(.link)
                        .fixedSize()
                        .help("\(summaryText(summary)). Show the converted files in the Finder")
                }
            }
        } else if model.isConverting {
            let left = model.items.filter(\.isBusy).count
            Text(fit == .tightest ? "\(left) left" : left == 1 ? "1 file left" : "\(left) files left")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .fixedSize()
        }
    }

    private func summaryText(_ summary: AppModel.Summary) -> String {
        var parts: [String] = []
        if summary.converted > 0 || (summary.skipped == 0 && summary.failed == 0) { parts.append("Converted \(summary.converted)") }
        if summary.skipped > 0 { parts.append("\(summary.skipped) skipped") }
        if summary.failed > 0 { parts.append("\(summary.failed) failed") }
        if summary.stopped { parts.append("stopped") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private func convertButton(_ fit: Fit) -> some View {
        if model.isConverting {
            Button(action: model.stop) {
                buttonLabel("Stop", systemImage: "stop.fill", fit)
            }
            .buttonStyle(.glass)
            .controlSize(.large)
            .fixedSize()
            .help("Stop converting")
            .keyboardShortcut(".", modifiers: .command)
        } else {
            Button(action: model.convert) {
                buttonLabel(convertTitle, systemImage: "arrow.triangle.2.circlepath", fit)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .fixedSize()
            .help(convertTitle)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(model.convertibleCount == 0 || model.isReading)
        }
    }

    @ViewBuilder private func buttonLabel(_ title: String, systemImage: String, _ fit: Fit) -> some View {
        let label = Label(title, systemImage: systemImage)
        if fit == .full {
            label.labelStyle(.titleAndIcon).padding(.horizontal, 4)
        } else {
            label.labelStyle(.iconOnly).padding(.horizontal, fit == .tightest ? 0 : 4)
        }
    }

    private var convertTitle: String {
        let count = model.convertibleCount
        return count <= 1 ? "Convert" : "Convert \(count) Files"
    }
}
