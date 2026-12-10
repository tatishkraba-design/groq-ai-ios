import Foundation

struct ExportedChat: Codable {
    var chat: Chat
    var messages: [Message]
}

private struct ExportBundle: Decodable {
    let format: String
    let version: Int
    let chats: [ExportedChat]
}

enum ExportError: LocalizedError {
    case invalidFormat
    case unreadable

    var errorDescription: String? {
        switch self {
        case .invalidFormat:
            return L("Файл не является экспортом GROQ AI.", "The file is not a GROQ AI export.")
        case .unreadable:
            return L("Не удалось прочитать файл импорта.", "Couldn't read the import file.")
        }
    }
}

/// Экспорт и импорт истории в JSON, экспорт отдельного чата в Markdown.
/// Изображения в экспорт не включаются (только их упоминание).
enum ExportService {
    static let format = "groq-ai-export"
    static let version = 1

    private static var exportDirectory: URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Exports", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static var timestamp: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd_HH-mm"
        return f.string(from: Date())
    }

    /// Потоковая запись: чаты по одному, без загрузки всей истории в память.
    static func exportAll(repository: ChatRepository) throws -> URL {
        let url = exportDirectory.appendingPathComponent("GROQ-AI-export-\(timestamp).json")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let exportedAt = ISO8601DateFormatter().string(from: Date())
        try handle.write(contentsOf: Data("{\"format\":\"\(format)\",\"version\":\(version),\"exportedAt\":\"\(exportedAt)\",\"chats\":[".utf8))

        var first = true
        for id in try repository.allChatIds() {
            try autoreleasepool {
                guard let chat = try repository.chat(id: id) else { return }
                let messages = try repository.allMessages(chatId: id).map { message -> Message in
                    var copy = message
                    copy.attachments = copy.attachments.map { attachment in
                        var a = attachment
                        a.localPath = nil
                        return a
                    }
                    return copy
                }
                let data = try encoder.encode(ExportedChat(chat: chat, messages: messages))
                if !first { try handle.write(contentsOf: Data(",".utf8)) }
                try handle.write(contentsOf: data)
                first = false
            }
        }
        try handle.write(contentsOf: Data("]}".utf8))
        return url
    }

    static func importFile(at url: URL, repository: ChatRepository) throws -> (chats: Int, messages: Int) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { throw ExportError.unreadable }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let bundle = try? decoder.decode(ExportBundle.self, from: data), bundle.format == format else {
            throw ExportError.invalidFormat
        }
        return try repository.importChats(bundle.chats)
    }

    static func exportMarkdown(chat: Chat, messages: [Message]) throws -> URL {
        var text = "# \(chat.title)\n\n"
        text += "_\(L("Модель", "Model")): \(chat.model) · \(Fmt.dateTime(chat.createdAt))_\n\n"
        if !chat.systemPrompt.trimmed.isEmpty {
            text += "> **System prompt:** \(chat.systemPrompt.replacingOccurrences(of: "\n", with: " "))\n\n"
        }
        for message in messages {
            let author = message.role == .user ? L("Вы", "You") : "GROQ AI"
            text += "---\n\n**\(author)** · \(Fmt.dateTime(message.createdAt))\n\n"
            for attachment in message.attachments {
                text += "📎 \(attachment.fileName)\n\n"
            }
            text += message.displayText + "\n\n"
        }
        let safeTitle = chat.title.components(separatedBy: CharacterSet(charactersIn: "/\\?%*|\"<>:")).joined(separator: "-")
        let url = exportDirectory.appendingPathComponent("\(safeTitle.prefix(60)).md")
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}
