import Foundation
import Testing
@testable import DiskWatch

private func gb(_ value: Double) -> Int64 { Int64((value * 1_000_000_000).rounded()) }

@MainActor private final class Fake {
    let dir = FileManager.default.temporaryDirectory.appending(path: "disk-watch-\(UUID().uuidString)")
    var free: Int64? = gb(20)
    var tools: Set<String> = []
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    var warnings: [Int64] = []
    var scans = 0
    var folders: [FolderSize] = []
    var duringScan: () async -> Void = {}
    lazy var store = Store(url: dir.appending(path: "history.json"))
    lazy var watcher = Watcher(
        store: store,
        readFree: { if let free = self.free { return free } else { throw CocoaError(.fileReadUnknown) } },
        readSwap: { 0 },
        readTools: { self.tools },
        scan: { await self.scan() },
        notify: { self.warnings.append($0) },
        now: { self.now }
    )

    private func scan() async -> [FolderSize] {
        scans += 1
        await duringScan()
        return folders
    }
    func tick(free: Double, minutes: Double = 11) async {
        self.free = gb(free)
        now += minutes * 60
        await watcher.tick()
    }
    func cleanUp() { try? FileManager.default.removeItem(at: dir) }
}

@MainActor @Suite struct WatcherTests {
    @Test func firstTickSavesABaselineWithoutAReport() async {
        let fake = Fake(); defer { fake.cleanUp() }
        await fake.tick(free: 20)
        #expect(fake.watcher.free == gb(20))
        #expect(fake.store.load().history.baseline?.free == gb(20))
        #expect(fake.watcher.history.reports.isEmpty)
    }

    @Test func aDropIsReportedAndBecomesTheNewBaseline() async {
        let fake = Fake(); defer { fake.cleanUp() }
        fake.folders = [FolderSize(name: "npm", bytes: gb(1), partial: false)]
        await fake.tick(free: 20)
        fake.folders[0].bytes = gb(6)
        await fake.tick(free: 14)
        let reports = fake.store.load().history.reports
        #expect(reports.count == 1)
        #expect(reports.first?.changes.first == Change(name: "npm", bytes: gb(5), partial: false))
        #expect(fake.watcher.history.baseline?.free == gb(14))
    }

    @Test func toolsSeenBetweenScansAreListedOnce() async {
        let fake = Fake(); defer { fake.cleanUp() }
        await fake.tick(free: 20)
        fake.tools = ["Codex"]
        await fake.tick(free: 19.9)
        fake.tools = []
        await fake.tick(free: 14)
        await fake.tick(free: 8)
        #expect(fake.watcher.history.reports.map(\.tools) == [["Codex"], []])
    }

    @Test func onlyOneScanRunsAtATime() async {
        let fake = Fake(); defer { fake.cleanUp() }
        fake.duringScan = {
            #expect(fake.watcher.isScanning)
            await fake.tick(free: 5, minutes: 60)
        }
        await fake.tick(free: 20)
        #expect(fake.scans == 1)
        #expect(!fake.watcher.isScanning)
    }

    @Test func lossThatShrinksDuringTheScanStillAddsUp() async {
        let fake = Fake(); defer { fake.cleanUp() }
        await fake.tick(free: 20)
        fake.duringScan = { fake.free = gb(18.5) }
        await fake.tick(free: 17.9)
        #expect(fake.watcher.history.reports.isEmpty)
        #expect(fake.watcher.history.baseline?.free == gb(20))
        fake.duringScan = {}
        await fake.tick(free: 17.5)
        #expect(fake.watcher.history.reports.first?.lost == gb(2.5))
    }

    @Test func lossRightAfterACleanupIsReported() async {
        let fake = Fake(); defer { fake.cleanUp() }
        await fake.tick(free: 10)
        await fake.tick(free: 40, minutes: 2)
        await fake.tick(free: 13, minutes: 2)
        #expect(fake.scans == 1)
        await fake.tick(free: 13)
        #expect(fake.watcher.history.reports.map(\.lost) == [gb(27)])
        await fake.tick(free: 13)
        #expect(fake.watcher.history.reports.count == 1)
    }

