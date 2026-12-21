import Foundation
import Testing
@testable import DiskWatch

@Suite final class ScannerTests {
    let dir = FileManager.default.temporaryDirectory.appending(path: "disk-watch-\(UUID().uuidString)")

    init() throws { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: dir) }

    private func measure(_ url: URL) async -> FolderSize? {
        await Scanner.measure(KnownFolder(name: "test", path: url.path))
    }
    private func write(_ megabytes: Int, to path: String) throws {
        let url = dir.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 7, count: megabytes * 1_000_000).write(to: url)
    }

    @Test func measuresAFolder() async throws {
        try write(5, to: "file")
        let size = try #require(await measure(dir))
        #expect((5_000_000...6_000_000).contains(size.bytes))
        #expect(size.name == "test" && !size.partial)
    }

    @Test func missingFolderIsSkipped() async {
        #expect(await measure(dir.appending(path: "nope")) == nil)
    }

    @Test func unreadableSubfolderMakesTheSizePartial() async throws {
        try write(1, to: "open/file")
        try write(1, to: "locked/file")
        let locked = dir.appending(path: "locked").path
        chmod(locked, 0)
        defer { chmod(locked, 0o700) }
        let size = try #require(await measure(dir))
        #expect(size.partial && size.bytes >= 1_000_000)
    }

    @Test func sparseFilesCountOnlyWhatTheyUse() async throws {
        let file = dir.appending(path: "sparse").path
        FileManager.default.createFile(atPath: file, contents: nil)
        #expect(truncate(file, 1_000_000_000) == 0)
        #expect(try #require(await measure(dir)).bytes < 1_000_000)
    }

    @Test func cancellingEndsTheMeasuringProcess() async throws {
        // The odd spelling makes this process findable among any other `du`.
        let path = "/Applications/././."
        func running() throws -> Bool {
            let pgrep = Process()
            pgrep.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
            pgrep.arguments = ["-f", "du -skx /Applications/\\./\\./\\."]
            pgrep.standardOutput = FileHandle.nullDevice
            try pgrep.run()
            pgrep.waitUntilExit()
            return pgrep.terminationStatus == 0
        }
        let task = Task { await Scanner.measure(KnownFolder(name: "big", path: path)) }
        try await Task.sleep(for: .milliseconds(200))
        #expect(try running())
        task.cancel()
        _ = await task.value
        try await Task.sleep(for: .milliseconds(200))
        #expect(try !running())
    }

    @Test func measurementThatTakesTooLongIsStoppedAndPartial() async throws {
        let start = Date()
        let size = try #require(await Scanner.measure(
            KnownFolder(name: "big", path: "/Applications"), timeLimit: 0.05))
        #expect(size.partial && size.bytes == 0)
        #expect(Date().timeIntervalSince(start) < 5)
    }

    @Test func quittingStopsRunningCommandsAndStartsNoMore() async throws {
        let running = RunningCommands()
        let start = Date()
        let task = Task { await Command("/bin/sleep", ["30"], in: running).run(timeLimit: 60) }
        try await Task.sleep(for: .milliseconds(300))
        running.stopAll()
        #expect(await task.value.status != 0)
        #expect(await Command("/bin/sleep", ["30"], in: running).run(timeLimit: 60).status == -1)
        #expect(Date().timeIntervalSince(start) < 5)
    }

    @Test func fullScanListsTheLargestFirstByPath() async throws {
        try write(1, to: "a/file")
        try write(3, to: "b/file")
        try write(9, to: "skipped/file")
        let progress = Progress()
        let result = try await Scanner.fullScan(roots: [dir.path], skipping: [dir.path + "/skipped"]) { done, total in
            progress.record(done, total)
        }
        #expect(result.map(\.name) == [dir.path + "/b", dir.path + "/a"])
        #expect(progress.last == [2, 2])
    }

    @Test func cancelledFullScanThrows() async {
        let task = Task { try await Scanner.fullScan(roots: ["/Applications"], skipping: []) { _, _ in } }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func contentsListFilesAndFoldersLargestFirst() async throws {
        try write(3, to: "folder/deep/file")
        try write(5, to: "big file")
        try write(1, to: ".hidden")
        let items = await Scanner.contents(of: dir.path).items
        #expect(items.map(\.name) == ["big file", "folder", ".hidden"])
        #expect(items.map(\.isFolder) == [false, true, false])
        #expect(items[1].path == dir.path + "/folder")
        #expect((3_000_000...3_100_000).contains(items[1].bytes))
        #expect((5_000_000...5_100_000).contains(items[0].bytes))
    }

    @Test func contentsMarkUnreadableFoldersAndSkipLinkTargets() async throws {
        try write(2, to: "locked/file")
        try FileManager.default.createSymbolicLink(at: dir.appending(path: "link"), withDestinationURL: URL(filePath: "/Applications"))
        let locked = dir.appending(path: "locked").path
        chmod(locked, 0)
        defer { chmod(locked, 0o700) }
        let items = await Scanner.contents(of: dir.path).items
        #expect(items.first { $0.name == "locked" }?.partial == true)
        let link = try #require(items.first { $0.name == "link" })
        #expect(!link.isFolder && link.bytes < 100_000)
    }

    /// More output than a pipe holds, which would hang if it were read only after `du` ended.
    @Test(.timeLimit(.minutes(1))) func contentsOfAVeryFullFolder() async throws {
        let long = String(repeating: "x", count: 200)
        for i in 0..<600 {
            try FileManager.default.createDirectory(at: dir.appending(path: "\(long)\(i)"), withIntermediateDirectories: false)
        }
        #expect(await Scanner.contents(of: dir.path).items.count == 500)
    }

    @Test func onlyTheLargestItemsAreKept() async throws {
        for i in 0..<510 { try Data().write(to: dir.appending(path: "empty\(i)")) }
        try write(1, to: "large")
        let contents = await Scanner.contents(of: dir.path)
        #expect(contents.items.count == 500 && contents.items.first?.name == "large")
        #expect(contents.smallerItems == 11)
        #expect(!contents.incomplete)
    }

    @Test func unreadableSpaceDeeperDownIsMentioned() async throws {
        try write(3, to: "a/locked/file")
        let locked = dir.appending(path: "a/locked").path
        chmod(locked, 0)
        defer { chmod(locked, 0o700) }
        #expect(await Scanner.contents(of: dir.path).incomplete)
    }

    /// Waiting for `du` in the wrong way misses its exit now and then, and then waits forever.
    @Test(.timeLimit(.minutes(1))) func manyShortMeasurementsAllFinish() async throws {
        try write(1, to: "file")
        let folder = KnownFolder(name: "test", path: dir.path)
        for _ in 0..<60 {
            await withTaskGroup(of: Void.self) { group in
                for _ in 0..<3 { group.addTask { _ = await Scanner.measure(folder) } }
            }
        }
    }

    @Test func contentsOfAMissingFolderAreEmpty() async {
        #expect(await Scanner.contents(of: dir.path + "/nope").items.isEmpty)
    }

    @Test func adviceMatchesRealFolders() {
        let advised = Scanner.known.filter { Scanner.advice(for: $0.path) != nil }.map(\.name)
        #expect(advised == ["iOS simulators", "Claude app and VM", "Claude Code", "Codex", "Ollama models", "Colima (Docker)", "Android", "Cursor app data", "VS Code"])
    }

    @Test func knownFoldersAreDistinctAndDoNotOverlap() {
        let paths = Scanner.known.map(\.path)
        #expect(paths.count == 18)
        for a in paths { for b in paths where a != b { #expect(!b.hasPrefix(a + "/") && a != b) } }
        #expect(Set(Scanner.known.map(\.name)).count == 18)
    }
}

private final class Progress: @unchecked Sendable {
    private let lock = NSLock()
    private var value: [Int] = []
    var last: [Int] { lock.withLock { value } }
    func record(_ done: Int, _ total: Int) { lock.withLock { value = [done, total] } }
}
