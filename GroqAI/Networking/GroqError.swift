import Foundation

/// Понятные пользователю ошибки Groq API и сети. Сырые JSON-ответы никогда не показываются.
enum GroqError: LocalizedError, Equatable {
    case missingAPIKey
    case invalidAPIKey
    case forbidden(String?)
    case notFound(String?)
    case modelUnavailable(String?)
    case payloadTooLarge(String?)
    case contextTooLong
    case rateLimited(retryAfter: Int?, detail: String?)
    case badRequest(String?)
    case server(code: Int)
    case offline
    case timeout
    case emptyResponse
    case streamInterrupted
    case invalidResponse
    case cancelled
    case other(String)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return L("API-ключ Groq не найден. Подключите ключ в разделе «Управление API».",
                     "Groq API key not found. Add a key in “API management”.")
        case .invalidAPIKey:
            return L("API-ключ недействителен или был отозван (HTTP 401). Проверьте ключ в Groq Console.",
                     "The API key is invalid or revoked (HTTP 401). Check it in Groq Console.")
        case .forbidden(let detail):
            return L("Доступ запрещён (HTTP 403). У ключа может не быть доступа к этой модели, или доступ ограничен для вашего региона/сети.",
                     "Access denied (HTTP 403). The key may lack access to this model, or access is restricted for your region/network.") + suffix(detail)
        case .notFound(let detail):
            return L("Ресурс не найден (HTTP 404).", "Resource not found (HTTP 404).") + suffix(detail)
        case .modelUnavailable(let detail):
            return L("Выбранная модель недоступна или выведена из эксплуатации. Выберите другую модель.",
                     "The selected model is unavailable or decommissioned. Choose another model.") + suffix(detail)
        case .payloadTooLarge(let detail):
            return L("Запрос слишком большой (HTTP 413). Сократите сообщение или вложение либо уменьшите максимальную длину ответа.",
                     "Request too large (HTTP 413). Shorten the message or attachment, or lower the maximum response length.") + suffix(detail)
        case .contextTooLong:
            return L("Превышено контекстное окно модели. Сократите сообщение, уменьшите максимальную длину ответа или начните новый чат.",
                     "The model's context window was exceeded. Shorten the message, lower the maximum response length or start a new chat.")
        case .rateLimited(let retryAfter, _):
            let base = L("Превышен лимит запросов Groq (HTTP 429).", "Groq rate limit reached (HTTP 429).")
            if let retryAfter {
                return base + L(" Повторите через \(retryAfter) с.", " Retry in \(retryAfter) s.")
            }
            return base + L(" Подождите немного и повторите. Лимиты зависят от вашего тарифа Groq.",
                            " Wait a little and retry. Limits depend on your Groq plan.")
        case .badRequest(let detail):
            return L("Groq отклонил запрос (HTTP 400). Возможно, модель не поддерживает один из параметров.",
                     "Groq rejected the request (HTTP 400). The model may not support one of the parameters.") + suffix(detail)
        case .server(let code):
            return L("Сервис Groq временно недоступен (HTTP \(code)). Повторите попытку позже.",
                     "Groq service is temporarily unavailable (HTTP \(code)). Try again later.")
        case .offline:
            return L("Нет подключения к интернету. История чатов доступна офлайн, но для ответа ИИ нужна сеть.",
                     "No internet connection. Chat history is available offline, but AI replies need a network.")
        case .timeout:
            return L("Превышено время ожидания ответа. Проверьте соединение и повторите.",
                     "The request timed out. Check your connection and retry.")
        case .emptyResponse:
            return L("Модель вернула пустой ответ. Попробуйте повторить генерацию.",
                     "The model returned an empty response. Try regenerating.")
        case .streamInterrupted:
            return L("Соединение прервалось во время генерации. Полученная часть ответа сохранена.",
                     "The connection dropped during generation. The partial response was saved.")
        case .invalidResponse:
            return L("Получен некорректный ответ сервера.", "Received an invalid server response.")
        case .cancelled:
            return L("Генерация остановлена.", "Generation stopped.")
        case .other(let message):
            return message.isEmpty ? L("Неизвестная ошибка.", "Unknown error.") : message
        }
    }

    private func suffix(_ detail: String?) -> String {
        guard let detail, !detail.isEmpty else { return "" }
        return "\n" + L("Подробности: ", "Details: ") + detail
    }

    var isModelUnavailable: Bool {
        if case .modelUnavailable = self { return true }
        return false
    }

    // MARK: - Разбор ответов

    private struct ErrorEnvelope: Decodable {
        struct Inner: Decodable {
            let message: String?
            let type: String?
            let code: String?
        }
        let error: Inner?
    }

    static func from(statusCode: Int, data: Data, response: HTTPURLResponse?) -> GroqError {
        let inner = (try? JSONDecoder().decode(ErrorEnvelope.self, from: data))?.error
        return from(statusCode: statusCode,
                    message: inner?.message,
                    code: inner?.code,
                    type: inner?.type,
                    retryAfter: response?.value(forHTTPHeaderField: "retry-after"))
    }

    static func from(statusCode: Int, message: String?, code: String?, type: String?, retryAfter: String?) -> GroqError {
        let lowerMessage = (message ?? "").lowercased()
        let lowerCode = (code ?? "").lowercased()
        let lowerType = (type ?? "").lowercased()
        // Текст сообщения API (человекочитаемый), обрезанный; JSON не показывается.
        let detail = message.map { String($0.prefix(300)) }

        if lowerCode == "model_not_found" || lowerCode == "model_decommissioned"
            || lowerMessage.contains("decommissioned")
            || (lowerMessage.contains("model") && (lowerMessage.contains("does not exist") || lowerMessage.contains("not found"))) {
            return .modelUnavailable(detail)
        }
        if lowerCode == "context_length_exceeded" || lowerMessage.contains("context length")
            || lowerMessage.contains("context window") || lowerMessage.contains("reduce the length") {
            return .contextTooLong
        }
        let retrySeconds = retryAfter.flatMap { Double($0) }.map { Int($0.rounded(.up)) }.flatMap { $0 > 0 ? $0 : nil }

        switch statusCode {
        case 400, 422: return .badRequest(detail)
        case 401: return .invalidAPIKey
        case 403: return .forbidden(detail)
        case 404: return .notFound(detail)
        case 413: return .payloadTooLarge(detail)
        case 429: return .rateLimited(retryAfter: retrySeconds, detail: detail)
        case 500...599: return .server(code: statusCode)
        case 0:
            // Ошибка внутри SSE-потока: HTTP-статуса нет.
            if lowerType.contains("rate") || lowerCode.contains("rate") { return .rateLimited(retryAfter: nil, detail: detail) }
            return .other(detail ?? L("Ошибка во время генерации.", "Error during generation."))
        default:
            return .badRequest(detail)
        }
    }

    static func wrap(_ error: Error) -> GroqError {
        if let groqError = error as? GroqError { return groqError }
        if error is CancellationError { return .cancelled }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .cancelled:
                return .cancelled
            case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff,
                 .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                return .offline
            case .timedOut:
                return .timeout
            case .networkConnectionLost:
                return .streamInterrupted
            case .badServerResponse, .cannotParseResponse, .cannotDecodeContentData, .cannotDecodeRawData:
                return .invalidResponse
            default:
                return .other(L("Сетевая ошибка: ", "Network error: ") + urlError.localizedDescription)
            }
        }
        if error is DecodingError { return .invalidResponse }
        return .other(error.localizedDescription)
    }
}
