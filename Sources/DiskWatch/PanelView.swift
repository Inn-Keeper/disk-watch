import ServiceManagement
import SwiftUI

struct PanelView: View {
    let watcher: Watcher
    let fullScan: FullScan

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Changes once a day, so drop titles gain their date after midnight.
            let today = Calendar.current.startOfDay(for: .now)
            HStack {
                Text(watcher.free.map { "\(Wording.size($0)) free" } ?? "Free space unavailable")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Refresh", systemImage: "arrow.clockwise") { Task { await watcher.refresh() } }
                    .labelStyle(.iconOnly)
                    .keyboardShortcut("r")
                    .help("Measure now (⌘R)")
                    .disabled(watcher.isScanning)
            }
            if let notice = watcher.notice {
                Label(notice, systemImage: "exclamationmark.triangle").font(.callout)
            }
            if watcher.isScanning {
                HStack { ProgressView().controlSize(.small); Text("Measuring folders…") }
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    drops(today: today)
                    biggest
                    fullScanSection
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 380)
            Divider()
            HStack {
                LoginToggle()
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 420)
    }

    @ViewBuilder private func drops(today: Date) -> some View {
        let reports = watcher.history.reports
        if let latest = reports.last {
            DropView(report: latest, today: today)
            if reports.count > 1 {
                DisclosureGroup("Past drops (\(reports.count - 1))") {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(reports.dropLast().reversed().enumerated()), id: \.offset) { _, report in
                            DropView(report: report, today: today)
                        }
                    }
                    .padding(.top, 6)
                }
            }
        } else {
            Text("No drops recorded yet").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var biggest: some View {
        if !watcher.folders.isEmpty {
            Divider()
            SectionTitle("Biggest known folders (estimates)")
            let paths = Dictionary(uniqueKeysWithValues: Scanner.known.map { ($0.name, $0.path) })
            ItemList(items: watcher.folders.sorted { $0.bytes > $1.bytes }.compactMap { folder in
                paths[folder.name].map { DiskItem(folder, path: $0) }
            }, firstShown: 5)
        }
    }

    @ViewBuilder private var fullScanSection: some View {
        Divider()
        HStack {
            SectionTitle("Full scan")
            Spacer()
            if let progress = fullScan.progress {
                Text("\(progress.done) of \(progress.total)").monospacedDigit()
                Button("Cancel") { fullScan.cancel() }.accessibilityLabel("Cancel full scan")
            } else {
                Button("Start") { fullScan.start() }.accessibilityLabel("Start full scan")
            }
        }
        if fullScan.folders.isEmpty {
            Text("Finds the largest folders in your home folder and Library. Takes a few minutes, and macOS may ask for access to some folders.")
                .font(.caption).foregroundStyle(.secondary)
        }
        ItemList(items: fullScan.folders.map { DiskItem($0, path: $0.name) }, firstShown: 10)
    }
}

private struct DropView: View {
    let report: DropReport
    let today: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle(Wording.dropTitle(lost: report.lost, from: report.start, to: report.end, now: today))
            ForEach(report.changes, id: \.name) { change in
                SizeRow(name: change.name, size: Wording.change(change.bytes, partial: change.partial))
            }
            if let refilled = report.refilled, refilled >= Rules.smallestListed {
                SizeRow(name: "Freed before this drop", size: Wording.change(refilled, partial: false))
            }
            if abs(report.unexplained) >= Rules.smallestListed {
                SizeRow(name: Wording.unexplained(report.unexplained),
                        size: Wording.change(report.unexplained, partial: false))
            }
            if !report.tools.isEmpty {
                Text("Running: \(report.tools.joined(separator: ", "))").font(.callout).padding(.top, 2)
                Text("Running at the time, not proof of cause").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.headline).accessibilityAddTraits(.isHeader) }
}

private struct SizeRow: View {
    let name: String
    let size: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Text(size).monospacedDigit().layoutPriority(1)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct LoginToggle: View {
    @State private var isOn = SMAppService.mainApp.status == .enabled
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading) {
            Toggle("Open at login", isOn: Binding(get: { isOn }, set: { change(to: $0) }))
            if let problem { Text(problem).font(.caption) }
        }
        .onAppear { isOn = SMAppService.mainApp.status == .enabled }
    }

    private func change(to wanted: Bool) {
        do {
            if wanted { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            problem = SMAppService.mainApp.status == .requiresApproval ? "Allow it in System Settings > Login Items" : nil
        } catch {
            problem = error.localizedDescription
        }
        isOn = SMAppService.mainApp.status == .enabled
    }
}
