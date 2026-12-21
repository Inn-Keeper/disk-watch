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
            notify: Alerts.shared.warnLowSpace,
            now: { Date() }
        )
        Alerts.shared.start()
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: nil
        ) { _ in RunningCommands.shared.stopAll() }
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
}

/// Low-space notifications, shown even while the panel is open.
@MainActor
private final class Alerts: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Alerts()

    /// Asked at launch, so the first warning isn't lost behind a permission question.
    func start() {
        // Notifications crash outside an app bundle, such as with `swift run`.
        guard Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        Task { try? await center.requestAuthorization(options: [.alert, .sound]) }
    }

    func warnLowSpace(free: Int64) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let content = UNMutableNotificationContent()
        content.title = "Low disk space"
        content.body = "\(Wording.size(free)) free. Open Disk Watch to see what grew."
        Task {
            let center = UNUserNotificationCenter.current()
            // Waits for the user's answer when space is already low at the first launch.
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            try? await center.add(UNNotificationRequest(identifier: "low-space", content: content, trigger: nil))
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
