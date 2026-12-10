import Foundation

/// Модель из ответа GET /openai/v1/models.
struct GroqModel: Codable, Identifiable, Hashable {
    let id: String
    let ownedBy: String?
    let created: Int?
    let active: Bool?
    let contextWindow: Int?
    let maxCompletionTokens: Int?

    enum CodingKeys: String, CodingKey {
        case id
        case created
        case active
        case ownedBy = "owned_by"
        case contextWindow = "context_window"
        case maxCompletionTokens = "max_completion_tokens"
    }

    init(id: String, ownedBy: String?, created: Int?, active: Bool?, contextWindow: Int?, maxCompletionTokens: Int?) {
        self.id = id
        self.ownedBy = ownedBy
        self.created = created
        self.active = active
        self.contextWindow = contextWindow
        self.maxCompletionTokens = maxCompletionTokens
    }

    /// Терпимое декодирование: незнакомые или изменённые поля API не ломают весь список.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        ownedBy = try? c.decodeIfPresent(String.self, forKey: .ownedBy)
        created = try? c.decodeIfPresent(Int.self, forKey: .created)
        active = try? c.decodeIfPresent(Bool.self, forKey: .active)
        contextWindow = try? c.decodeIfPresent(Int.self, forKey: .contextWindow)
        maxCompletionTokens = try? c.decodeIfPresent(Int.self, forKey: .maxCompletionTokens)
    }
}

enum ModelKind {
    case chat
    case speechToText
    case textToSpeech
    case moderation
}

extension GroqModel {
    private var lowerId: String { id.lowercased() }

    /// Тип модели определяется по идентификатору: API не возвращает список возможностей.
    var kind: ModelKind {
        let l = lowerId
        if l.contains("whisper") || l.contains("distil-whisper") { return .speechToText }
        if l.contains("tts") || l.contains("orpheus") || l.contains("playai") { return .textToSpeech }
        if l.contains("guard") || l.contains("safeguard") { return .moderation }
        return .chat
    }

    var isActive: Bool { active ?? true }

    var isChatCapable: Bool { kind == .chat && isActive }

    /// Предположительная поддержка изображений (семейства с vision-возможностями в Groq).
    var supportsVision: Bool {
        let l = lowerId
        guard kind == .chat else { return false }
        return l.contains("llama-4") || l.contains("vision") || l.contains("scout") || l.contains("maverick")
    }

    var isReasoning: Bool {
        let l = lowerId
        return l.contains("gpt-oss") || l.contains("qwen3") || l.contains("qwq") || l.contains("deepseek-r1") || l.contains("reason")
    }

    var hasBuiltInTools: Bool { lowerId.contains("compound") }

    var displayName: String { GroqModel.displayName(for: id) }

    var unavailableReason: String? {
        if !isActive { return L("Модель отключена в Groq API", "Model is inactive in Groq API") }
        switch kind {
        case .chat: return nil
        case .speechToText: return L("Модель распознавания речи — не для чата", "Speech-to-text model — not for chat")
        case .textToSpeech: return L("Модель синтеза речи — не для чата", "Text-to-speech model — not for chat")
        case .moderation: return L("Модель модерации — не для чата", "Moderation model — not for chat")
        }
    }

    private static let specialWords: [String: String] = [
        "gpt": "GPT", "oss": "OSS", "llama": "Llama", "qwen": "Qwen", "qwen3": "Qwen3", "qwq": "QwQ",
        "it": "IT", "tts": "TTS", "ai": "AI", "kimi": "Kimi", "deepseek": "DeepSeek", "r1": "R1",
        "groq": "Groq", "gemma": "Gemma", "gemma2": "Gemma2", "mixtral": "Mixtral", "mistral": "Mistral",
        "instruct": "Instruct", "versatile": "Versatile", "instant": "Instant", "whisper": "Whisper",
        "en": "EN", "ar": "AR", "allam": "ALLaM", "distil": "Distil", "compound": "Compound"
    ]

