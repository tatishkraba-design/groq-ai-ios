import Foundation

// MARK: - Запрос

/// Тело запроса POST /openai/v1/chat/completions.
/// Необязательные параметры (nil) не попадают в JSON.
struct ChatCompletionRequest: Encodable {
    let model: String
    let messages: [APIMessage]
    let temperature: Double?
    let topP: Double?
    let maxCompletionTokens: Int?
    let stream: Bool

    enum CodingKeys: String, CodingKey {
        case model
        case messages
        case temperature
        case stream
        case topP = "top_p"
        case maxCompletionTokens = "max_completion_tokens"
    }
}

struct APIMessage: Encodable {
    let role: String
    let content: APIContent
}

/// Содержимое сообщения: строка или массив частей (текст + изображения).
enum APIContent: Encodable {
    case text(String)
    case parts([APIContentPart])

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .text(let value): try container.encode(value)
        case .parts(let parts): try container.encode(parts)
        }
    }
}

struct APIContentPart: Encodable {
    struct ImageURL: Encodable {
        let url: String
    }

    let type: String
    let text: String?
    let imageURL: ImageURL?

    enum CodingKeys: String, CodingKey {
        case type
        case text
        case imageURL = "image_url"
    }

    static func makeText(_ value: String) -> APIContentPart {
        APIContentPart(type: "text", text: value, imageURL: nil)
    }

    static func makeImage(dataURL: String) -> APIContentPart {
        APIContentPart(type: "image_url", text: nil, imageURL: ImageURL(url: dataURL))
    }
}

// MARK: - Ответы

struct ModelsListResponse: Decodable {
    let data: [GroqModel]
}

struct ChatCompletionResponse: Decodable {
    struct Choice: Decodable {
        struct ResponseMessage: Decodable {
            let content: String?
        }
        let message: ResponseMessage?
    }
    let choices: [Choice]?
}

/// Один SSE-фрагмент потоковой генерации.
struct StreamChunk: Decodable {
    struct Choice: Decodable {
        struct Delta: Decodable {
            let content: String?
            let reasoning: String?
        }
        let delta: Delta?
        let finishReason: String?

        enum CodingKeys: String, CodingKey {
            case delta
            case finishReason = "finish_reason"
        }
    }

    struct ErrorInfo: Decodable {
        let message: String?
        let type: String?
        let code: String?
    }

    struct GroqExtra: Decodable {
        let error: ErrorInfo?
    }

    let choices: [Choice]?
    let error: ErrorInfo?
    let xGroq: GroqExtra?

    enum CodingKeys: String, CodingKey {
        case choices
        case error
        case xGroq = "x_groq"
    }
}

enum StreamEvent {
    case content(String)
    case reasoning(String)
}
