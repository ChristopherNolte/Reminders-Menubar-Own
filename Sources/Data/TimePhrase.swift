import Foundation

/// "in 2h", "in 30m" or "in 1h 30m" inside a title: when to notify, counted from the moment of adding.
struct TimePhrase: Hashable, Sendable {
    /// The words as typed.
    let text: String
    let seconds: TimeInterval
    /// The title without those words.
    let remainingTitle: String

    private static let pattern: String = {
        let hours = #"(\d{1,3}(?:[.,]\d{1,2})?)\s*(?:hours?|hrs?|h)"#
        let minutes = #"(\d{1,4})\s*(?:minutes?|mins?|m)"#
        // Not inside other words, such as "check-in 5m".
        return #"(?<![\p{L}\p{N}-])in\s+(?:\#(hours)(?:\s*(?:and\s+)?\#(minutes))?|\#(minutes))(?![\p{L}\p{N}-])"#
    }()

    /// Finds the last one. Nil if there is none, or if nothing else would be left as the title.
    init?(in title: String) {
        guard let expression = try? NSRegularExpression(pattern: Self.pattern, options: .caseInsensitive),
              let match = expression.matches(in: title, range: NSRange(title.startIndex..., in: title)).last,
              let range = Range(match.range, in: title) else { return nil }

        func number(_ group: Int) -> Double? {
            Range(match.range(at: group), in: title)
                .flatMap { Double(title[$0].replacingOccurrences(of: ",", with: ".")) }
        }
        let minutes = (number(1) ?? 0) * 60 + (number(2) ?? number(3) ?? 0)
        guard minutes >= 1 else { return nil }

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
        guard remaining.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }

        text = String(title[range])
        seconds = minutes * 60
        remainingTitle = remaining
    }

    /// To the nearest minute, because reminders have no seconds.
    func due(from now: Date) -> ReminderDue {
        let minute = 60.0
        let time = (now.timeIntervalSinceReferenceDate + seconds) / minute
        return ReminderDue(date: Date(timeIntervalSinceReferenceDate: time.rounded() * minute), hasTime: true)
    }
}

extension ReminderDraft {
    /// Moves the phrase from the title into the due time, which comes with a notification.
    mutating func apply(_ phrase: TimePhrase, now: Date) {
        title = phrase.remainingTitle
        setDue(phrase.due(from: now))
    }
}
