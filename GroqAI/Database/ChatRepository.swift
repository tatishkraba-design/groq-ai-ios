import Foundation

/// Доступ к чатам и сообщениям в локальной SQLite-базе.
final class ChatRepository {
    let db: SQLiteDatabase
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    private static let chatColumns = "id, title, title_custom, created_at, updated_at, model, system_prompt, settings, is_favorite, is_archived, draft"
    private static let messageColumns = "rowid, id, chat_id, role, content, created_at, status, error, model, attachments"

    init(database: SQLiteDatabase) throws {
        db = database
        try migrate()
    }

    var databaseSize: Int64 { db.fileSize }

    // MARK: - Схема

    private func migrate() throws {
        let version = try db.scalarInt("PRAGMA user_version;") ?? 0
        if version < 1 {
            try db.transaction {
                try db.execute("""
                CREATE TABLE IF NOT EXISTS chats (
                    id TEXT PRIMARY KEY NOT NULL,
                    title TEXT NOT NULL,
                    title_custom INTEGER NOT NULL DEFAULT 0,
                    created_at REAL NOT NULL,
                    updated_at REAL NOT NULL,
                    model TEXT NOT NULL,
                    system_prompt TEXT NOT NULL DEFAULT '',
                    settings TEXT NOT NULL DEFAULT '{}',
                    is_favorite INTEGER NOT NULL DEFAULT 0,
                    is_archived INTEGER NOT NULL DEFAULT 0,
                    draft TEXT NOT NULL DEFAULT ''
                );
                """)
                try db.execute("""
                CREATE TABLE IF NOT EXISTS messages (
                    seq INTEGER PRIMARY KEY AUTOINCREMENT,
                    id TEXT NOT NULL UNIQUE,
                    chat_id TEXT NOT NULL REFERENCES chats(id) ON DELETE CASCADE,
                    role TEXT NOT NULL,
                    content TEXT NOT NULL,
                    created_at REAL NOT NULL,
                    status TEXT NOT NULL,
                    error TEXT,
                    model TEXT,
                    attachments TEXT
                );
                """)
                try db.execute("CREATE INDEX IF NOT EXISTS idx_messages_chat ON messages(chat_id, seq);")
                try db.execute("CREATE INDEX IF NOT EXISTS idx_chats_updated ON chats(updated_at);")
                try db.execute("PRAGMA user_version = 1;")
            }
        }
    }

    // MARK: - Маппинг

    private func mapChat(_ row: SQLRow) -> Chat {
        let settingsData = Data(row.string(7).utf8)
        let settings = (try? decoder.decode(GenerationSettings.self, from: settingsData)) ?? .standard
        return Chat(id: row.string(0),
                    title: row.string(1),
                    titleIsCustom: row.bool(2),
                    createdAt: row.date(3),
                    updatedAt: row.date(4),
                    model: row.string(5),
                    systemPrompt: row.string(6),
                    settings: settings,
                    isFavorite: row.bool(8),
                    isArchived: row.bool(9),
                    draft: row.string(10))
    }

    private func mapMessage(_ row: SQLRow) -> Message {
        var attachments: [Attachment] = []
        if let json = row.optionalString(9), !json.isEmpty {
            attachments = (try? decoder.decode([Attachment].self, from: Data(json.utf8))) ?? []
        }
        return Message(id: row.string(1),
                       chatId: row.string(2),
                       seq: row.int64(0),
                       role: MessageRole(rawValue: row.string(3)) ?? .assistant,
                       content: row.string(4),
                       createdAt: row.date(5),
                       status: MessageStatus(rawValue: row.string(6)) ?? .complete,
                       errorText: row.optionalString(7),
                       modelId: row.optionalString(8),
                       attachments: attachments)
    }

