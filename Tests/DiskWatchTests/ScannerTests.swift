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

    @Test func knownFoldersAreDistinctAndDoNotOverlap() {
        let paths = Scanner.known.map(\.path)
        #expect(paths.count == 17)
        for a in paths { for b in paths where a != b { #expect(!b.hasPrefix(a + "/") && a != b) } }
        #expect(Set(Scanner.known.map(\.name)).count == 17)
    }
}

private final class Progress: @unchecked Sendable {
    private let lock = NSLock()
    private var value: [Int] = []
    var last: [Int] { lock.withLock { value } }
    func record(_ done: Int, _ total: Int) { lock.withLock { value = [done, total] } }
}
