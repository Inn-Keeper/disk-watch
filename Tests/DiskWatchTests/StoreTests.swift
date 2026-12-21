import Foundation
import Testing
@testable import DiskWatch

@Suite final class StoreTests {
    let dir = FileManager.default.temporaryDirectory.appending(path: "disk-watch-\(UUID().uuidString)")
    var store: Store { Store(url: dir.appending(path: "history.json")) }
    let date = Date(timeIntervalSince1970: 1_800_000_000)

    init() throws { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
    deinit {
        chmod(dir.path, 0o700)
        try? FileManager.default.removeItem(at: dir)
    }

    private func sample(reports: Int = 1) -> History {
        let changes = (0..<18).map { Change(name: "Some known folder \($0)", bytes: 1_234_567_890, partial: false) }
        let report = DropReport(start: date, end: date, lost: 2_000_000_000, changes: changes, unexplained: 5,
                                tools: ["Claude", "Codex", "VS Code"])
        return History(baseline: Baseline(date: date, free: 1, swap: 2, folders: []),
                       reports: Array(repeating: report, count: reports))
    }

    @Test func savedHistoryLoadsBack() throws {
        try store.save(sample())
        let loaded = store.load()
        #expect(loaded.history == sample() && !loaded.wasDamaged)
    }

    @Test func saveCreatesItsFolder() throws {
        let nested = Store(url: dir.appending(path: "new/history.json"))
        try nested.save(sample())
        #expect(nested.load().history == sample())
    }

    @Test func missingFileIsAFreshStart() {
        let loaded = store.load()
        #expect(loaded.history == History() && !loaded.wasDamaged)
    }

    @Test(arguments: ["{ not json", #"{"version": 99, "reports": []}"#])
    func damagedOrUnknownFileIsSetAside(contents: String) throws {
        try Data(contents.utf8).write(to: store.url)
        let loaded = store.load()
        #expect(loaded.history == History() && loaded.wasDamaged)
        let aside = try #require(try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .first { $0.hasPrefix("history-damaged-") && $0.hasSuffix(".json") })
        #expect(try Data(contentsOf: dir.appending(path: aside)) == Data(contents.utf8))
        #expect(!FileManager.default.fileExists(atPath: store.url.path))
    }

    @Test func failedSaveKeepsTheOldFile() throws {
        try store.save(sample())
        chmod(dir.path, 0o500)
        #expect(throws: (any Error).self) { try store.save(History()) }
        chmod(dir.path, 0o700)
        #expect(store.load().history == sample())
    }

    @Test func fullHistoryStaysUnderFiveMB() throws {
        try store.save(sample(reports: 1000))
        #expect(try Data(contentsOf: store.url).count < 5_000_000)
    }
}
