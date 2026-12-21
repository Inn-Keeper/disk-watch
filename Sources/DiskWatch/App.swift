import SwiftUI
import UserNotifications

@main
struct DiskWatchApp: App {
    @State private var watcher: Watcher
    @State private var fullScan = FullScan()

    init() {
        let watcher = Watcher(
            store: Store(),
            readFree: SystemInfo.freeBytes,
            readSwap: SystemInfo.swapBytes,
            readTools: { SystemInfo.tools(in: SystemInfo.processPaths()) },
            scan: Scanner.scanKnown,
            notify: Self.warnLowSpace,
            now: { Date() }
        )
        watcher.start()
        _watcher = State(initialValue: watcher)
    }

    var body: some Scene {
        MenuBarExtra {
            PanelView(watcher: watcher, fullScan: fullScan)
        } label: {
            Image(systemName: "internaldrive").accessibilityLabel("Disk Watch")
            Text(watcher.free.map { Wording.size($0) } ?? "–")
        }
        .menuBarExtraStyle(.window)
    }

    private static func warnLowSpace(free: Int64) {
        Task {
            let center = UNUserNotificationCenter.current()
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            let content = UNMutableNotificationContent()
            content.title = "Low disk space"
            content.body = "\(Wording.size(free)) free. Open Disk Watch to see what grew."
            try? await center.add(UNNotificationRequest(identifier: "low-space", content: content, trigger: nil))
        }
    }
}
