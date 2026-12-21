import SwiftUI

@main
struct DiskWatchApp: App {
    @State private var free = try? SystemInfo.freeBytes()

    var body: some Scene {
        MenuBarExtra {
            VStack {
                Text(free.map { "\($0.formatted(.byteCount(style: .file))) free" } ?? "Free space unavailable")
                Button("Quit") { NSApplication.shared.terminate(nil) }
            }
            .padding()
        } label: {
            Label("Disk Watch", systemImage: "internaldrive")
        }
        .menuBarExtraStyle(.window)
    }
}
