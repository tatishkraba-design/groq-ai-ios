import Combine
import SwiftUI
import UIKit

struct ChatBanner: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let isError: Bool
}

/// Логика экрана чата: постраничная загрузка, отправка, стриминг, остановка, повтор, редактирование.
@MainActor
final class ChatViewModel: ObservableObject {
    struct ScrollRequest: Equatable {
        var token = 0
        var animated = false
        var force = false
    }

    @Published private(set) var chat: Chat?
    @Published private(set) var messages: [Message] = []
    @Published private(set) var hasMoreAbove = false
    @Published private(set) var isGenerating = false
    @Published private(set) var isReasoning = false
    @Published private(set) var isProcessingAttachment = false
    @Published private(set) var recentChats: [Chat] = []
    @Published private(set) var pendingConfig: ChatConfig
    @Published private(set) var scrollRequest = ScrollRequest()
    @Published var input = "" {
        didSet { if input != oldValue { scheduleDraftSave() } }
    }
    @Published var pendingAttachments: [Attachment] = []
    @Published var banner: ChatBanner?

    let app: AppEnvironment
    private var settings: SettingsStore { app.settings }
    private var models: ModelStore { app.models }
    private var repository: ChatRepository { app.repository }

    private var generationTask: Task<Void, Never>?
    private var draftTask: Task<Void, Never>?
    private var backgroundTaskId: UIBackgroundTaskIdentifier = .invalid
    private var suppressDraftSave = false
    private var isLoadingOlder = false
    private var stopRequested = false
    private var cancellables = Set<AnyCancellable>()

    private let pageSize = 40
    private let maxLoadedMessages = 240

    init(app: AppEnvironment) {
        self.app = app
        self.pendingConfig = app.settings.defaultConfig

        app.$dataVersion
            .dropFirst()
            .sink { [weak self] _ in self?.handleExternalDataChange() }
            .store(in: &cancellables)
        app.models.$models
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.ensureValidDefaultModel() }
            .store(in: &cancellables)

