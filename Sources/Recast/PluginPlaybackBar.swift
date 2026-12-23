import RecastCore
import SwiftUI

/// The strip under a plugin window's title: plays a file from the list through the plugin.
struct PluginPlaybackBar: View {
    static let height: CGFloat = 38

    @Environment(AppModel.self) private var model
    let preview: PluginPreview
    /// Where the slider is while it's being dragged; the sound moves there when it's let go.
    @State private var dragged: Double?
    @State private var isDragging = false

    var body: some View {
        HStack(spacing: 10) {
            Button(action: toggle) {
                Image(systemName: preview.isPlaying ? "pause.fill" : "play.fill")
                    .frame(width: 14, height: 14)
            }
            .buttonStyle(.borderless)
            .disabled(current == nil)
            .help(preview.isPlaying ? "Pause" : "Play this file through the plugin, over and over")
            .accessibilityLabel(preview.isPlaying ? "Pause" : "Play")
            if let current {
                Menu {
                    ForEach(files, id: \.self) { url in
                        Button { preview.choose(url) } label: {
                            if url == current { Image(systemName: "checkmark") }
                            Text(url.lastPathComponent)
                        }
                    }
                } label: {
                    Text(current.lastPathComponent)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: 160)
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .fixedSize()
                .help("The file to play")
            }
            if let problem = preview.problem {
                note(problem).foregroundStyle(.orange)
            } else if current == nil {
                note("Add files to the list to hear them through this plugin.").foregroundStyle(.secondary)
            } else {
                position
            }
        }
        .padding(.horizontal, 14)
        .frame(height: Self.height)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: files, initial: true) { _, files in
            // Something to play from the start, and nothing that has left the list.
            guard !preview.isPlaying, let first = files.first else { return }
            if preview.url.map({ !files.contains($0) }) ?? true { preview.choose(first) }
        }
    }

    private var position: some View {
        TimelineView(.animation(minimumInterval: 0.1, paused: !preview.isPlaying)) { _ in
            let seconds = dragged ?? preview.position
            HStack(spacing: 8) {
                Slider(value: Binding(get: { seconds }, set: { move(to: $0) }), in: 0...max(preview.duration, 0.01)) {
                    Text("Position")
                } onEditingChanged: { editing in
                    isDragging = editing
                    guard !editing, let target = dragged else { return }
                    dragged = nil
                    preview.seek(to: target)
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(minWidth: 60)
                Text(AudioFileInfo.durationText(seconds))
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
        }
    }

    /// VoiceOver and the keyboard move the slider without a drag.
    private func move(to seconds: Double) {
        if isDragging { dragged = seconds } else { preview.seek(to: seconds) }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .lineLimit(1)
            .help(text)
    }

    private var files: [URL] { model.items.filter { $0.info != nil }.map(\.url) }

    private var current: URL? { preview.url ?? files.first }

    private func toggle() {
        if preview.isPlaying { return preview.pausePlaying() }
        guard let current else { return }
        PluginEditors.shared.pauseAll()
        preview.play(current, from: preview.position)
    }
}
