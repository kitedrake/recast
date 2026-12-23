import AppKit
import RecastCore
import SwiftUI

/// Help › Recast Help: what the settings do, by section, with a search over all of them.
struct HelpView: View {
    @State private var selection: String? = HelpGuide.sections.first?.id
    @State private var search = ""

    var body: some View {
        NavigationSplitView {
            List(HelpGuide.sections, selection: $selection) { section in
                Label(section.title, systemImage: section.symbol)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 180, max: 240)
        } detail: {
            if shown.isEmpty {
                ContentUnavailableView.search(text: search)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        ForEach(shown) { section in chapter(section) }
                    }
                    .textSelection(.enabled)
                    .frame(maxWidth: 520, alignment: .leading)
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                // Start each section and search at the top.
                .id((selection ?? "") + search)
            }
        }
        .searchable(text: $search, prompt: "Search")
        .onChange(of: selection) { search = "" }
        .frame(minWidth: 560, minHeight: 360)
    }

    /// The chosen section, or whatever matches the search.
    private var shown: [HelpGuide.Section] {
        search.trimmingCharacters(in: .whitespaces).isEmpty ? HelpGuide.sections.filter { $0.id == selection } : HelpGuide.matching(search)
    }

    private func chapter(_ section: HelpGuide.Section) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(section.title)
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            ForEach(section.topics) { topic in
                VStack(alignment: .leading, spacing: 3) {
                    Text(topic.title)
                        .font(.headline)
                    Text(topic.text)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// Opens the help window (a view, so it can reach the openWindow action from a menu).
struct ShowHelpButton: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Recast Help") {
            openWindow(id: "help")
            NSApp.activate()
        }
    }
}
