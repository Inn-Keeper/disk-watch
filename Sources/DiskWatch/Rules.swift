import Foundation

enum ScanReason { case first, drop, rise, daily }

/// Decisions and arithmetic only: no clock, disk or UI access.
enum Rules {
    static let dropSize: Int64 = 2_000_000_000
    static let lowSpace: Int64 = 10_000_000_000
    static let rearmSpace: Int64 = 15_000_000_000
    static let smallestListed: Int64 = 50_000_000
    static let scanCooldown: TimeInterval = 10 * 60
    static let day: TimeInterval = 24 * 60 * 60
    static let keptDays: TimeInterval = 90
    static let keptReports = 1000

    static func scanReason(
        free: Int64, now: Date, baseline: Baseline?, peak: Peak? = nil, lastScanStart: Date?
    ) -> ScanReason? {
        // A negative wait means the clock moved back, so the cooldown can't be trusted.
        if let lastScanStart, (0..<scanCooldown).contains(now.timeIntervalSince(lastScanStart)) { return nil }
        guard let baseline else { return .first }
        // Measured from the peak, so a loss right after a cleanup isn't mistaken for a gain.
        if max(baseline.free, peak?.free ?? 0) - free >= dropSize { return .drop }
        let gained = free - baseline.free
        if gained >= dropSize { return .rise }
        // A small loss keeps the old baseline, so slow drops add up until they are reported.
        if gained >= 0, now.timeIntervalSince(baseline.date) >= day { return .daily }
        return nil
    }

    static func report(from old: Baseline, to new: Baseline, peak: Peak? = nil, tools: Set<String>) -> DropReport? {
        let refilled = max(0, (peak?.free ?? 0) - old.free)
        let lost = old.free + refilled - new.free
        guard lost >= dropSize else { return nil }

        let before = Dictionary(old.folders.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let after = Dictionary(new.folders.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        var unread: Set<String> = []
        var changes = Set(before.keys).union(after.keys).map { name -> Change in
            let a = before[name], b = after[name]
            var bytes = (b?.bytes ?? 0) - (a?.bytes ?? 0)
            // Reading less of a folder looks just like it shrinking, so don't claim space was freed.
            if b?.partial == true, bytes < 0 {
                if bytes <= -smallestListed { unread.insert(name) }
                bytes = 0
            }
            // Never read before, so there is nothing to compare with.
            if a?.partial == true, a?.bytes == 0, bytes > 0 {
                if bytes >= smallestListed { unread.insert(name) }
                bytes = 0
            }
            return Change(name: name, bytes: bytes, partial: a?.partial == true || b?.partial == true)
        }
        changes.append(Change(name: "Swap (low RAM)", bytes: new.swap - old.swap, partial: false))

        return DropReport(
            start: refilled > 0 ? peak?.date ?? old.date : old.date,
            end: new.date,
            lost: lost,
            changes: changes
                .filter { abs($0.bytes) >= smallestListed || unread.contains($0.name) }
                .sorted { ($0.bytes, $1.name) > ($1.bytes, $0.name) },
            unexplained: lost - refilled - changes.reduce(0) { $0 + $1.bytes },
            refilled: refilled > 0 ? refilled : nil,
            tools: tools.sorted()
        )
    }

    /// A folder that suddenly can't be read keeps its last size, or its return would look like growth.
    static func keepingLastSizes(_ folders: [FolderSize], from old: [FolderSize]) -> [FolderSize] {
        folders.map { folder in
            guard folder.partial, folder.bytes == 0, let last = old.first(where: { $0.name == folder.name }) else {
                return folder
            }
            return FolderSize(name: folder.name, bytes: last.bytes, partial: true)
        }
    }

    /// Warns once, then stays quiet until there is comfortably more space again.
    static func alert(free: Int64, armed: Bool) -> (notify: Bool, armed: Bool) {
        if free < lowSpace { return (armed, false) }
        return (false, armed || free > rearmSpace)
    }

    static func trim(_ reports: [DropReport], now: Date) -> [DropReport] {
        Array(reports.filter { now.timeIntervalSince($0.end) <= keptDays * day }.suffix(keptReports))
    }
}
