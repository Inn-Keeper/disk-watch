import Foundation

enum Wording {
    static func size(_ bytes: Int64, locale: Locale = .current) -> String {
        bytes.formatted(.byteCount(style: .file).locale(locale))
    }

    static func size(_ folder: FolderSize) -> String {
        size(folder.bytes) + (folder.partial ? " (partial)" : "")
    }

    static func change(_ bytes: Int64, partial: Bool, locale: Locale = .current) -> String {
        if bytes == 0 && partial { return "not fully read" }
        return (bytes < 0 ? "−" : "+") + size(abs(bytes), locale: locale) + (partial ? " (partial)" : "")
    }

    static func unexplained(_ bytes: Int64) -> String {
        bytes < 0 ? "Other space freed" : "Unexplained"
    }

    static func dropTitle(
        lost: Int64, from start: Date, to end: Date, now: Date, calendar: Calendar = .current, locale: Locale = .current
    ) -> String {
        let time = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).hour().minute()
        let dateAndTime = time.month(.abbreviated).day()
        let oneDay = calendar.isDate(start, inSameDayAs: end)
        let from = start.formatted(oneDay && calendar.isDate(start, inSameDayAs: now) ? time : dateAndTime)
        let to = end.formatted(oneDay ? time : dateAndTime)
        return "\(size(lost, locale: locale)) lost, \(from) to \(to)"
    }
}
