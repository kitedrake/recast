import AVFoundation
import AppKit
import CoreAudioKit
import RecastCore
import SwiftUI

/// The windows that show plugins' own controls. Each holds a live copy of the plugin; its settings go back into
/// the app's settings when the window closes, and before converting or saving a preset. A bar under the title plays
/// files from the list through it.
@MainActor
final class PluginEditors: NSObject, NSWindowDelegate {
    static let shared = PluginEditors()

    private struct Editor {
        let window: NSWindow
        let preview: PluginPreview

        @MainActor var unit: AUAudioUnit { preview.unit.auAudioUnit }
    }

    private var editors: [UUID: Editor] = [:]
    private var loading: Set<UUID> = []

    override init() {
        super.init()
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { PluginEditors.shared.saveAll() }
        }
        // Plugins needn't be fed while nobody works on them: an active sound output keeps the Mac from sleeping.
        NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { PluginEditors.shared.editors.values.forEach { $0.preview.rest() } }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { PluginEditors.shared.editors.values.forEach { $0.preview.wake() } }
        }
    }

    func edit(_ effect: PluginEffect) {
        if let editor = editors[effect.id] {
            editor.window.makeKeyAndOrderFront(nil)
            return
        }
        guard !loading.contains(effect.id) else { return }
        loading.insert(effect.id)
        let id = effect.id
        let started = Date()
        AVAudioUnit.instantiate(with: effect.componentDescription, options: .loadOutOfProcess) { unit, error in
            let message = error?.localizedDescription
            Task { @MainActor in
                PluginEditors.shared.loading.remove(id)
                guard let unit else {
                    PluginEditors.shared.fail(effect, message ?? "It didn't load.")
                    return
                }
                PluginEditors.shared.open(effect, unit, loadedIn: Date().timeIntervalSince(started))
            }
        }
    }

    private func open(_ effect: PluginEffect, _ node: AVAudioUnit, loadedIn seconds: TimeInterval) {
        let unit = node.auAudioUnit
        if let data = effect.state, let state = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] {
            unit.fullStateForDocument = state
        }
        unit.requestViewController { controller in
            Task { @MainActor in
                PluginEditors.shared.show(effect, node, controller ?? NSHostingController(rootView: GenericPluginView(unit: node.auAudioUnit)))
                PluginLog.shared.add(.info, "Opened “\(effect.name)”'s window (loaded in its own process in "
                                     + String(format: "%.2f s", seconds) + "): "
                                     + (controller != nil ? "its own controls" : "a slider for each setting, as it has no window of its own"))
            }
        }
    }

    private func show(_ effect: PluginEffect, _ node: AVAudioUnit, _ controller: NSViewController) {
        var size = controller.preferredContentSize
        if size.width < 50 || size.height < 50 { size = controller.view.frame.size }
        if size.width < 50 || size.height < 50 { size = controller.view.fittingSize }
        if size.width < 50 || size.height < 50 { size = NSSize(width: 420, height: 320) }
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.contentViewController = controller
        let preview = PluginPreview(unit: node)
        if let problem = preview.problem { PluginLog.shared.add(.warning, "Can't play through “\(effect.name)”: \(problem)") }
        let bar = NSTitlebarAccessoryViewController()
        bar.layoutAttribute = .bottom
        bar.view = NSHostingView(rootView: PluginPlaybackBar(preview: preview).environment(AppModel.shared))
        bar.view.frame.size = NSSize(width: size.width, height: PluginPlaybackBar.height)
        window.addTitlebarAccessoryViewController(bar)
        window.setContentSize(size)
        window.title = effect.title
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.identifier = NSUserInterfaceItemIdentifier(effect.id.uuidString)
        window.center()
        window.makeKeyAndOrderFront(nil)
        editors[effect.id] = Editor(window: window, preview: preview)
    }

    private func fail(_ effect: PluginEffect, _ message: String) {
        PluginLog.shared.add(.error, "Couldn't open “\(effect.name)”'s window: \(message) (\(effect.codes))")
        let alert = NSAlert()
        alert.messageText = "Couldn't open “\(effect.name)”"
        alert.informativeText = message
        alert.runModal()
    }

    /// The open window for a plugin, if any (snapshot mode captures it).
    func window(for id: UUID) -> NSWindow? { editors[id]?.window }

    /// Pauses whatever plays, so only one plugin is heard at a time.
    func pauseAll() {
        for editor in editors.values where editor.preview.isPlaying { editor.preview.pausePlaying() }
    }

    /// Copies every open plugin's settings into the app's settings.
    func saveAll() {
        for id in editors.keys { save(id) }
    }

    private func save(_ id: UUID) {
        guard let editor = editors[id], let state = PluginHost.state(of: editor.unit) else { return }
        let model = AppModel.shared
        guard let index = model.settings.plugins.firstIndex(where: { $0.id == id }), model.settings.plugins[index].state != state else { return }
        model.settings.plugins[index].state = state
    }

    func close(_ id: UUID) {
        guard let editor = editors.removeValue(forKey: id) else { return }
        editor.preview.close()
        editor.window.delegate = nil
        editor.window.close()
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, let name = window.identifier?.rawValue, let id = UUID(uuidString: name) else { return }
        save(id)
        editors.removeValue(forKey: id)?.preview.close()
    }
}

/// Controls built from a plugin's parameters, for plugins without a window of their own.
struct GenericPluginView: View {
    let unit: AUAudioUnit

    var body: some View {
        let parameters = (unit.parameterTree?.allParameters ?? []).filter { $0.flags.contains(.flag_IsWritable) }
        Form {
            if parameters.isEmpty {
                Text("This plugin has no settings to show.")
                    .foregroundStyle(.secondary)
            }
            ForEach(parameters, id: \.address) { ParameterRow(parameter: $0) }
        }
        .formStyle(.grouped)
        .frame(minWidth: 420, minHeight: 200)
    }
}

private struct ParameterRow: View {
    let parameter: AUParameter
    @State private var value: AUValue = 0

    var body: some View {
        Group {
            if let names = parameter.valueStrings, !names.isEmpty {
                Picker(parameter.displayName, selection: $value) {
                    ForEach(Array(names.enumerated()), id: \.offset) { index, name in
                        Text(name).tag(parameter.minValue + AUValue(index))
                    }
                }
            } else if parameter.unit == .boolean {
                Toggle(parameter.displayName, isOn: Binding(get: { value >= 0.5 }, set: { value = $0 ? 1 : 0 }))
            } else {
                LabeledContent(parameter.displayName) {
                    HStack {
                        Slider(value: $value, in: parameter.minValue...max(parameter.maxValue, parameter.minValue + 0.0001))
                        Text(text)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 90, alignment: .trailing)
                    }
                }
            }
        }
        .onAppear { value = parameter.value }
        .onChange(of: value) { _, newValue in
            if parameter.value != newValue { parameter.value = newValue }
        }
    }

    private var text: String {
        var current = value
        let shown = parameter.string(fromValue: &current)
        let unit = parameter.unitName ?? ""
        return unit.isEmpty || shown.hasSuffix(unit) ? shown : "\(shown) \(unit)"
    }
}