    /// Человекочитаемое имя из идентификатора API: "meta-llama/llama-4-scout-17b-16e-instruct" → "Llama 4 Scout 17B 16e Instruct".
    static func displayName(for id: String) -> String {
        guard !id.isEmpty else { return L("Модель не выбрана", "No model selected") }
        let base = id.split(separator: "/").last.map(String.init) ?? id
        let words = base.split(whereSeparator: { $0 == "-" || $0 == "_" }).map { part -> String in
            let s = String(part)
            let lower = s.lowercased()
            if let special = specialWords[lower] { return special }
            if lower.range(of: #"^\d+(\.\d+)?[bm]$"#, options: .regularExpression) != nil { return s.uppercased() }
            if lower.range(of: #"^\d+x\d+[bm]$"#, options: .regularExpression) != nil { return s.uppercased() }
            return s.prefix(1).uppercased() + s.dropFirst()
        }
        return words.joined(separator: " ")
    }
}

/// Описание и назначение модели. Формируется локально по семейству модели,
/// т.к. официальный эндпоинт моделей не возвращает описаний.
struct ModelInfo {
    let description: String
    let purpose: String
}

enum ModelCatalog {
    static func info(for model: GroqModel) -> ModelInfo {
        let l = model.id.lowercased()
        switch model.kind {
        case .speechToText:
            return ModelInfo(description: L("Модель распознавания речи (Whisper).", "Speech recognition model (Whisper)."),
                             purpose: L("Транскрибация аудио через отдельный эндпоинт. Не используется для текстового чата.", "Audio transcription via a separate endpoint. Not used for text chat."))
        case .textToSpeech:
            return ModelInfo(description: L("Модель синтеза речи.", "Text-to-speech model."),
                             purpose: L("Озвучивание текста через отдельный эндпоинт. Не используется для чата.", "Speech synthesis via a separate endpoint. Not used for chat."))
        case .moderation:
            return ModelInfo(description: L("Модель-классификатор безопасности контента.", "Content safety classifier model."),
                             purpose: L("Проверка запросов и ответов на нарушения. Не предназначена для диалога.", "Checks prompts and responses for policy violations. Not meant for conversation."))
        case .chat:
            break
        }
        if l.contains("compound") {
            return ModelInfo(description: L("Агентная система Groq со встроенными инструментами (веб-поиск, выполнение кода).", "Groq agentic system with built-in tools (web search, code execution)."),
                             purpose: L("Ответы с актуальной информацией из интернета и вычислениями.", "Answers with fresh web information and computations."))
        }
        if l.contains("gpt-oss") {
            return ModelInfo(description: L("Открытая модель OpenAI с режимом рассуждений.", "OpenAI open-weight model with reasoning."),
                             purpose: L("Сложные рассуждения, программирование, анализ.", "Complex reasoning, coding, analysis."))
        }
        if l.contains("llama-4") {
            return ModelInfo(description: L("Мультимодальная модель Meta Llama 4 (Mixture-of-Experts).", "Meta Llama 4 multimodal model (Mixture-of-Experts)."),
                             purpose: L("Чат, анализ изображений, длинные тексты.", "Chat, image understanding, long texts."))
        }
        if l.contains("llama") && (l.contains("instant") || l.contains("8b")) {
            return ModelInfo(description: L("Компактная и очень быстрая модель Meta Llama.", "Compact, very fast Meta Llama model."),
                             purpose: L("Быстрые ответы и простые задачи.", "Quick answers and simple tasks."))
        }
        if l.contains("llama") {
            return ModelInfo(description: L("Крупная универсальная модель Meta Llama.", "Large general-purpose Meta Llama model."),
                             purpose: L("Универсальный ассистент: тексты, код, анализ.", "General assistant: writing, code, analysis."))
        }
        if l.contains("qwen") || l.contains("qwq") {
            return ModelInfo(description: L("Модель семейства Qwen (Alibaba).", "Qwen family model (Alibaba)."),
                             purpose: L("Рассуждения, код, многоязычные задачи.", "Reasoning, code, multilingual tasks."))
        }
        if l.contains("gemma") {
            return ModelInfo(description: L("Открытая модель Google Gemma.", "Google Gemma open model."),
                             purpose: L("Лёгкие универсальные задачи.", "Lightweight general tasks."))
        }
        if l.contains("deepseek") {
            return ModelInfo(description: L("Модель DeepSeek с рассуждениями.", "DeepSeek reasoning model."),
                             purpose: L("Математика, логика, программирование.", "Math, logic, programming."))
        }
        if l.contains("kimi") || l.contains("moonshot") {
            return ModelInfo(description: L("Модель Kimi (Moonshot AI) с большим контекстом.", "Kimi model (Moonshot AI) with a large context."),
                             purpose: L("Агентные задачи, код, работа с длинными документами.", "Agentic tasks, code, long documents."))
        }
        if l.contains("mistral") || l.contains("mixtral") {
            return ModelInfo(description: L("Модель Mistral AI.", "Mistral AI model."),
                             purpose: L("Универсальный текстовый чат.", "General text chat."))
        }
        if l.contains("allam") {
            return ModelInfo(description: L("Модель ALLaM (арабский и английский).", "ALLaM model (Arabic and English)."),
                             purpose: L("Задачи на арабском языке.", "Arabic-language tasks."))
        }
        return ModelInfo(description: L("Языковая модель, доступная через Groq API.", "Language model available via Groq API."),
                         purpose: L("Текстовый чат.", "Text chat."))
    }
}
