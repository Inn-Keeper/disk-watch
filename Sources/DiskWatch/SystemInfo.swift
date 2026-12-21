import Foundation

enum SystemInfo {
    /// Matches `df`. The "important usage" variant also counts purgeable space, which hides real drops.
    static func freeBytes() throws -> Int64 {
        // A new URL each time: resource values are cached per URL.
        let home = URL(fileURLWithPath: NSHomeDirectory())
        guard let free = try home.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity else {
            throw CocoaError(.fileReadUnknown)
        }
        return Int64(free)
    }

    /// Space set aside on disk for swap, which is what lowers free space. Not the part in use.
    static func swapBytes() -> Int64 {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return 0 }
        return Int64(usage.xsu_total)
    }

    static func processPaths() -> [String] {
        // Extra room for processes that start between the two calls.
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        return pids.prefix(max(0, Int(count))).compactMap { pid in
            let length = Int(proc_pidpath(pid, &buffer, UInt32(buffer.count)))
            return length > 0 ? String(decoding: buffer[..<length], as: UTF8.self) : nil
        }
    }

    private static let toolApps = [
        "Claude.app": "Claude", "claude.app": "Claude", "ChatGPT.app": "ChatGPT", "Cursor.app": "Cursor",
        "Visual Studio Code.app": "VS Code", "Ollama.app": "Ollama", "Docker.app": "Docker/Colima",
        "Simulator.app": "iOS Simulator",
    ]
    // Xcode is matched by executable only: its app also holds everyday tools such as git.
    private static let toolExecutables = [
        "claude": "Claude", "codex": "Codex", "ollama": "Ollama", "colima": "Docker/Colima",
        "limactl": "Docker/Colima", "Xcode": "Xcode", "xcodebuild": "Xcode", "launchd_sim": "iOS Simulator",
    ]

    /// Whole names only, so "CursorUIViewService" is not taken for Cursor.
    static func tools(in paths: [String]) -> Set<String> {
        var found: Set<String> = []
        for path in paths {
            let parts = path.split(separator: "/").map(String.init)
            for part in parts { if let tool = toolApps[part] { found.insert(tool) } }
            // Claude Code's own installer names the program after its version: claude/versions/2.1.330
            if parts.suffix(3).starts(with: ["claude", "versions"]) { found.insert("Claude") }
            if let last = parts.last, let tool = toolExecutables[last] { found.insert(tool) }
        }
        return found
    }
}
