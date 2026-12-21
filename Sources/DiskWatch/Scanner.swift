import Foundation

struct KnownFolder: Sendable {
    let name: String
    let path: String
}

enum Scanner {
    static let known: [KnownFolder] = [
        ("iOS simulators", "~/Library/Developer/CoreSimulator/Devices"),
        ("Xcode files", "~/Library/Developer/Xcode"),
        ("Claude app and VM", "~/Library/Application Support/Claude"),
        ("Claude Code", "~/.claude"),
        ("Codex", "~/.codex"),
        ("Ollama models", "~/.ollama"),
        ("Colima (Docker)", "~/.colima"),
        ("npm cache", "~/.npm"),
        ("Gradle", "~/.gradle"),
        ("Android", "~/.android"),
        ("Tool caches", "~/.cache"),
        ("App caches", "~/Library/Caches"),
        ("Cursor", "~/.cursor"),
        ("VS Code", "~/Library/Application Support/Code"),
        ("VS Code extensions", "~/.vscode"),
        ("Temporary files", "/private/tmp"),
        ("System temporary files", "/private/var/folders"),
    ].map { KnownFolder(name: $0.0, path: $0.1.replacingOccurrences(of: "~", with: NSHomeDirectory())) }

    static func scanKnown() async -> [FolderSize] {
        await measureAll(known) { _, _ in }
    }

    /// Measures every folder directly inside the roots and returns the 30 largest, named by path.
    static func fullScan(
        roots: [String] = [NSHomeDirectory(), NSHomeDirectory() + "/Library", "/Library"],
        skipping: Set<String> = [NSHomeDirectory() + "/Library"],
        progress: @escaping @Sendable (Int, Int) -> Void
    ) async throws -> [FolderSize] {
        let folders = roots.flatMap { root in
            ((try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []).map { "\(root)/\($0)" }
        }
        .filter { !skipping.contains($0) }
        .map { KnownFolder(name: $0, path: $0) }
        let sizes = await measureAll(folders, progress: progress)
        try Task.checkCancellation()
        return Array(sizes.sorted { $0.bytes > $1.bytes }.prefix(30))
    }

    /// Three at a time: enough to finish sooner without keeping the disk saturated.
    private static func measureAll(
        _ folders: [KnownFolder], progress: @escaping @Sendable (Int, Int) -> Void
    ) async -> [FolderSize] {
        await withTaskGroup(of: FolderSize?.self) { group in
            var waiting = folders.makeIterator()
            var sizes: [FolderSize] = []
            var done = 0
            for _ in 0..<3 { if let next = waiting.next() { group.addTask { await measure(next) } } }
            while let size = await group.next() {
                if let size { sizes.append(size) }
                done += 1
                progress(done, folders.count)
                if !Task.isCancelled, let next = waiting.next() { group.addTask { await measure(next) } }
            }
            return sizes
        }
    }

    /// `du` counts disk blocks really used, counts hard links once and stays on this disk.
    /// Running it as a background-priority child keeps the scan's memory out of the app.
    static func measure(_ folder: KnownFolder) async -> FolderSize? {
        guard FileManager.default.fileExists(atPath: folder.path) else { return nil }
        let result = await Command("/usr/sbin/taskpolicy", ["-b", "/usr/bin/du", "-skx", folder.path]).run()
        let kilobytes = result.output.split(separator: "\t").first.flatMap { Int64($0) }
        return FolderSize(name: folder.name, bytes: (kilobytes ?? 0) * 1024, partial: result.status != 0 || kilobytes == nil)
    }
}

/// Runs one child process; cancelling the calling task ends it.
private final class Command: @unchecked Sendable {
    private let process = Process()
    private let output = Pipe()
    private let lock = NSLock()

    init(_ executable: String, _ arguments: [String]) {
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
    }

    func run() async -> (output: String, status: Int32) {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                process.terminationHandler = { [output] process in
                    // One short line, so it always fits the pipe's buffer before the process ends.
                    let data = (try? output.fileHandleForReading.readToEnd()) ?? Data()
                    continuation.resume(returning: (String(decoding: data, as: UTF8.self), process.terminationStatus))
                }
                lock.withLock {
                    do {
                        if Task.isCancelled { throw CancellationError() }
                        try process.run()
                    } catch {
                        process.terminationHandler = nil
                        continuation.resume(returning: ("", -1))
                    }
                }
            }
        } onCancel: {
            lock.withLock { if process.isRunning { process.terminate() } }
        }
    }
}
