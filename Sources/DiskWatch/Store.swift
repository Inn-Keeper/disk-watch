import Foundation

struct Store: Sendable {
    var url = URL.applicationSupportDirectory.appending(path: "DiskWatch/history.json")

    func load() -> (history: History, wasDamaged: Bool) {
        guard FileManager.default.fileExists(atPath: url.path) else { return (History(), false) }
        if let data = try? Data(contentsOf: url),
           let history = try? JSONDecoder().decode(History.self, from: data),
           history.version == History().version {
            return (history, false)
        }
        // Keep the unreadable file: it may be worth recovering, or come from a newer version.
        let aside = url.deletingLastPathComponent()
            .appending(path: "history-damaged-\(Int(Date().timeIntervalSince1970 * 1000)).json")
        try? FileManager.default.moveItem(at: url, to: aside)
        return (History(), true)
    }

    /// Atomic: a full disk or a crash leaves the previous file as it was.
    func save(_ history: History) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(history).write(to: url, options: .atomic)
    }
}
