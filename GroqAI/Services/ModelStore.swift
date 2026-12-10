import Foundation

/// Список моделей, получаемый из Groq API, с ограниченным файловым кэшем.
@MainActor
final class ModelStore: ObservableObject {
    @Published private(set) var models: [GroqModel] = []
    @Published private(set) var isLoading = false
    @Published private(set) var lastError: GroqError?
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var isFromCache = false

    private let client: GroqClient
    private let keyProvider: () -> String?
    private let cacheLifetime: TimeInterval = 6 * 60 * 60

    private struct CachePayload: Codable {
        let updatedAt: Date
        let models: [GroqModel]
    }

    init(client: GroqClient, keyProvider: @escaping () -> String?) {
        self.client = client
        self.keyProvider = keyProvider
        loadCache()
    }

    static var cacheURL: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return caches.appendingPathComponent("groq-models-cache.json")
    }

    // MARK: - Выборки

    var chatModels: [GroqModel] {
        models.filter(\.isChatCapable).sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    var unavailableModels: [GroqModel] {
        models.filter { !$0.isChatCapable }.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    func model(withId id: String) -> GroqModel? {
        models.first { $0.id == id }
    }

    /// `nil` — список ещё неизвестен; `false` — модель отсутствует в API или не подходит для чата.
    func availability(of id: String) -> Bool? {
        guard !models.isEmpty else { return nil }
        guard let model = model(withId: id) else { return false }
        return model.isChatCapable
    }

    /// Предпочтительная модель по умолчанию — только из реально доступных в API.
    func preferredDefaultModel() -> String? {
        let preferred = ["llama-3.3-70b-versatile", "openai/gpt-oss-120b", "openai/gpt-oss-20b", "llama-3.1-8b-instant"]
        for id in preferred where model(withId: id)?.isChatCapable == true {
            return id
        }
        return chatModels.first?.id
    }

    // MARK: - Загрузка

    func refreshIfNeeded() async {
        if let lastUpdated, !models.isEmpty, Date().timeIntervalSince(lastUpdated) < cacheLifetime {
            return
        }
        await refresh()
    }

    func refresh() async {
        guard !isLoading else { return }
        guard let key = keyProvider() else {
            lastError = .missingAPIKey
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            let fetched = try await client.listModels(apiKey: key)
            models = fetched
            lastUpdated = Date()
            isFromCache = false
            lastError = nil
            saveCache()
        } catch {
            lastError = GroqError.wrap(error)
        }
    }

    func clear() {
        models = []
        lastUpdated = nil
        lastError = nil
        isFromCache = false
        try? FileManager.default.removeItem(at: ModelStore.cacheURL)
    }

    // MARK: - Кэш

    private func loadCache() {
        guard let data = try? Data(contentsOf: ModelStore.cacheURL),
              let payload = try? JSONDecoder().decode(CachePayload.self, from: data) else { return }
        models = payload.models
        lastUpdated = payload.updatedAt
        isFromCache = true
    }

    private func saveCache() {
        guard let lastUpdated else { return }
        let payload = CachePayload(updatedAt: lastUpdated, models: models)
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: ModelStore.cacheURL, options: .atomic)
        }
    }
}
