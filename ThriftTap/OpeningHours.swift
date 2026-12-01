import Foundation

/// Small parser for the common `opening_hours` formats used by OpenStreetMap
/// and the shop editor. It intentionally ignores holiday/month exceptions and
/// returns `nil` when it cannot understand the value, so callers can choose
/// whether unknown hours should be included.
struct OpeningHours: Sendable {
    struct Interval: Sendable, Hashable {
        let open: Int
        let close: Int
    }

    private let intervalsByWeekday: [Int: [Interval]]
    private let isTwentyFourSeven: Bool

    static func parse(_ raw: String?) -> OpeningHours? {
        guard let raw else { return nil }
        let text = raw
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        if text.contains("24/7")
            || text.contains("24 hours")
            || text.contains("open 24")
            || text.contains("daily 24") {
            return OpeningHours(intervalsByWeekday: [:], isTwentyFourSeven: true)
        }

        var parsed: [Int: [Interval]] = [:]
        var sawRule = false

        for rawRule in text.split(separator: ";") {
            var rule = String(rawRule).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rule.isEmpty else { continue }
            if rule.contains("closed") || rule.hasSuffix(" off") { continue }
            if rule.hasPrefix("open ") { rule.removeFirst(5) }

            guard let timeRange = firstTimeRange(in: rule) else { continue }
            let dayPart = String(rule[..<timeRange.range.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let days = parseDays(dayPart)
            let dayList = days.isEmpty ? Array(1...7) : days
            guard !dayList.isEmpty, !timeRange.intervals.isEmpty else { continue }

            for day in dayList {
                parsed[day, default: []].append(contentsOf: timeRange.intervals)
            }
            sawRule = true
        }

        guard sawRule else { return nil }
        return OpeningHours(intervalsByWeekday: parsed, isTwentyFourSeven: false)
    }

    func isOpen(at date: Date = Date(), calendar: Calendar = .current) -> Bool? {
        if isTwentyFourSeven { return true }

        let components = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        guard let weekday = components.weekday,
              let hour = components.hour,
              let minute = components.minute else {
            return nil
        }

        let now = hour * 60 + minute
        var intervals = intervalsByWeekday[weekday] ?? []

        let previous = weekday == 1 ? 7 : weekday - 1
        for interval in intervalsByWeekday[previous] ?? [] where interval.close > 1440 {
            intervals.append(Interval(open: 0, close: interval.close - 1440))
        }

        guard !intervals.isEmpty else { return false }

        return intervals.contains { interval in
            if interval.close > 1440 {
                return now >= interval.open || now < (interval.close - 1440)
            }
            return now >= interval.open && now < interval.close
        }
    }

    private static func firstTimeRange(in text: String) -> (range: Range<String.Index>, intervals: [Interval])? {
        guard let regex = try? NSRegularExpression(
            pattern: #"(\d{1,2})(?::(\d{2}))?\s*(am|pm)?\s*-\s*(\d{1,2})(?::(\d{2}))?\s*(am|pm)?"#,
            options: [.caseInsensitive]
        ) else {
            return nil
        }

        let nsText = text as NSString
        guard let match = regex.firstMatch(
            in: text,
            options: [],
            range: NSRange(location: 0, length: nsText.length)
        ), let range = Range(match.range, in: text) else {
            return nil
        }

        func group(_ index: Int) -> String? {
            let range = match.range(at: index)
            guard range.location != NSNotFound else { return nil }
            return nsText.substring(with: range)
        }

        guard let openHour = group(1),
              let closeHour = group(4),
              let open = minutes(hour: openHour,
                                 minute: group(2),
                                 meridiem: group(3)),
              var close = minutes(hour: closeHour,
                                  minute: group(5),
                                  meridiem: group(6)) else {
            return nil
        }

        let hasMeridiem = group(3) != nil || group(6) != nil
        if !hasMeridiem {
            let openValue = Int(openHour) ?? 0
            let closeValue = Int(closeHour) ?? 0
            if closeValue <= 12, openValue < 12, closeValue < openValue {
                close += 12 * 60
            }
        }

        if close <= open {
            close += 1440
        }

        return (range, [Interval(open: open, close: close)])
    }

    private static func minutes(hour: String, minute: String?, meridiem: String?) -> Int? {
        guard var value = Int(hour) else { return nil }
        let minutes = Int(minute ?? "") ?? 0
        guard (0...23).contains(value), (0...59).contains(minutes) else { return nil }

        if let meridiem {
            if meridiem == "pm", value < 12 {
                value += 12
            } else if meridiem == "am", value == 12 {
                value = 0
            }
        }

        return value * 60 + minutes
    }

    private static func parseDays(_ text: String) -> [Int] {
        let compact = text
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: ".", with: "")
        guard !compact.isEmpty else { return [] }
        if compact.contains("daily") || compact.contains("everyday") {
            return Array(1...7)
        }

        var days = Set<Int>()

        for token in compact.split(separator: ",") {
            let value = String(token)
            if value.contains("-") {
                let parts = value.split(separator: "-").map(String.init)
                guard parts.count == 2,
                      let start = weekday(for: parts[0]),
                      let end = weekday(for: parts[1]) else {
                    continue
                }

                var day = start
                while true {
                    days.insert(day)
                    if day == end { break }
                    day = day == 7 ? 1 : day + 1
                }
            } else if let day = weekday(for: value) {
                days.insert(day)
            }
        }

        return Array(days)
    }

    private static func weekday(for token: String) -> Int? {
        let value = token.lowercased()
        if value.hasPrefix("sun") || value == "su" { return 1 }
        if value.hasPrefix("mon") || value == "mo" { return 2 }
        if value.hasPrefix("tue") || value == "tu" { return 3 }
        if value.hasPrefix("wed") || value == "we" { return 4 }
        if value.hasPrefix("thu") || value == "th" { return 5 }
        if value.hasPrefix("fri") || value == "fr" { return 6 }
        if value.hasPrefix("sat") || value == "sa" { return 7 }
        return nil
    }
}

extension Shop {
    var openState: Bool? {
        schedule?.isOpen() ?? OpeningHours.parse(openingHours)?.isOpen()
    }
}
