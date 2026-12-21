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

    private func title(end: Date, now: Date) -> String {
        Wording.dropTitle(lost: 6_200_000_000, from: twoPM, to: end, now: now, calendar: calendar, locale: us)
            .replacingOccurrences(of: "\u{202F}", with: " ")
    }

    @Test func dropFromTodayShowsItsTimes() {
        #expect(title(end: twoPM + 4200, now: twoPM + 5000) == "6.2 GB lost, 2:00 PM to 3:10 PM")
    }
    @Test func olderDropAlsoShowsItsDate() {
        #expect(title(end: twoPM + 4200, now: twoPM + 86400) == "6.2 GB lost, Jan 15 at 2:00 PM to 3:10 PM")
    }
    @Test func dropAcrossDaysShowsBothDates() {
        #expect(title(end: twoPM + 86400, now: twoPM + 90000) == "6.2 GB lost, Jan 15 at 2:00 PM to Jan 16 at 2:00 PM")
    }
    @Test func folderThatCouldNotBeReadSaysSo() {
        #expect(Wording.change(0, partial: true, locale: us) == "not fully read")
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
