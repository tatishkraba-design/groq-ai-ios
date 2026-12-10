import Foundation

enum MessageRole: String, Codable {
    case system
    case user
    case assistant
}

/// Статус генерации сообщения.
enum MessageStatus: String, Codable {
    case complete
    case streaming
    case cancelled
    case failed
}

enum AttachmentKind: String, Codable {
    case document
    case image
}

/// Вложение. Для документов хранится извлечённый текст, для изображений — имя локального файла.
struct Attachment: Identifiable, Hashable, Codable {
    var id: String = UUID().uuidString
    var kind: AttachmentKind
    var fileName: String
    var text: String?
    var localPath: String?
    var truncated: Bool = false
    var byteSize: Int = 0
}

struct Message: Identifiable, Hashable, Codable {
    var id: String
    var chatId: String
    /// Порядковый номер (rowid в SQLite). Используется для постраничной загрузки.
    var seq: Int64 = 0
    var role: MessageRole
    var content: String
    var createdAt: Date
    var status: MessageStatus
    var errorText: String?
    var modelId: String?
    var attachments: [Attachment] = []

    static func user(chatId: String, text: String, attachments: [Attachment]) -> Message {
        Message(id: UUID().uuidString,
                chatId: chatId,
                role: .user,
                content: text,
                createdAt: Date(),
                status: .complete,
                errorText: nil,
                modelId: nil,
                attachments: attachments)
    }

    static func assistantPlaceholder(chatId: String, model: String) -> Message {
        Message(id: UUID().uuidString,
                chatId: chatId,
                role: .assistant,
                content: "",
                createdAt: Date(),
                status: .streaming,
                errorText: nil,
                modelId: model,
                attachments: [])
    }

    /// Текст для копирования/выделения (без блока рассуждений).
    var displayText: String {
        role == .assistant ? ThinkingParser.strip(content) : content
    }

    var imageFileNames: [String] {
        attachments.filter { $0.kind == .image }.compactMap(\.localPath)
    }
}
