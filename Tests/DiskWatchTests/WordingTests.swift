import Foundation
import Testing
@testable import DiskWatch

@Suite struct WordingTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    private let us = Locale(identifier: "en_US")
    private let twoPM = Date(timeIntervalSince1970: 1_800_021_600)  // 15 Jan 2027, 14:00 UTC

    private func title(now: Date) -> String {
        Wording.dropTitle(lost: 6_200_000_000, since: twoPM, now: now, calendar: calendar, locale: us)
            .replacingOccurrences(of: "\u{202F}", with: " ")
    }

    @Test func dropFromTodayShowsTheTime() {
        #expect(title(now: twoPM + 3600) == "6.2 GB lost since 2:00 PM")
    }
    @Test func olderDropAlsoShowsTheDate() {
        #expect(title(now: twoPM + 86400) == "6.2 GB lost since Jan 15 at 2:00 PM")
    }
    @Test func changesCarryTheirSign() {
        #expect(Wording.change(3_100_000_000, partial: false, locale: us) == "+3.1 GB")
        #expect(Wording.change(-1_000_000_000, partial: false, locale: us) == "−1 GB")
        #expect(Wording.change(2_000_000_000, partial: true, locale: us) == "+2 GB (partial)")
    }
    @Test func unexplainedIsNamedByItsDirection() {
        #expect(Wording.unexplained(300_000_000) == "Unexplained")
        #expect(Wording.unexplained(-300_000_000) == "Other space freed")
    }
}
