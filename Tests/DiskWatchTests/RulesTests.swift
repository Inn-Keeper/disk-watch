import Foundation
import Testing
@testable import DiskWatch

private func gb(_ value: Double) -> Int64 { Int64((value * 1_000_000_000).rounded()) }
private let t = Date(timeIntervalSince1970: 1_800_000_000)
private let hour: TimeInterval = 3600

private func base(_ free: Double, swap: Double = 0, _ folders: [FolderSize] = [], at date: Date = t) -> Baseline {
    Baseline(date: date, free: gb(free), swap: gb(swap), folders: folders)
}
private func folder(_ name: String, _ size: Double, partial: Bool = false) -> FolderSize {
    FolderSize(name: name, bytes: gb(size), partial: partial)
}

@Suite struct ScanReasonTests {
    private func reason(_ free: Double, hours: Double = 1, from baseline: Double = 20) -> ScanReason? {
        Rules.scanReason(free: gb(free), now: t + hours * hour, baseline: base(baseline), lastScanStart: t)
    }

    @Test func firstScanWhenThereIsNoBaseline() {
        #expect(Rules.scanReason(free: gb(20), now: t, baseline: nil, lastScanStart: nil) == .first)
    }
    @Test func dropStartsAtTwoGB() {
        #expect(reason(18) == .drop)
        #expect(reason(18.1) == nil)
    }
    @Test func riseResetsTheBaseline() { #expect(reason(22) == .rise) }
    @Test func baselineIsRefreshedDaily() { #expect(reason(20, hours: 25) == .daily) }
    @Test func slowLossKeepsTheOldBaseline() { #expect(reason(19, hours: 25) == nil) }
    @Test func scansAreTenMinutesApart() {
        #expect(reason(15, hours: 9.0 / 60) == nil)
        #expect(reason(15, hours: 10.0 / 60) == .drop)
    }
    @Test func clockMovedBackIgnoresTheCooldown() { #expect(reason(15, hours: -5) == .drop) }
    @Test func lossFromAPeakAboveTheBaselineIsADrop() {
        let peak = Peak(date: t + 60, free: gb(40))
        #expect(Rules.scanReason(free: gb(13), now: t + hour, baseline: base(10), peak: peak, lastScanStart: t) == .drop)
    }
    @Test func dropAfterACleanupIsNoticed() {
        #expect(reason(17, from: 5) == .rise)
        #expect(reason(11, from: 17) == .drop)
    }
}

@Suite struct ReportTests {
    @Test func explainsADrop() throws {
        let old = base(20, swap: 1, [folder("npm", 6), folder("Claude", 8)])
        let new = base(13.8, swap: 3, [folder("npm", 6.8), folder("Claude", 11.1)], at: t + hour)
        let report = try #require(Rules.report(from: old, to: new, tools: ["Codex", "Claude"]))
        #expect(report.lost == gb(6.2))
        #expect(report.changes.map(\.name) == ["Claude", "Swap (low RAM)", "npm"])
        #expect(report.changes.map(\.bytes) == [gb(3.1), gb(2), gb(0.8)])
        #expect(report.unexplained == gb(0.3))
        #expect(report.tools == ["Claude", "Codex"])
        #expect(report.start == t && report.end == t + hour)
    }
    @Test func unexplainedIsNegativeWhenOtherSpaceWasFreed() throws {
        let report = try #require(Rules.report(from: base(20, [folder("npm", 1)]), to: base(18, [folder("npm", 4)]), tools: []))
        #expect(report.unexplained == gb(-1))
    }
    @Test func shrinkingFoldersCountToo() throws {
        let report = try #require(Rules.report(
            from: base(20, [folder("a", 5), folder("b", 1)]), to: base(17, [folder("a", 4), folder("b", 5)]), tools: []))
        #expect(report.unexplained == 0)
        #expect(report.changes.map(\.bytes) == [gb(4), gb(-1)])
    }
    @Test func noReportWhenSpaceCameBackDuringTheScan() {
        #expect(Rules.report(from: base(20), to: base(18.5), tools: []) == nil)
    }
    @Test func partialReadingsAreMarked() throws {
        let report = try #require(Rules.report(
            from: base(20, [folder("a", 1, partial: true)]), to: base(17, [folder("a", 4)]), tools: []))
        #expect(report.changes.first?.partial == true)
    }
    @Test func folderThatBecameUnreadableIsNotShownAsFreed() throws {
        let report = try #require(Rules.report(
            from: base(20, [folder("a", 9)]), to: base(17, [folder("a", 0, partial: true)]), tools: []))
        #expect(report.changes == [Change(name: "a", bytes: 0, partial: true)])
        #expect(report.unexplained == gb(3))
    }
    @Test func shrinkOfAPartlyReadFolderIsNotShownAsFreed() throws {
        let report = try #require(Rules.report(
            from: base(20, [folder("a", 9, partial: true)]), to: base(17, [folder("a", 2, partial: true)]), tools: []))
        #expect(report.changes == [Change(name: "a", bytes: 0, partial: true)])
        #expect(report.unexplained == gb(3))
    }
    @Test func unreadableFolderKeepsItsLastKnownSize() {
        let kept = Rules.keepingLastSizes([folder("a", 0, partial: true), folder("b", 2, partial: true), folder("c", 0)],
                                          from: [folder("a", 9), folder("b", 5), folder("c", 4)])
        #expect(kept == [folder("a", 9, partial: true), folder("b", 2, partial: true), folder("c", 0)])
    }
    @Test func spaceFreedThenUsedAgainIsItsOwnLine() throws {
        // 10 GB free, npm cleaned up to 40, then npm refilled down to 13.
        let report = try #require(Rules.report(
            from: base(10, [folder("npm", 35)]), to: base(13, [folder("npm", 32)], at: t + hour),
            peak: Peak(date: t + 60, free: gb(40)), tools: []))
        #expect(report.lost == gb(27))
        #expect(report.start == t + 60)
        #expect(report.refilled == gb(30))
        #expect(report.changes.map(\.bytes) == [gb(-3)])
        #expect(report.unexplained == 0)
    }
    @Test func folderNeverReadBeforeIsNotShownAsGrowth() throws {
        let report = try #require(Rules.report(
            from: base(20, [folder("a", 0, partial: true)]), to: base(17, [folder("a", 23)]), tools: []))
        #expect(report.changes == [Change(name: "a", bytes: 0, partial: true)])
        #expect(report.unexplained == gb(3))
    }
    @Test func newAndMissingFoldersCountFromAndToZero() throws {
        let report = try #require(Rules.report(from: base(20, [folder("gone", 1)]), to: base(17, [folder("new", 4)]), tools: []))
        #expect(report.changes.map(\.name) == ["new", "gone"])
        #expect(report.unexplained == 0)
    }
    @Test func tinyChangesAreHiddenButStillCounted() throws {
        let report = try #require(Rules.report(from: base(20, [folder("a", 1)]), to: base(17, [folder("a", 1.04)]), tools: []))
        #expect(report.changes.isEmpty)
        #expect(report.unexplained == gb(2.96))
    }
}

@Suite struct AlertTests {
    @Test func warnsOnceBelowTenGB() {
        #expect(Rules.alert(free: gb(9.9), armed: true) == (true, false))
        #expect(Rules.alert(free: gb(9.9), armed: false) == (false, false))
    }
    @Test func rearmsAboveFifteenGB() {
        #expect(Rules.alert(free: gb(12), armed: false) == (false, false))
        #expect(Rules.alert(free: gb(15.1), armed: false) == (false, true))
    }
}

@Suite struct TrimTests {
    private func report(_ end: Date) -> DropReport {
        DropReport(start: end, end: end, lost: gb(2), changes: [], unexplained: 0, tools: [])
    }
    @Test func removesReportsOlderThanNinetyDays() {
        let kept = report(t - 89 * 24 * hour)
        #expect(Rules.trim([report(t - 91 * 24 * hour), kept], now: t) == [kept])
    }
    @Test func keepsTheNewestThousand() {
        let all = (0...1000).map { report(t + Double($0)) }
        #expect(Rules.trim(all, now: t + 2000) == Array(all.dropFirst()))
    }
}
