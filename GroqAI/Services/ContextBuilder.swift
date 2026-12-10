import Foundation

/// Формирует контекст запроса: системная инструкция + последние сообщения,
/// которые помещаются в контекстное окно выбранной модели.
/// Полная история остаётся в базе и доступна пользователю.
enum ContextBuilder {
    static let maxMessages = 100
    static let maxImagesPerRequest = 5
    private static let imageTokenEstimate = 1500

    /// Консервативная оценка числа токенов (без токенизатора — с запасом).
    static func estimateTokens(_ text: String) -> Int {
        text.utf8.count / 3 + 4
    }

    static func build(config: ChatConfig, history: [Message], model: GroqModel?, maxCompletionTokens: Int) -> [APIMessage] {
        let window = model?.contextWindow ?? 8192
        let budget = max(window - maxCompletionTokens - 300, min(2048, window / 2))
        let system = config.systemPrompt.trimmed
        var used = system.isEmpty ? 0 : estimateTokens(system)

        let usable = history.filter(isUsable)
        let latestUserId = usable.last(where: { $0.role == .user })?.id
        let vision = model?.supportsVision ?? false

        var picked: [APIMessage] = []
        for message in usable.reversed() {
            // Изображения передаются только в последнем сообщении пользователя и только vision-моделям.
            let includeImages = vision && message.id == latestUserId
            let text = textContent(of: message, describeImages: !includeImages)
            let imageNames = includeImages ? Array(message.imageFileNames.prefix(maxImagesPerRequest)) : []
            let cost = estimateTokens(text) + imageNames.count * imageTokenEstimate
            if !picked.isEmpty && used + cost > budget { break }
            used += cost

            if imageNames.isEmpty {
                picked.append(APIMessage(role: message.role.rawValue, content: .text(text)))
            } else {
                var parts: [APIContentPart] = []
                if !text.isEmpty { parts.append(.makeText(text)) }
                for name in imageNames {
                    if let data = try? Data(contentsOf: AttachmentStore.url(for: name)) {
                        parts.append(.makeImage(dataURL: "data:image/jpeg;base64," + data.base64EncodedString()))
                    }
                }
                picked.append(APIMessage(role: message.role.rawValue, content: parts.isEmpty ? .text(text) : .parts(parts)))
            }
            if picked.count >= maxMessages { break }
        }
        picked.reverse()
        if !system.isEmpty {
            picked.insert(APIMessage(role: "system", content: .text(system)), at: 0)
        }
        return picked
    }

    private static func isUsable(_ message: Message) -> Bool {
        switch message.role {
        case .system:
            return false
        case .user:
            return !message.content.trimmed.isEmpty || !message.attachments.isEmpty
        case .assistant:
            if message.status == .streaming { return false }
            return !ThinkingParser.strip(message.content).trimmed.isEmpty
        }
    }

    /// Текст сообщения для модели, включая извлечённое содержимое прикреплённых документов.
    static func textContent(of message: Message, describeImages: Bool) -> String {
        var parts: [String] = []
        for attachment in message.attachments {
            switch attachment.kind {
            case .document:
                if let text = attachment.text {
                    parts.append("<file name=\"\(attachment.fileName)\">\n\(text)\n</file>")
                }
            case .image:
                if describeImages {
                    parts.append("[image attachment \"\(attachment.fileName)\" omitted]")
                }
            }
        }
        let body = message.role == .assistant ? ThinkingParser.strip(message.content) : message.content
        if !body.isEmpty { parts.append(body) }
        return parts.joined(separator: "\n\n")
    }
}

/// Локальная генерация названия чата по первому сообщению — без дополнительного API-запроса.
enum TitleGenerator {
    static let maxLength = 42

    static func title(from text: String, attachments: [Attachment]) -> String {
        var source = text.trimmed
        if source.isEmpty, let first = attachments.first {
            return first.kind == .document ? first.fileName : L("Изображение", "Image")
        }
        if let firstLine = source.split(whereSeparator: \.isNewline).first {
            source = String(firstLine)
        }
        let removable = CharacterSet(charactersIn: "#*`>_~[]")
        source = String(source.unicodeScalars.filter { !removable.contains($0) })
        source = source.split(whereSeparator: \.isWhitespace).joined(separator: " ").trimmed
        guard !source.isEmpty else { return L("Новый чат", "New chat") }
        if source.count > maxLength {
            let cut = String(source.prefix(maxLength))
            if let lastSpace = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: lastSpace) > 15 {
                source = String(cut[..<lastSpace]) + "…"
            } else {
                source = cut + "…"
            }
        }
        return source.prefix(1).uppercased() + source.dropFirst()
    }
}
