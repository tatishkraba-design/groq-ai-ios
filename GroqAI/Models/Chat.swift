import Foundation

/// Параметры генерации, сохраняемые для каждого чата.
struct GenerationSettings: Codable, Hashable {
    var temperature: Double
    var topP: Double
    var maxTokens: Int
    var stream: Bool

    static let standard = GenerationSettings(temperature: 0.7, topP: 1.0, maxTokens: 4096, stream: true)
}

/// Конфигурация диалога: модель, системная инструкция, параметры.
struct ChatConfig: Hashable {
    var model: String
    var systemPrompt: String
    var settings: GenerationSettings
}

struct Chat: Identifiable, Hashable, Codable {
    var id: String
    var title: String
    var titleIsCustom: Bool
    var createdAt: Date
    var updatedAt: Date
    var model: String
    var systemPrompt: String
    var settings: GenerationSettings
    var isFavorite: Bool
    var isArchived: Bool
    var draft: String

    var config: ChatConfig {
        get { ChatConfig(model: model, systemPrompt: systemPrompt, settings: settings) }
        set {
            model = newValue.model
            systemPrompt = newValue.systemPrompt
            settings = newValue.settings
        }
    }

    static func new(title: String, config: ChatConfig) -> Chat {
        let now = Date()
        return Chat(id: UUID().uuidString,
                    title: title,
                    titleIsCustom: false,
                    createdAt: now,
                    updatedAt: now,
                    model: config.model,
                    systemPrompt: config.systemPrompt,
                    settings: config.settings,
                    isFavorite: false,
                    isArchived: false,
                    draft: "")
    }
}

enum ChatFilter: String, CaseIterable, Identifiable {
    case all
    case favorites
    case archived

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return L("Все", "All")
        case .favorites: return L("Избранное", "Favorites")
        case .archived: return L("Архив", "Archive")
        }
    }
}

enum ChatSort: String, CaseIterable, Identifiable {
    case updated
    case created
    case title

    var id: String { rawValue }

    var title: String {
        switch self {
        case .updated: return L("По последнему сообщению", "By last message")
        case .created: return L("По дате создания", "By creation date")
        case .title: return L("По названию", "By title")
        }
    }
}
