import SwiftUI

enum AppRoute: Equatable {
    case welcome
    case apiSetup
    case main
}

/// Корневой контейнер зависимостей и навигации приложения.
@MainActor
final class AppEnvironment: ObservableObject {
    let settings: SettingsStore
    let keychain: KeychainService
    let client: GroqClient
    let models: ModelStore
    private(set) var repository: ChatRepository

    @Published var route: AppRoute = .welcome
    @Published var databaseError: String?
    /// Увеличивается при массовых изменениях данных (импорт, удаление), чтобы экраны перечитали БД.
    @Published private(set) var dataVersion = 0

    /// Последний открытый чат (только в памяти) — нужен, чтобы восстановить его после смены языка.
    var lastOpenedChatId: String?

    init() {
        let settings = SettingsStore()
        let keychain = KeychainService()
        let client = GroqClient()

        // Записи Keychain переживают удаление приложения. При чистой установке удаляем старый ключ.
        if !settings.installMarker {
            keychain.deleteAPIKey()
            settings.installMarker = true
        }

        self.settings = settings
        self.keychain = keychain
        self.client = client
        self.models = ModelStore(client: client, keyProvider: { keychain.readAPIKey() })

        var openError: String?
        self.repository = AppEnvironment.openRepository(error: &openError)
        self.databaseError = openError
        self.route = AppEnvironment.computeRoute(hasKey: keychain.hasAPIKey,
                                                 onboarded: settings.hasCompletedOnboarding)
    }

    static func computeRoute(hasKey: Bool, onboarded: Bool) -> AppRoute {
        if hasKey { return .main }
        return onboarded ? .apiSetup : .welcome
    }

    private static func openRepository(error: inout String?) -> ChatRepository {
        do {
            let url = try SQLiteDatabase.defaultURL()
            let repo = try ChatRepository(database: SQLiteDatabase(fileURL: url))
            try? repo.recoverInterruptedMessages()
            return repo
        } catch let openFailure {
            error = (openFailure as? LocalizedError)?.errorDescription ?? openFailure.localizedDescription
            // Резервный вариант: база в памяти, чтобы приложение оставалось работоспособным.
            // Пользователю предлагается сбросить повреждённую базу.
            // swiftlint:disable:next force_try
            return try! ChatRepository(database: SQLiteDatabase(fileURL: nil))
        }
    }

    // MARK: - Навигация

    func startSetup() {
        route = .apiSetup
    }

    func backToWelcome() {
        route = .welcome
    }

    func apiKeySaved() {
        settings.hasCompletedOnboarding = true
        route = .main
        Task { await models.refresh() }
    }

    func deleteAPIKey() {
        keychain.deleteAPIKey()
        models.clear()
        route = .apiSetup
    }

    // MARK: - Данные

    func notifyDataChanged() {
        dataVersion += 1
    }

    func resetDatabase() {
        guard let url = try? SQLiteDatabase.defaultURL() else { return }
        SQLiteDatabase.deleteFiles(at: url)
        AttachmentStore.deleteAll()
        var openError: String?
        repository = AppEnvironment.openRepository(error: &openError)
        databaseError = openError
        notifyDataChanged()
    }

    /// Полное локальное удаление: история, вложения, кэш, настройки и API-ключ.
    func wipeAllData() {
        try? repository.deleteAllChats()
        try? repository.vacuum()
        AttachmentStore.deleteAll()
        StorageService.clearTemporaryFiles()
        keychain.deleteAPIKey()
        models.clear()
        settings.resetAll()
        settings.installMarker = true
        lastOpenedChatId = nil
        notifyDataChanged()
        route = .welcome
    }
}
