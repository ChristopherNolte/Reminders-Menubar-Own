import Foundation

/// A time typed in a title, such as "in 2h", "tomorrow 9am" or "at 18:00": when to notify.
struct TimePhrase: Hashable, Sendable {
    enum When: Hashable, Sendable {
        /// Counted from the moment of adding.
        case after(minutes: Double)
        /// Without a day, the next time the clock shows it.
        case clock(hour: Int, minute: Int, day: Day?)
    }

    enum Day: String, Sendable { case today, tomorrow }

    /// The words as typed.
    let text: String
    let when: When
    /// The title without those words.
    let remainingTitle: String

    /// Finds the last one. Nil if there is none, or if nothing else would be left as the title.
    init?(in title: String) {
        // Of phrases that end at the same place, the longest has the most detail: "tomorrow at 9am", not "at 9am".
        let found = Self.matches(in: title).max {
            ($0.range.upperBound, $1.range.lowerBound) < ($1.range.upperBound, $0.range.lowerBound)
        }
        guard let found, let remaining = Self.title(title, without: found.range) else { return nil }
        text = String(title[found.range])
        when = found.when
        remainingTitle = remaining
    }

    /// To the minute, because reminders have no seconds.
    func due(from now: Date, calendar: Calendar = .current) -> ReminderDue {
        let date: Date
        switch when {
        case .after(let minutes):
            let time = (now.timeIntervalSinceReferenceDate / 60 + minutes).rounded() * 60
            date = Date(timeIntervalSinceReferenceDate: time)
        case .clock(let hour, let minute, let day):
            func time(daysAhead: Int) -> Date {
                let day = calendar.date(byAdding: .day, value: daysAhead, to: now) ?? now
                return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
            }
            let isOver = day == nil && time(daysAhead: 0) <= now
            date = time(daysAhead: day == .tomorrow || isOver ? 1 : 0)
        }
        return ReminderDue(date: date, hasTime: true)
    }

    // MARK: Finding

    private static let patterns: [String] = {
        let hours = #"(?<hours>\d{1,3}(?:[.,]\d{1,2})?)\s*(?:hours?|hrs?|h)"#
        let moreMinutes = #"(?<more>\d{1,4})\s*(?:minutes?|mins?|m)"#
        let minutes = #"(?<minutes>\d{1,4})\s*(?:minutes?|mins?|m)"#
        // A bare number isn't a time: it needs minutes, or am or pm.
        let time = #"(?<hour>\d{1,2})(?::(?<minute>\d{2})|(?=\s*[ap]m(?![\p{L}\p{N}])))(?:\s*(?<half>[ap]m))?"#
        let day = "(?<day>today|tomorrow)"
        return [
            #"in\s+(?:\#(hours)(?:\s*(?:and\s+)?\#(moreMinutes))?|\#(minutes))"#,
            #"\#(day),?\s+(?:at\s+)?\#(time)"#,
            #"(?:at\s+)?\#(time)\s+\#(day)"#,
            #"at\s+\#(time)"#,
        ].map {
            // Not inside other words or ranges, such as "check-in 5m" or "at 9:00-10:00".
            #"(?<![\p{L}\p{N}:.-])\#($0)(?![\p{L}\p{N}–-]|[:.]\d)"#
        }
    }()

    private static func matches(in title: String) -> [(range: Range<String.Index>, when: When)] {
        let whole = NSRange(title.startIndex..., in: title)
        var found: [(range: Range<String.Index>, when: When)] = []
        for (index, pattern) in patterns.enumerated() {
            guard let expression = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { continue }
            for match in expression.matches(in: title, range: whole) {
                func group(_ name: String) -> String? {
                    Range(match.range(withName: name), in: title).map { title[$0].lowercased() }
                }
                let when = index == 0
                    ? duration(hours: group("hours"), minutes: group("more") ?? group("minutes"))
                    : clock(
                        hour: group("hour"), minute: group("minute"), half: group("half"),
                        // The last pattern has no day.
                        day: index < 3 ? group("day") : nil
                    )
                if let when, let range = Range(match.range, in: title) { found.append((range, when)) }
            }
        }
        return found
    }

    private static func duration(hours: String?, minutes: String?) -> When? {
        let hours = hours.flatMap { Double($0.replacingOccurrences(of: ",", with: ".")) } ?? 0
        let total = hours * 60 + (minutes.flatMap { Double($0) } ?? 0)
        return total >= 1 ? .after(minutes: total) : nil
    }

    private static func clock(hour: String?, minute: String?, half: String?, day: String?) -> When? {
        guard var hour = hour.flatMap({ Int($0) }) else { return nil }
        let minute = minute.flatMap { Int($0) } ?? 0
        if let half {
            guard (1...12).contains(hour) else { return nil }
            hour = hour % 12 + (half == "pm" ? 12 : 0)
        }
        guard hour < 24, minute < 60 else { return nil }
        return .clock(hour: hour, minute: minute, day: day.flatMap { Day(rawValue: $0) })
    }

    private static func title(_ title: String, without range: Range<String.Index>) -> String? {
        let before = title[..<range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        let after = title[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        let remaining = if before.isEmpty {
            // "in 2h: call Mom"
            after.trimmingCharacters(in: CharacterSet(charactersIn: ",;:-– "))
        } else if after.isEmpty || ",.;:!?)".contains(after.prefix(1)) {
            before + after
        } else {
            before + " " + after
        }
        return remaining.contains { $0.isLetter || $0.isNumber } ? remaining : nil
    }
}

extension ReminderDraft {
    /// Moves the phrase from the title into the due time, which comes with a notification.
    mutating func apply(_ phrase: TimePhrase, now: Date) {
        title = phrase.remainingTitle
        setDue(phrase.due(from: now))
    }
}
