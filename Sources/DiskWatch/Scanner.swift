import Foundation

struct KnownFolder: Sendable {
    let name: String
    let path: String
}

/// A file or folder shown while browsing. Never saved.
struct DiskItem: Sendable, Identifiable {
    var id: String { path }
    let name: String
    let path: String
    let bytes: Int64
    let partial: Bool
    let isFolder: Bool
}

struct FolderContents: Sendable {
    var items: [DiskItem]
    /// How many smaller items were left out.
    var smallerItems = 0
    /// Something inside couldn't be read, so sizes may be too low.
    var incomplete = false
}

extension DiskItem {
    init(_ folder: FolderSize, path: String) {
        var isDirectory: ObjCBool = false
        FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
        self.init(name: folder.name, path: path, bytes: folder.bytes, partial: folder.partial, isFolder: isDirectory.boolValue)
    }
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

    /// For folders where deleting files by hand breaks something or loses the user's work.
    static func advice(for path: String) -> String? {
        let advice = [
            "iOS simulators": "Delete simulators in Xcode (Window > Devices and Simulators), not in Finder.",
            "Claude app and VM": "Holds your Claude sessions and settings. Clear space from Claude's own settings.",
            "Claude Code": "Holds your Claude Code chats and settings.",
            "Codex": "Holds your Codex chats and settings.",
            "Ollama models": "Remove models with \"ollama rm\", not in Finder.",
            "Colima (Docker)": "A virtual machine's disk. Free space with \"docker system prune\", not in Finder.",
            "Android": "Holds your emulators. Delete them in Android Studio's Device Manager.",
            "VS Code": "Holds VS Code settings and backups of unsaved files.",
        ]
        return known.first { $0.path == path }.flatMap { advice[$0.name] }
    }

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

    static let mostItemsKept = 500

    /// What's directly inside a folder, largest first.
    static func contents(of path: String) async -> FolderContents {
        // One `du` sizes all subfolders in a single pass.
        let result = await run(["-xk", "-d", "1", path])
        var folderSizes: [String: Int64] = [:]
        for line in result.output.split(separator: "\n") {
            let parts = line.split(separator: "\t", maxSplits: 1)
            if parts.count == 2, let kilobytes = Int64(parts[0]) { folderSizes[String(parts[1])] = kilobytes * 1024 }
        }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []
        let items = names.compactMap { name -> DiskItem? in
            let itemPath = path + "/" + name
            var info = stat()
            guard lstat(itemPath, &info) == 0 else { return nil }
            let isFolder = info.st_mode & S_IFMT == S_IFDIR
            return DiskItem(
                name: name,
                path: itemPath,
                bytes: isFolder ? folderSizes[itemPath] ?? 0 : Int64(info.st_blocks) * 512,
                partial: isFolder && (folderSizes[itemPath] == nil || access(itemPath, R_OK | X_OK) != 0),
                isFolder: isFolder
            )
        }
        .sorted { $0.bytes > $1.bytes }
        return FolderContents(
            items: Array(items.prefix(mostItemsKept)),
            smallerItems: max(0, items.count - mostItemsKept),
            incomplete: result.status != 0
        )
    }

    private static func run(_ arguments: [String]) async -> (output: String, status: Int32) {
        await Command("/usr/sbin/taskpolicy", ["-b", "/usr/bin/du"] + arguments).run()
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
        let result = await run(["-skx", folder.path])
        let kilobytes = result.output.split(separator: "\t").first.flatMap { Int64($0) }
        return FolderSize(name: folder.name, bytes: (kilobytes ?? 0) * 1024, partial: result.status != 0 || kilobytes == nil)
    }
}

/// Runs one child process; cancelling the calling task ends it.
private final class Command: @unchecked Sendable {
    private let process = Process()
    private let output = Pipe()
    private let lock = NSLock()
    private let exited = DispatchSemaphore(value: 0)

    init(_ executable: String, _ arguments: [String]) {
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        // Not `waitUntilExit`: off the main thread it can miss the exit and wait forever.
        process.terminationHandler = { [exited] _ in exited.signal() }
    }

    func run() async -> (output: String, status: Int32) {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                lock.withLock {
                    do {
                        if Task.isCancelled { throw CancellationError() }
                        try process.run()
                    } catch {
                        continuation.resume(returning: ("", -1))
                        return
                    }
                    // Read while it runs: a full pipe would otherwise stop `du` forever.
                    DispatchQueue.global(qos: .utility).async { [self] in
                        let data = (try? output.fileHandleForReading.readToEnd()) ?? Data()
                        exited.wait()
                        continuation.resume(returning: (String(decoding: data, as: UTF8.self), process.terminationStatus))
                    }
                }
            }
        } onCancel: {
            lock.withLock { if process.isRunning { process.terminate() } }
        }
    }
}
