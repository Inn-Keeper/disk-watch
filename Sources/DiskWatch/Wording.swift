import Foundation

enum Wording {
    static func size(_ bytes: Int64, locale: Locale = .current) -> String {
        bytes.formatted(.byteCount(style: .file).locale(locale))
    }

    static func size(_ folder: FolderSize) -> String {
        size(folder.bytes) + (folder.partial ? " (partial)" : "")
    }

    static func change(_ bytes: Int64, partial: Bool, locale: Locale = .current) -> String {
        (bytes < 0 ? "−" : "+") + size(abs(bytes), locale: locale) + (partial ? " (partial)" : "")
    }

    static func unexplained(_ bytes: Int64) -> String {
        bytes < 0 ? "Other space freed" : "Unexplained"
    }

    static func dropTitle(
        lost: Int64, since: Date, now: Date, calendar: Calendar = .current, locale: Locale = .current
    ) -> String {
        var style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).hour().minute()
        if !calendar.isDate(since, inSameDayAs: now) { style = style.month(.abbreviated).day() }
        return "\(size(lost, locale: locale)) lost since \(since.formatted(style))"
    }
}
