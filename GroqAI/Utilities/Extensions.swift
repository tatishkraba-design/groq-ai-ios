import Foundation

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension Bundle {
    var appVersion: String {
        let version = infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}

enum Fmt {
    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .none
        f.timeStyle = .short
        return f
    }()

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        return f
    }()

    private static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("EEEE")
        return f
    }()

    static func time(_ date: Date) -> String {
        timeFormatter.locale = Lang.locale
        return timeFormatter.string(from: date)
    }

    static func date(_ date: Date) -> String {
        dateFormatter.locale = Lang.locale
        return dateFormatter.string(from: date)
    }

    static func dateTime(_ date: Date) -> String {
        "\(Fmt.date(date)), \(Fmt.time(date))"
    }

    /// Короткая относительная дата для списков чатов.
    static func relative(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return time(date) }
        if calendar.isDateInYesterday(date) { return L("Вчера", "Yesterday") }
        if let days = calendar.dateComponents([.day], from: date, to: Date()).day, days < 7 {
            weekdayFormatter.locale = Lang.locale
            return weekdayFormatter.string(from: date).capitalized(with: Lang.locale)
        }
        return Fmt.date(date)
    }

    static func bytes(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }

    static func tokens(_ count: Int) -> String {
        if count >= 1_000_000 { return String(format: "%.1fM", Double(count) / 1_000_000) }
        if count >= 1000 { return "\(count / 1000)K" }
        return "\(count)"
    }
}

/// Разделяет «рассуждения» (<think>…</think>), которые некоторые модели выводят прямо в текст ответа.
enum ThinkingParser {
    static func split(_ text: String) -> (thinking: String?, answer: String) {
        guard let start = text.range(of: "<think>") else { return (nil, text) }
        let before = String(text[..<start.lowerBound])
        if let end = text.range(of: "</think>", range: start.upperBound..<text.endIndex) {
            let thinking = String(text[start.upperBound..<end.lowerBound]).trimmed
            let answer = (before + String(text[end.upperBound...])).trimmed
            return (thinking, answer)
        }
        // Рассуждение ещё идёт (стриминг)
        return (String(text[start.upperBound...]).trimmed, before.trimmed)
    }

    static func strip(_ text: String) -> String {
        split(text).answer
    }
}
