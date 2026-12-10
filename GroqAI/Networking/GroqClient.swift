import Foundation

/// Клиент официального Groq API (OpenAI-совместимый REST).
/// Ключ передаётся только в заголовке Authorization, никогда — в URL или параметрах.
final class GroqClient {
    static let baseURL = URL(string: "https://api.groq.com/openai/v1/")!

    private let session: URLSession

    init() {
        // Эфемерная сессия: ответы и cookies не кэшируются на диск.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60        // простой между пакетами
        configuration.timeoutIntervalForResource = 15 * 60  // общий лимит на длинную генерацию
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        session = URLSession(configuration: configuration)
    }

    private func makeRequest(path: String, apiKey: String, method: String, timeout: TimeInterval) -> URLRequest {
        var request = URLRequest(url: GroqClient.baseURL.appendingPathComponent(path),
                                 cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    // MARK: - Модели

    /// GET /models — также используется как проверочный запрос для API-ключа.
    func listModels(apiKey: String) async throws -> [GroqModel] {
        let request = makeRequest(path: "models", apiKey: apiKey, method: "GET", timeout: 20)
        let data = try await send(request)
        do {
            return try JSONDecoder().decode(ModelsListResponse.self, from: data).data
        } catch {
            throw GroqError.invalidResponse
        }
    }

    // MARK: - Генерация без стриминга

    func complete(apiKey: String, body: ChatCompletionRequest) async throws -> String {
        var request = makeRequest(path: "chat/completions", apiKey: apiKey, method: "POST", timeout: 180)
        request.httpBody = try JSONEncoder().encode(body)
        let data = try await send(request)
        guard let response = try? JSONDecoder().decode(ChatCompletionResponse.self, from: data) else {
            throw GroqError.invalidResponse
        }
        return response.choices?.first?.message?.content ?? ""
    }

    private func send(_ request: URLRequest) async throws -> Data {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw GroqError.invalidResponse }
            guard (200..<300).contains(http.statusCode) else {
                throw GroqError.from(statusCode: http.statusCode, data: data, response: http)
            }
            return data
        } catch {
            throw GroqError.wrap(error)
        }
    }

    // MARK: - Потоковая генерация (SSE)

    /// Возвращает поток фрагментов ответа. Отмена задачи-потребителя отменяет сетевой запрос.
    func stream(apiKey: String, body: ChatCompletionRequest) -> AsyncThrowingStream<StreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var request = self.makeRequest(path: "chat/completions", apiKey: apiKey, method: "POST", timeout: 60)
                    request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    request.httpBody = try JSONEncoder().encode(body)

                    let (bytes, response) = try await self.session.bytes(for: request)
                    guard let http = response as? HTTPURLResponse else { throw GroqError.invalidResponse }
                    guard http.statusCode == 200 else {
                        var errorData = Data()
                        for try await byte in bytes {
                            errorData.append(byte)
                            if errorData.count > 65_536 { break }
                        }
                        throw GroqError.from(statusCode: http.statusCode, data: errorData, response: http)
                    }

                    let decoder = JSONDecoder()
                    var finished = false
                    for try await line in bytes.lines {
                        if Task.isCancelled { break }
                        guard line.hasPrefix("data:") else { continue }
                        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        if payload == "[DONE]" {
                            finished = true
                            break
                        }
                        guard let data = payload.data(using: .utf8),
                              let chunk = try? decoder.decode(StreamChunk.self, from: data) else { continue }
                        if let apiError = chunk.error ?? chunk.xGroq?.error {
                            throw GroqError.from(statusCode: 0, message: apiError.message, code: apiError.code,
                                                 type: apiError.type, retryAfter: nil)
                        }
                        guard let choice = chunk.choices?.first else { continue }
                        if let reasoning = choice.delta?.reasoning, !reasoning.isEmpty {
                            continuation.yield(.reasoning(reasoning))
                        }
                        if let content = choice.delta?.content, !content.isEmpty {
                            continuation.yield(.content(content))
                        }
                        if choice.finishReason != nil { finished = true }
                    }
                    if Task.isCancelled { throw CancellationError() }
                    if !finished { throw GroqError.streamInterrupted }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: GroqError.wrap(error))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
