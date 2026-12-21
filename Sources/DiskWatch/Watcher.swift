import Foundation
import Observation

/// Reads free space every minute and measures folders only when `Rules` asks for it.
@MainActor @Observable
final class Watcher {
    private(set) var free: Int64?
    private(set) var history: History
    /// Sizes from the last scan. Newer than the baseline while a small loss is adding up.
    private(set) var folders: [FolderSize]
    private(set) var isScanning = false
    var notice: String? { saveNotice ?? damagedNotice }

    private var saveNotice: String?
    private let damagedNotice: String?
    private var toolsSeen: Set<String> = []
    private var peak: Peak?
    private var lastScanStart: Date?
    private var alertArmed = true
    private var timer: Timer?

    private let store: Store
    private let readFree: () throws -> Int64
    private let readSwap: () -> Int64
    private let readTools: () -> Set<String>
    private let scan: @Sendable () async -> [FolderSize]
    private let notify: (Int64) -> Void
    private let now: () -> Date

    init(
        store: Store,
        readFree: @escaping () throws -> Int64,
        readSwap: @escaping () -> Int64,
        readTools: @escaping () -> Set<String>,
        scan: @escaping @Sendable () async -> [FolderSize],
        notify: @escaping (Int64) -> Void,
        now: @escaping () -> Date
    ) {
        self.store = store
        self.readFree = readFree
        self.readSwap = readSwap
        self.readTools = readTools
        self.scan = scan
        self.notify = notify
        self.now = now
        let loaded = store.load()
        history = loaded.history
        folders = loaded.history.baseline?.folders ?? []
        damagedNotice = loaded.wasDamaged ? "Past history was damaged and has been set aside" : nil
    }

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            Task { await self?.tick() }
        }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        Task { await tick() }
    }

    func tick() async {
        guard let free = try? readFree() else { return }
        note(free: free)
        if saveNotice != nil { save() }
        toolsSeen.formUnion(readTools())

        let alert = Rules.alert(free: free, armed: alertArmed)
        alertArmed = alert.armed
        if alert.notify { notify(free) }

        guard !isScanning,
              Rules.scanReason(free: free, now: now(), baseline: history.baseline, peak: peak,
                               lastScanStart: lastScanStart) != nil
        else { return }
        await measure()
    }

    /// Measures now, at the user's request, without waiting for a drop or the cooldown.
    func refresh() async {
        guard !isScanning else { return }
        await measure()
    }

    private func measure() async {
        isScanning = true
        defer { isScanning = false }
        lastScanStart = now()
        let scanned = await scan()
        guard let free = try? readFree() else { return }
        note(free: free)
        folders = Rules.keepingLastSizes(scanned, from: folders)

        // The report uses what was really read, so an unreadable folder is mentioned rather than unchanged.
        var new = Baseline(date: now(), free: free, swap: readSwap(), folders: scanned)
        if let old = history.baseline {
            if let report = Rules.report(from: old, to: new, peak: peak, tools: toolsSeen) {
                history.reports.append(report)
            } else if free < old.free {
                return  // Too small to report yet: keep the old baseline so it adds up.
            }
        }
        new.folders = folders
        history.baseline = new
        history.reports = Rules.trim(history.reports, now: now())
        toolsSeen = []
        peak = Peak(date: new.date, free: free)
        save()
    }

    private func note(free: Int64) {
        self.free = free
        if free > peak?.free ?? 0 { peak = Peak(date: now(), free: free) }
    }

    /// Tried again every minute after a failure: a full disk is exactly when the report matters.
    private func save() {
        do {
            try store.save(history)
            saveNotice = nil
        } catch {
            saveNotice = "Couldn't save history: \(error.localizedDescription)"
        }
    }
}