        reloadRecentChats()
        if let lastId = app.lastOpenedChatId {
            open(chatId: lastId)
        }
    }

    // MARK: - Конфигурация

    var currentConfig: ChatConfig { chat?.config ?? pendingConfig }

    var currentModel: GroqModel? { models.model(withId: currentConfig.model) }

    /// Подставляет доступную модель, если сохранённая модель по умолчанию исчезла из API.
    func ensureValidDefaultModel() {
        guard !models.models.isEmpty else { return }
        if models.availability(of: settings.defaultModel) != true, let preferred = models.preferredDefaultModel() {
            settings.defaultModel = preferred
        }
        if chat == nil, models.availability(of: pendingConfig.model) != true {
            pendingConfig.model = settings.defaultModel
        }
    }

    func updateConfig(_ config: ChatConfig) {
        if var current = chat {
            current.config = config
            do {
                try repository.updateChat(current)
                chat = current
            } catch {
                showError(error)
            }
        } else {
            pendingConfig = config
        }
    }

    func selectModel(_ id: String) {
        var config = currentConfig
        config.model = id
        updateConfig(config)
    }

    // MARK: - Открытие чатов

    func newChat() {
        stopGeneration()
        saveDraftNow()
        discardPendingAttachments()
        chat = nil
        app.lastOpenedChatId = nil
        messages = []
        hasMoreAbove = false
        pendingConfig = settings.defaultConfig
        if models.availability(of: pendingConfig.model) == false, let preferred = models.preferredDefaultModel() {
            pendingConfig.model = preferred
        }
        setInputSilently("")
        banner = nil
    }

    func open(chatId: String) {
        guard chatId != chat?.id else { return }
        stopGeneration()
        saveDraftNow()
        discardPendingAttachments()
        do {
            guard let loaded = try repository.chat(id: chatId) else {
                showError(L("Чат не найден.", "Chat not found."))
                return
            }
            chat = loaded
            app.lastOpenedChatId = loaded.id
            try loadLatestPage()
            setInputSilently(settings.saveDrafts ? loaded.draft : "")
            banner = nil
            requestScroll(animated: false, force: true)
        } catch {
            showError(error)
        }
    }

    private func loadLatestPage() throws {
        guard let current = chat else {
            messages = []
            return
        }
        let page = try repository.fetchMessages(chatId: current.id, beforeSeq: nil, limit: pageSize + 1)
        hasMoreAbove = page.count > pageSize
        messages = Array(page.suffix(pageSize))
    }

    /// Подгрузка более старых сообщений при прокрутке вверх.
    func loadOlder() {
        guard hasMoreAbove, !isLoadingOlder, let current = chat, let first = messages.first else { return }
        isLoadingOlder = true
        defer { isLoadingOlder = false }
        do {
            let page = try repository.fetchMessages(chatId: current.id, beforeSeq: first.seq, limit: pageSize + 1)
            hasMoreAbove = page.count > pageSize
            messages.insert(contentsOf: page.suffix(pageSize), at: 0)
        } catch {
            showError(error)
        }
    }

    /// Ограничивает число сообщений в памяти: старые выгружаются и подгружаются снова при прокрутке.
    private func trimLoadedMessages() {
        guard messages.count > maxLoadedMessages else { return }
        messages.removeFirst(messages.count - pageSize * 2)
        hasMoreAbove = true
    }

    // MARK: - Отправка

    var canSend: Bool {
        !isGenerating && !isProcessingAttachment && (!input.trimmed.isEmpty || !pendingAttachments.isEmpty)
    }

    func send() {
        let text = input.trimmed
        guard canSend else { return }
        guard app.keychain.hasAPIKey else {
            showError(GroqError.missingAPIKey)
            return
        }
        let config = currentConfig
        guard !config.model.isEmpty else {
            showError(L("Выберите модель, чтобы начать диалог.", "Choose a model to start chatting."))
            return
        }
        if models.availability(of: config.model) == false {
            showError(GroqError.modelUnavailable(nil))
            return
        }
        if pendingAttachments.contains(where: { $0.kind == .image }) && currentModel?.supportsVision != true {
            showError(L("Выбранная модель не поддерживает изображения. Удалите изображение или выберите vision-модель.",
                        "The selected model doesn't support images. Remove the image or choose a vision model."))
            return
        }

        do {
            var current: Chat
            if let existing = chat {
                current = existing
            } else {
                let title = settings.autoTitles
                    ? TitleGenerator.title(from: text, attachments: pendingAttachments)
                    : L("Новый чат", "New chat")
                current = Chat.new(title: title, config: config)
                try repository.insertChat(current)
                app.lastOpenedChatId = current.id
            }

            var message = Message.user(chatId: current.id, text: text, attachments: pendingAttachments)
            message.seq = try repository.insertMessage(message)
            messages.append(message)

            pendingAttachments = []
            setInputSilently("")
            current.updatedAt = message.createdAt
            current.draft = ""
            try repository.updateChat(current)
            chat = current

            trimLoadedMessages()
            requestScroll(animated: true, force: true)
            startGeneration()
            reloadRecentChats()
        } catch {
            showError(error)
        }
    }

    // MARK: - Генерация

    private func startGeneration() {
        guard let current = chat else { return }
        guard let apiKey = app.keychain.readAPIKey() else {
            showError(GroqError.missingAPIKey)
            return
        }
        let config = current.config
        let model = models.model(withId: config.model)

        // Передаём только допустимые значения: max_completion_tokens ограничивается лимитом модели.
        var maxTokens = max(64, config.settings.maxTokens)
        if let modelLimit = model?.maxCompletionTokens, modelLimit > 0 { maxTokens = min(maxTokens, modelLimit) }
        if let window = model?.contextWindow, window > 0 { maxTokens = min(maxTokens, max(256, window / 2)) }

        let history: [Message]
        do {
            history = try repository.fetchMessages(chatId: current.id, beforeSeq: nil, limit: ContextBuilder.maxMessages + 20)
        } catch {
            showError(error)
            return
        }
        let apiMessages = ContextBuilder.build(config: config, history: history, model: model, maxCompletionTokens: maxTokens)

        var placeholder = Message.assistantPlaceholder(chatId: current.id, model: config.model)
        do {
            placeholder.seq = try repository.insertMessage(placeholder)
        } catch {
            showError(error)
            return
        }
        messages.append(placeholder)

        let body = ChatCompletionRequest(model: config.model,
                                         messages: apiMessages,
                                         temperature: min(2, max(0, config.settings.temperature)),
                                         topP: config.settings.topP < 0.999 ? max(0.01, config.settings.topP) : nil,
                                         maxCompletionTokens: maxTokens,
                                         stream: config.settings.stream)

        isGenerating = true
        isReasoning = false
        stopRequested = false
        beginBackgroundTask()
        requestScroll(animated: true, force: true)

        let messageId = placeholder.id
        let chatId = current.id
        generationTask = Task { [weak self] in
            await self?.runGeneration(body: body, apiKey: apiKey, messageId: messageId, chatId: chatId)
        }
    }

    private func runGeneration(body: ChatCompletionRequest, apiKey: String, messageId: String, chatId: String) async {
        let client = app.client
        var buffer = ""
        var lastUIUpdate = Date.distantPast
        var lastSave = Date()
        var finalStatus: MessageStatus = .complete
        var errorText: String?
        var failure: GroqError?

        do {
            if body.stream {
                for try await event in client.stream(apiKey: apiKey, body: body) {
                    switch event {
                    case .reasoning:
                        if !isReasoning { isReasoning = true }
                    case .content(let delta):
                        buffer += delta
                        if isReasoning { isReasoning = false }
                        let now = Date()
                        // Обновление интерфейса не чаще ~20 раз в секунду.
                        if now.timeIntervalSince(lastUIUpdate) > 0.05 {
                            updateLocalMessage(id: messageId) { $0.content = buffer }
                            requestScroll(animated: false, force: false)
                            lastUIUpdate = now
                        }
                        // Периодическое сохранение частичного ответа на случай обрыва.
                        if now.timeIntervalSince(lastSave) > 1.5 {
                            try? repository.updateMessage(id: messageId, content: buffer, status: .streaming, error: nil)
                            lastSave = now
                        }
                    }
                }
            } else {
                buffer = try await client.complete(apiKey: apiKey, body: body)
            }
            if Task.isCancelled || stopRequested { throw CancellationError() }
            if buffer.trimmed.isEmpty { throw GroqError.emptyResponse }
        } catch {
            let groqError = GroqError.wrap(error)
            if groqError == .cancelled || stopRequested {
                finalStatus = .cancelled
            } else {
                finalStatus = .failed
                errorText = groqError.errorDescription
                failure = groqError
            }
        }

        updateLocalMessage(id: messageId) { message in
            message.content = buffer
            message.status = finalStatus
            message.errorText = errorText
        }
        do {
            try repository.updateMessage(id: messageId, content: buffer, status: finalStatus, error: errorText)
            let now = Date()
            try repository.touchChat(id: chatId, date: now)
            if chat?.id == chatId { chat?.updatedAt = now }
        } catch {
            showError(error)
        }

        isGenerating = false
        isReasoning = false
        generationTask = nil
        endBackgroundTask()
        requestScroll(animated: true, force: false)
        reloadRecentChats()

        if failure?.isModelUnavailable == true {
            Task { await models.refresh() }
        }
    }

    func stopGeneration() {
        guard isGenerating else { return }
        stopRequested = true
        generationTask?.cancel()
    }

    private func updateLocalMessage(id: String, _ change: (inout Message) -> Void) {
        guard let index = messages.lastIndex(where: { $0.id == id }) else { return }
        change(&messages[index])
    }

    // MARK: - Действия с сообщениями

    func copy(_ message: Message) {
        UIPasteboard.general.string = message.displayText
        showInfo(L("Скопировано", "Copied"))
    }

    /// Повторная генерация: ответ и всё после него удаляются, запрос отправляется заново.
    func regenerate(_ message: Message) {
        guard !isGenerating, let current = chat, message.role == .assistant else { return }
        do {
            try repository.deleteMessages(chatId: current.id, fromSeq: message.seq)
            messages.removeAll { $0.seq >= message.seq }
            startGeneration()
        } catch {
            showError(error)
        }
    }

    /// Редактирование своего сообщения: последующие сообщения удаляются, ответ генерируется заново.
    func edit(_ message: Message, newText: String) {
        let text = newText.trimmed
        guard !isGenerating, let current = chat, message.role == .user else { return }
        guard !text.isEmpty || !message.attachments.isEmpty else { return }
        do {
            try repository.updateMessageContent(id: message.id, content: text)
            try repository.deleteMessages(chatId: current.id, fromSeq: message.seq + 1)
            messages.removeAll { $0.seq > message.seq }
            updateLocalMessage(id: message.id) { $0.content = text }
            startGeneration()
        } catch {
            showError(error)
        }
    }

    func delete(_ message: Message) {
        guard !(isGenerating && message.id == messages.last?.id) else { return }
        do {
            try repository.deleteMessage(id: message.id)
            messages.removeAll { $0.id == message.id }
        } catch {
            showError(error)
        }
    }

    // MARK: - Операции с чатом

    func renameCurrentChat(_ title: String) {
        let trimmedTitle = title.trimmed
        guard var current = chat, !trimmedTitle.isEmpty else { return }
        current.title = String(trimmedTitle.prefix(120))
        current.titleIsCustom = true
        persist(current)
    }

    func toggleFavorite() {
        guard var current = chat else { return }
        current.isFavorite.toggle()
        persist(current)
    }

    func toggleArchive() {
        guard var current = chat else { return }
        current.isArchived.toggle()
        persist(current)
        showInfo(current.isArchived ? L("Чат перемещён в архив", "Chat archived") : L("Чат возвращён из архива", "Chat unarchived"))
    }

    func deleteCurrentChat() {
        guard let current = chat else { return }
        stopGeneration()
        do {
            try repository.deleteChat(id: current.id)
            chat = nil
            newChat()
            reloadRecentChats()
        } catch {
            showError(error)
        }
    }

    func exportCurrentChatMarkdown() -> URL? {
        guard let current = chat else { return nil }
        do {
            return try ExportService.exportMarkdown(chat: current, messages: repository.allMessages(chatId: current.id))
        } catch {
            showError(error)
            return nil
        }
    }

    private func persist(_ updated: Chat) {
        do {
            try repository.updateChat(updated)
            chat = updated
            reloadRecentChats()
        } catch {
            showError(error)
        }
    }

    func reloadRecentChats() {
        recentChats = (try? repository.fetchChats(filter: .all, search: "", sort: .updated, limit: 12, offset: 0)) ?? []
    }

    private func handleExternalDataChange() {
        if let current = chat {
            if let fresh = try? repository.chat(id: current.id) {
                chat = fresh
            } else {
                newChat()
            }
        }
        reloadRecentChats()
    }

    // MARK: - Вложения

    func attachDocument(from url: URL) {
        guard pendingAttachments.count < 10 else {
            showError(L("Слишком много вложений в одном сообщении.", "Too many attachments in one message."))
            return
        }
        isProcessingAttachment = true
        Task {
            do {
                let document = try await Task.detached(priority: .userInitiated) {
                    try DocumentTextExtractor.extract(from: url)
                }.value
                pendingAttachments.append(Attachment(kind: .document,
                                                     fileName: document.fileName,
                                                     text: document.text,
                                                     localPath: nil,
                                                     truncated: document.truncated,
                                                     byteSize: document.text.utf8.count))
                if document.truncated {
                    showInfo(L("Файл большой: в сообщение включены первые \(DocumentTextExtractor.maxCharacters) символов.",
                               "Large file: the first \(DocumentTextExtractor.maxCharacters) characters were included."))
                }
            } catch {
                showError(error)
            }
            isProcessingAttachment = false
        }
    }

    func attachImage(data: Data) {
        guard pendingAttachments.filter({ $0.kind == .image }).count < ContextBuilder.maxImagesPerRequest else {
            showError(L("Можно прикрепить не более \(ContextBuilder.maxImagesPerRequest) изображений.",
                        "You can attach up to \(ContextBuilder.maxImagesPerRequest) images."))
            return
        }
        isProcessingAttachment = true
        Task {
            do {
                let processed = try await Task.detached(priority: .userInitiated) {
                    try ImageAttachmentProcessor.process(data: data)
                }.value
                pendingAttachments.append(Attachment(kind: .image,
                                                     fileName: L("Изображение", "Image") + ".jpg",
                                                     text: nil,
                                                     localPath: processed.fileName,
                                                     truncated: false,
                                                     byteSize: processed.bytes))
            } catch {
                showError(error)
            }
            isProcessingAttachment = false
        }
    }

    func removePendingAttachment(_ attachment: Attachment) {
        pendingAttachments.removeAll { $0.id == attachment.id }
        if attachment.kind == .image, let path = attachment.localPath {
            AttachmentStore.delete(fileNames: [path])
        }
    }

    private func discardPendingAttachments() {
        AttachmentStore.delete(fileNames: pendingAttachments.filter { $0.kind == .image }.compactMap(\.localPath))
        pendingAttachments = []
    }

    // MARK: - Черновики

    private func setInputSilently(_ text: String) {
        suppressDraftSave = true
        input = text
        suppressDraftSave = false
    }

    private func scheduleDraftSave() {
        guard !suppressDraftSave, settings.saveDrafts, chat != nil else { return }
        draftTask?.cancel()
        draftTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled else { return }
            self?.saveDraftNow()
        }
    }

    func saveDraftNow() {
        draftTask?.cancel()
        guard settings.saveDrafts, let current = chat, current.draft != input else { return }
        if (try? repository.updateDraft(chatId: current.id, draft: input)) != nil {
            chat?.draft = input
        }
    }

    // MARK: - Служебное

    func requestScroll(animated: Bool, force: Bool) {
        scrollRequest = ScrollRequest(token: scrollRequest.token &+ 1, animated: animated, force: force)
    }

    func showError(_ error: Error) {
        let text = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        banner = ChatBanner(text: text, isError: true)
    }

    func showError(_ text: String) {
        banner = ChatBanner(text: text, isError: true)
    }

    func showInfo(_ text: String) {
        banner = ChatBanner(text: text, isError: false)
    }

    /// Позволяет завершить генерацию, если пользователь ненадолго свернул приложение.
    private func beginBackgroundTask() {
        endBackgroundTask()
        backgroundTaskId = UIApplication.shared.beginBackgroundTask(withName: "groq.generation") { [weak self] in
            self?.endBackgroundTask()
        }
    }

    private func endBackgroundTask() {
        guard backgroundTaskId != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTaskId)
        backgroundTaskId = .invalid
    }
}
