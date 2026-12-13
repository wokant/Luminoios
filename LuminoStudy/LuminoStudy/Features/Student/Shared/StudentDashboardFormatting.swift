import SwiftUI
import Foundation

enum StudentDashboardFormatting {
    static func number(_ rawValue: String) -> String {
        guard let value = Decimal(string: rawValue, locale: Locale(identifier: "en_US_POSIX")) else {
            return rawValue
        }
        let formatter = NumberFormatter()
        formatter.locale = .current
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 4
        return formatter.string(from: NSDecimalNumber(decimal: value)) ?? rawValue
    }

    static func weekdayName(_ dayOfWeek: Double, locale: Locale) -> String {
        guard dayOfWeek.isFinite, dayOfWeek.rounded() == dayOfWeek,
              (1...7).contains(Int(dayOfWeek)) else {
            return unavailableWeekdayName(locale: locale)
        }
        var calendar = Calendar.current
        calendar.locale = locale
        let symbols = calendar.weekdaySymbols
        return symbols[Int(dayOfWeek) % symbols.count]
    }

    private static func unavailableWeekdayName(locale: Locale) -> String {
        let languageCode = locale.language.languageCode?.identifier == "en" ? "en" : "es"
        let fallback = languageCode == "en" ? "Day unavailable" : "Día no disponible"
        let appBundle = Bundle(for: StudentAcademicViewModels.self)

        guard let localizationPath = appBundle.path(forResource: languageCode, ofType: "lproj"),
              let localizationBundle = Bundle(path: localizationPath) else {
            return String(localized: "Day unavailable", bundle: appBundle, locale: locale)
        }

        return localizationBundle.localizedString(forKey: "Day unavailable", value: fallback, table: nil)
    }

    static func timeOrDateTime(
        _ rawValue: String,
        locale: Locale,
        includeDate: Bool = true,
        timeZone: TimeZone = .current
    ) -> String {
        if !includeDate {
            guard let date = parseWallClockTime(rawValue, timeZone: timeZone) else { return rawValue }
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.timeZone = timeZone
            formatter.dateStyle = .none
            formatter.timeStyle = .short
            return formatter.string(from: date)
        }

        guard let date = parseDate(rawValue) ?? parseLocalTime(rawValue) else { return rawValue }
        let style = Date.FormatStyle(
            date: .abbreviated,
            time: .shortened
        ).locale(locale)
        return date.formatted(style)
    }

    static func dateOrDateTime(_ rawValue: String, locale: Locale) -> String {
        guard let date = parseDate(rawValue) else { return rawValue }
        return date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(locale))
    }

    static func civilDate(_ rawValue: String, locale: Locale) -> String {
        let datePrefix = String(rawValue.prefix(10))
        guard datePrefix.range(of: #"^[0-9]{4}-[0-9]{2}-[0-9]{2}$"#, options: .regularExpression) != nil else {
            return rawValue
        }

        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = TimeZone(secondsFromGMT: 0)
        parser.calendar = Calendar(identifier: .gregorian)
        parser.dateFormat = "yyyy-MM-dd"
        parser.isLenient = false
        guard let date = parser.date(from: datePrefix) else { return rawValue }

        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }

    private static func parseDate(_ value: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: value) { return date }
        formatter.formatOptions.insert(.withFractionalSeconds)
        return formatter.date(from: value)
    }

    private static func parseLocalTime(_ value: String) -> Date? {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = value.count == 5 ? "HH:mm" : "HH:mm:ss"
        guard let date = parser.date(from: value) else { return nil }
        return date
    }

    private static func parseWallClockTime(_ value: String, timeZone: TimeZone) -> Date? {
        // Schedule fields are institution-local clock readings; an ISO offset in
        // their wire representation must not shift the displayed class time.
        let pattern = #"^(?:[0-9]{4}-[0-9]{2}-[0-9]{2}[Tt])?([0-9]{2}:[0-9]{2}(?::[0-9]{2})?)(?:\.[0-9]+)?(?:[Zz]|[+-][0-9]{2}:?[0-9]{2})?$"#
        guard let expression = try? NSRegularExpression(pattern: pattern),
              let match = expression.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)),
              let timeRange = Range(match.range(at: 1), in: value) else {
            return nil
        }

        let time = String(value[timeRange])
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = timeZone
        parser.dateFormat = time.count == 5 ? "HH:mm" : "HH:mm:ss"
        parser.isLenient = false
        return parser.date(from: time)
    }
}
