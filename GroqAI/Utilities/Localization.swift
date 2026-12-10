import Foundation

/// Язык интерфейса. Переключается внутри приложения, без перезапуска.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case ru
    case en

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return L("Как в системе", "System")
        case .ru: return "Русский"
        case .en: return "English"
        }
    }
}

enum Lang {
    /// Текущий код языка: "ru" или "en".
    static var current: String = "ru"

    static func resolve(_ language: AppLanguage) -> String {
        switch language {
        case .ru: return "ru"
        case .en: return "en"
        case .system:
            let preferred = Locale.preferredLanguages.first ?? "en"
            return preferred.hasPrefix("ru") ? "ru" : "en"
        }
    }

    static var locale: Locale { Locale(identifier: current == "ru" ? "ru_RU" : "en_US") }
}

/// Возвращает строку на текущем языке интерфейса.
func L(_ ru: String, _ en: String) -> String {
    Lang.current == "ru" ? ru : en
}
