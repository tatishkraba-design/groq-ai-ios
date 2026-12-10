import SwiftUI
import UIKit

@MainActor
final class APISetupViewModel: ObservableObject {
    enum Status: Equatable {
        case idle
        case checking
        case valid(models: Int)
        case invalid(String)
        case saved
    }

    @Published var key = "" {
        didSet { if key != oldValue && status != .checking { status = .idle } }
    }
    @Published private(set) var status: Status = .idle
    @Published private(set) var storedKeyHint: String?

    var trimmedKey: String { key.trimmed }

    var canSubmit: Bool { !trimmedKey.isEmpty && status != .checking }

    func loadStoredHint(keychain: KeychainService) {
        if let stored = keychain.readAPIKey() {
            storedKeyHint = "•••• " + String(stored.suffix(4))
        } else {
            storedKeyHint = nil
        }
    }

    func pasteFromClipboard() {
        if let text = UIPasteboard.general.string {
            key = text.trimmed
        }
    }

    /// Проверочный запрос GET /models с введённым ключом.
    @discardableResult
    func check(client: GroqClient) async -> Bool {
        let candidate = trimmedKey
        guard !candidate.isEmpty else {
            status = .invalid(L("Введите API-ключ.", "Enter an API key."))
            return false
        }
        guard !candidate.contains(where: { $0.isWhitespace }) else {
            status = .invalid(L("Ключ не должен содержать пробелов или переносов строк.", "The key must not contain spaces or line breaks."))
            return false
        }
        status = .checking
        do {
            let models = try await client.listModels(apiKey: candidate)
            status = .valid(models: models.count)
            return true
        } catch {
            let groqError = GroqError.wrap(error)
            if groqError == .invalidAPIKey {
                status = .invalid(L("Ключ недействителен. Убедитесь, что он скопирован полностью и не удалён в Groq Console.",
                                    "The key is invalid. Make sure it was copied completely and wasn't deleted in Groq Console."))
            } else {
                status = .invalid(groqError.errorDescription ?? "")
            }
            return false
        }
    }

    /// Проверка и сохранение ключа в Keychain.
    func save(app: AppEnvironment) async -> Bool {
        guard await check(client: app.client) else { return false }
        guard app.keychain.saveAPIKey(trimmedKey) else {
            status = .invalid(L("Не удалось сохранить ключ в Keychain.", "Couldn't save the key to Keychain."))
            return false
        }
        key = ""
        status = .saved
        loadStoredHint(keychain: app.keychain)
        return true
    }
}
