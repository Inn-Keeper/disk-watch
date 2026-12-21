import SwiftUI

/// Files and folders with their sizes. Folders open in place to show what's inside.
struct ItemList: View {
    let items: [DiskItem]
    let firstShown: Int
    @State private var extra = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(items.prefix(firstShown + extra)) { ItemRow(item: $0) }
            let hidden = items.count - firstShown - extra
            if hidden > 0 {
                Button("See more (\(hidden))") { extra += 20 }
            } else if extra > 0 {
                Button("See fewer") { extra = 0 }
            }
        }
        .buttonStyle(.link)
    }
}

private struct ItemRow: View {
    let item: DiskItem
    @State private var isOpen = false
    @State private var contents: [DiskItem]?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if item.isFolder {
                    Button { isOpen.toggle() } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Image(systemName: isOpen ? "chevron.down" : "chevron.right").font(.caption).frame(width: 10)
                            label
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(isOpen ? "Open" : "Closed")
                    .accessibilityHint("Shows what's inside")
                } else {
                    label.padding(.leading, 16)
                }
                Button { Finder.show(item) } label: { Image(systemName: "folder") }
                    .buttonStyle(.borderless)
                    .help("Show in Finder")
                    .accessibilityLabel("Show \(item.name) in Finder")
            }
            if isOpen { inside.padding(.leading, 14) }
        }
    }

    private var label: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(item.name).lineLimit(2).truncationMode(.middle)
            Spacer()
            Text(Wording.size(item.bytes) + (item.partial ? " (partial)" : "")).monospacedDigit().layoutPriority(1)
        }
        .help(item.path)
    }

    @ViewBuilder private var inside: some View {
        if let advice = Scanner.advice(for: item.path) {
            Label(advice, systemImage: "exclamationmark.triangle").font(.caption)
        }
        if let contents {
            if contents.isEmpty {
                Text("Empty, or macOS didn't let the app look inside").font(.caption).foregroundStyle(.secondary)
            }
            ItemList(items: contents, firstShown: 10)
        } else {
            HStack { ProgressView().controlSize(.small); Text("Measuring…") }
                // Closing the row cancels the measurement.
                .task {
                    let found = await Scanner.contents(of: item.path)
                    if !Task.isCancelled { contents = found }
                }
        }
    }
}

@MainActor private enum Finder {
    /// Opens a folder, or selects a file. Apps and other packages are selected too, because opening
    /// one would launch it.
    static func show(_ item: DiskItem) {
        let url = URL(filePath: item.path)
        if item.isFolder, !NSWorkspace.shared.isFilePackage(atPath: item.path) {
            NSWorkspace.shared.open(url)
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }
}
