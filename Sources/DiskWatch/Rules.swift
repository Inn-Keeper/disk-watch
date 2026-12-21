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

    static func scanReason(free: Int64, now: Date, baseline: Baseline?, lastScanStart: Date?) -> ScanReason? {
        // A negative wait means the clock moved back, so the cooldown can't be trusted.
        if let lastScanStart, (0..<scanCooldown).contains(now.timeIntervalSince(lastScanStart)) { return nil }
        guard let baseline else { return .first }
        let gained = free - baseline.free
        if gained <= -dropSize { return .drop }
        if gained >= dropSize { return .rise }
        // A small loss keeps the old baseline, so slow drops add up until they are reported.
        if gained >= 0, now.timeIntervalSince(baseline.date) >= day { return .daily }
        return nil
    }

    static func report(from old: Baseline, to new: Baseline, tools: Set<String>) -> DropReport? {
        let lost = old.free - new.free
        guard lost >= dropSize else { return nil }

        let before = Dictionary(old.folders.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let after = Dictionary(new.folders.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        var changes = Set(before.keys).union(after.keys).map { name -> Change in
            let a = before[name], b = after[name]
            var bytes = (b?.bytes ?? 0) - (a?.bytes ?? 0)
            let becameUnreadable = b?.partial == true && a?.partial != true
            if becameUnreadable { bytes = max(bytes, 0) }
            return Change(name: name, bytes: bytes, partial: a?.partial == true || b?.partial == true)
        }
        changes.append(Change(name: "Swap (low RAM)", bytes: new.swap - old.swap, partial: false))

        let becamePartial = Set(new.folders.filter { $0.partial && before[$0.name]?.partial == false }.map(\.name))
        return DropReport(
            start: old.date,
            end: new.date,
            lost: lost,
            changes: changes
                .filter { abs($0.bytes) >= smallestListed || becamePartial.contains($0.name) }
                .sorted { ($0.bytes, $1.name) > ($1.bytes, $0.name) },
            unexplained: lost - changes.reduce(0) { $0 + $1.bytes },
            tools: tools.sorted()
        )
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