    @Test func lossDuringTheScanAfterACleanupIsReported() async {
        let fake = Fake(); defer { fake.cleanUp() }
        await fake.tick(free: 10)
        fake.duringScan = { fake.free = gb(20) }
        await fake.tick(free: 40)
        #expect(fake.watcher.history.reports.map(\.lost) == [gb(20)])
    }

    @Test func folderThatCannotBeReadIsStillInTheReport() async {
        let fake = Fake(); defer { fake.cleanUp() }
        fake.folders = [FolderSize(name: "npm", bytes: gb(9), partial: false)]
        await fake.tick(free: 20)
        fake.folders = [FolderSize(name: "npm", bytes: 0, partial: true)]
        await fake.tick(free: 15)
        #expect(fake.watcher.history.reports.first?.changes == [Change(name: "npm", bytes: 0, partial: true)])
        #expect(fake.watcher.history.baseline?.folders == [FolderSize(name: "npm", bytes: gb(9), partial: true)])
    }

    @Test func refreshMeasuresNowAndShowsNewSizes() async {
        let fake = Fake(); defer { fake.cleanUp() }
        fake.folders = [FolderSize(name: "npm", bytes: gb(1), partial: false)]
        await fake.tick(free: 20)
        fake.folders[0].bytes = gb(1.5)
        fake.free = gb(19.5)
        await fake.watcher.refresh()  // seconds after the last scan, and a loss too small to report
        #expect(fake.scans == 2)
        #expect(fake.watcher.free == gb(19.5))
        #expect(fake.watcher.folders.map(\.bytes) == [gb(1.5)])
        #expect(fake.watcher.history.reports.isEmpty)
        #expect(fake.watcher.history.baseline?.free == gb(20))
    }

    @Test func refreshDuringAScanDoesNotStartAnother() async {
        let fake = Fake(); defer { fake.cleanUp() }
        fake.duringScan = { await fake.watcher.refresh() }
        await fake.tick(free: 20)
        #expect(fake.scans == 1)
    }

    @Test func failedSaveIsRetriedOnTheNextTick() async throws {
        let fake = Fake(); defer { fake.cleanUp() }
        try Data().write(to: fake.dir)
        await fake.tick(free: 20)
        await fake.tick(free: 14)
        try FileManager.default.removeItem(at: fake.dir)
        await fake.tick(free: 14, minutes: 1)
        #expect(fake.watcher.notice == nil)
        #expect(fake.store.load().history.reports.count == 1)
    }

    @Test func failedSaveIsShownAndTheReportKept() async throws {
        let fake = Fake(); defer { fake.cleanUp() }
        // A file where the folder should be makes every save fail.
        try Data().write(to: fake.dir)
        await fake.tick(free: 20)
        await fake.tick(free: 14)
        #expect(fake.watcher.notice != nil)
        #expect(fake.watcher.history.reports.count == 1)
    }

    @Test func damagedHistoryIsMentioned() throws {
        let fake = Fake(); defer { fake.cleanUp() }
        try FileManager.default.createDirectory(at: fake.dir, withIntermediateDirectories: true)
        try Data("broken".utf8).write(to: fake.store.url)
        #expect(fake.watcher.notice == "Past history was damaged and has been set aside")
    }

    @Test func lowSpaceWarnsOnce() async {
        let fake = Fake(); defer { fake.cleanUp() }
        for _ in 0..<3 { await fake.tick(free: 9) }
        #expect(fake.warnings == [gb(9)])
    }

    @Test func failedReadingKeepsTheLastValue() async {
        let fake = Fake(); defer { fake.cleanUp() }
        await fake.tick(free: 20)
        fake.free = nil
        fake.now += 48 * 3600
        await fake.watcher.tick()
        #expect(fake.watcher.free == gb(20))
        #expect(fake.scans == 1)
    }
}