    private func chatParams(_ chat: Chat) -> [SQLValue] {
        let settingsJSON = (try? encoder.encode(chat.settings)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return [.text(chat.id), .text(chat.title), .bool(chat.titleIsCustom), .date(chat.createdAt), .date(chat.updatedAt),
                .text(chat.model), .text(chat.systemPrompt), .text(settingsJSON), .bool(chat.isFavorite),
                .bool(chat.isArchived), .text(chat.draft)]
    }

    private func attachmentsJSON(_ attachments: [Attachment]) -> SQLValue {
        guard !attachments.isEmpty,
              let data = try? encoder.encode(attachments),
              let json = String(data: data, encoding: .utf8) else { return .null }
        return .text(json)
    }

    // MARK: - Чаты

    func insertChat(_ chat: Chat) throws {
        try db.execute("INSERT INTO chats (\(Self.chatColumns)) VALUES (?,?,?,?,?,?,?,?,?,?,?)", chatParams(chat))
    }

    func updateChat(_ chat: Chat) throws {
        var params = chatParams(chat)
        let id = params.removeFirst()
        params.append(id)
        try db.execute("""
        UPDATE chats SET title = ?, title_custom = ?, created_at = ?, updated_at = ?, model = ?, system_prompt = ?,
        settings = ?, is_favorite = ?, is_archived = ?, draft = ? WHERE id = ?
        """, params)
    }

    func updateDraft(chatId: String, draft: String) throws {
        try db.execute("UPDATE chats SET draft = ? WHERE id = ?", [.text(draft), .text(chatId)])
    }

    func touchChat(id: String, date: Date) throws {
        try db.execute("UPDATE chats SET updated_at = ? WHERE id = ?", [.date(date), .text(id)])
    }

    func chat(id: String) throws -> Chat? {
        try db.query("SELECT \(Self.chatColumns) FROM chats WHERE id = ?", [.text(id)], map: mapChat).first
    }

    func fetchChats(filter: ChatFilter, search: String, sort: ChatSort, limit: Int, offset: Int) throws -> [Chat] {
        var conditions: [String] = []
        var params: [SQLValue] = []
        let query = search.trimmed
        switch filter {
        case .all:
            if query.isEmpty { conditions.append("is_archived = 0") }
        case .favorites:
            conditions.append("is_favorite = 1")
        case .archived:
            conditions.append("is_archived = 1")
        }
        if !query.isEmpty {
            conditions.append("(contains_ci(title, ?) OR EXISTS (SELECT 1 FROM messages m WHERE m.chat_id = chats.id AND contains_ci(m.content, ?)))")
            params.append(.text(query))
            params.append(.text(query))
        }
        let whereClause = conditions.isEmpty ? "" : "WHERE " + conditions.joined(separator: " AND ")
        let order: String
        switch sort {
        case .updated: order = "updated_at DESC"
        case .created: order = "created_at DESC"
        case .title: order = "title COLLATE NOCASE ASC"
        }
        params.append(.int(Int64(limit)))
        params.append(.int(Int64(offset)))
        return try db.query("SELECT \(Self.chatColumns) FROM chats \(whereClause) ORDER BY \(order) LIMIT ? OFFSET ?",
                            params, map: mapChat)
    }

    func allChatIds() throws -> [String] {
        try db.query("SELECT id FROM chats ORDER BY created_at ASC") { $0.string(0) }
    }

    func deleteChat(id: String) throws {
        let images = try imageFileNames(where: "chat_id = ?", [.text(id)])
        try db.transaction {
            try db.execute("DELETE FROM messages WHERE chat_id = ?", [.text(id)])
            try db.execute("DELETE FROM chats WHERE id = ?", [.text(id)])
        }
        AttachmentStore.delete(fileNames: images)
    }

    func deleteAllChats() throws {
        try db.transaction {
            try db.execute("DELETE FROM messages")
            try db.execute("DELETE FROM chats")
        }
        AttachmentStore.deleteAll()
    }

    // MARK: - Сообщения

    @discardableResult
    func insertMessage(_ message: Message) throws -> Int64 {
        try db.insert("""
        INSERT INTO messages (id, chat_id, role, content, created_at, status, error, model, attachments)
        VALUES (?,?,?,?,?,?,?,?,?)
        """, [.text(message.id), .text(message.chatId), .text(message.role.rawValue), .text(message.content),
              .date(message.createdAt), .text(message.status.rawValue), .optionalText(message.errorText),
              .optionalText(message.modelId), attachmentsJSON(message.attachments)])
    }

    func updateMessage(id: String, content: String, status: MessageStatus, error: String?) throws {
        try db.execute("UPDATE messages SET content = ?, status = ?, error = ? WHERE id = ?",
                       [.text(content), .text(status.rawValue), .optionalText(error), .text(id)])
    }

    func updateMessageContent(id: String, content: String) throws {
        try db.execute("UPDATE messages SET content = ? WHERE id = ?", [.text(content), .text(id)])
    }

    func deleteMessage(id: String) throws {
        let images = try imageFileNames(where: "id = ?", [.text(id)])
        try db.execute("DELETE FROM messages WHERE id = ?", [.text(id)])
        AttachmentStore.delete(fileNames: images)
    }

    /// Удаляет сообщения чата начиная с указанного порядкового номера (включительно).
    func deleteMessages(chatId: String, fromSeq seq: Int64) throws {
        let images = try imageFileNames(where: "chat_id = ? AND rowid >= ?", [.text(chatId), .int(seq)])
        try db.execute("DELETE FROM messages WHERE chat_id = ? AND rowid >= ?", [.text(chatId), .int(seq)])
        AttachmentStore.delete(fileNames: images)
    }

    /// Последние `limit` сообщений до `beforeSeq` в хронологическом порядке (постраничная загрузка).
    func fetchMessages(chatId: String, beforeSeq: Int64?, limit: Int) throws -> [Message] {
        var sql = "SELECT \(Self.messageColumns) FROM messages WHERE chat_id = ?"
        var params: [SQLValue] = [.text(chatId)]
        if let beforeSeq {
            sql += " AND rowid < ?"
            params.append(.int(beforeSeq))
        }
        sql += " ORDER BY rowid DESC LIMIT ?"
        params.append(.int(Int64(limit)))
        return try db.query(sql, params, map: mapMessage).reversed()
    }

    func allMessages(chatId: String) throws -> [Message] {
        try db.query("SELECT \(Self.messageColumns) FROM messages WHERE chat_id = ? ORDER BY rowid ASC",
                     [.text(chatId)], map: mapMessage)
    }

    private func messageExists(id: String) throws -> Bool {
        (try db.scalarInt("SELECT COUNT(*) FROM messages WHERE id = ?", [.text(id)]) ?? 0) > 0
    }

    /// Сообщения, оставшиеся в статусе «генерация» после аварийного завершения, помечаются как прерванные.
    func recoverInterruptedMessages() throws {
        try db.execute("UPDATE messages SET status = 'cancelled' WHERE status = 'streaming'")
    }

    // MARK: - Статистика и обслуживание

    func counts() throws -> (chats: Int, messages: Int) {
        let chats = try db.scalarInt("SELECT COUNT(*) FROM chats") ?? 0
        let messages = try db.scalarInt("SELECT COUNT(*) FROM messages") ?? 0
        return (Int(chats), Int(messages))
    }

    func vacuum() throws {
        try db.exec("PRAGMA wal_checkpoint(TRUNCATE);")
        try db.exec("VACUUM;")
    }

    func referencedImageFileNames() throws -> Set<String> {
        Set(try imageFileNames(where: "1 = 1", []))
    }

    private func imageFileNames(where condition: String, _ params: [SQLValue]) throws -> [String] {
        let rows = try db.query("SELECT attachments FROM messages WHERE \(condition) AND attachments LIKE '%\"image\"%'", params) {
            $0.optionalString(0)
        }
        var names: [String] = []
        for json in rows.compactMap({ $0 }) {
            if let attachments = try? decoder.decode([Attachment].self, from: Data(json.utf8)) {
                names.append(contentsOf: attachments.filter { $0.kind == .image }.compactMap(\.localPath))
            }
        }
        return names
    }

    // MARK: - Импорт

    func importChats(_ items: [ExportedChat]) throws -> (chats: Int, messages: Int) {
        var chatCount = 0
        var messageCount = 0
        try db.transaction {
            for item in items {
                var importedChat = item.chat
                let chatExists = try self.chat(id: importedChat.id) != nil
                if chatExists { importedChat.id = UUID().uuidString }
                try insertChat(importedChat)
                for original in item.messages {
                    var message = original
                    message.chatId = importedChat.id
                    if chatExists {
                        message.id = UUID().uuidString
                    } else if try messageExists(id: message.id) {
                        message.id = UUID().uuidString
                    }
                    if message.status == .streaming { message.status = .cancelled }
                    message.attachments = message.attachments.map { attachment in
                        var copy = attachment
                        copy.localPath = nil
                        return copy
                    }
                    try insertMessage(message)
                    messageCount += 1
                }
                chatCount += 1
            }
        }
        return (chatCount, messageCount)
    }
}
