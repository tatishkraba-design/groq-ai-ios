import Combine
import Foundation

@MainActor
final class HistoryViewModel: ObservableObject {
    @Published var filter: ChatFilter { didSet { reload() } }
    @Published var sort: ChatSort = .updated { didSet { reload() } }
    @Published var search = ""
    @Published private(set) var chats: [Chat] = []
    @Published private(set) var canLoadMore = false
    @Published var errorMessage: String?
    @Published var infoMessage: String?

    private let app: AppEnvironment
    private let pageSize = 50
    private var cancellables = Set<AnyCancellable>()

    init(app: AppEnvironment, filter: ChatFilter) {
        self.app = app
        self.filter = filter
        $search
            .dropFirst()
            .removeDuplicates()
            .debounce(for: .milliseconds(250), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.reload() }
            .store(in: &cancellables)
        reload()
    }

    private var repository: ChatRepository { app.repository }

    func reload() {
        fetch(offset: 0, replace: true)
    }

    func loadMore() {
        guard canLoadMore else { return }
        fetch(offset: chats.count, replace: false)
    }

    private func fetch(offset: Int, replace: Bool) {
        do {
            let page = try repository.fetchChats(filter: filter, search: search, sort: sort, limit: pageSize, offset: offset)
            if replace { chats = page } else { chats += page }
            canLoadMore = page.count == pageSize
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func delete(_ chat: Chat) {
        do {
            try repository.deleteChat(id: chat.id)
            chats.removeAll { $0.id == chat.id }
            app.notifyDataChanged()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func toggleFavorite(_ chat: Chat) {
        var updated = chat
        updated.isFavorite.toggle()
        save(updated)
    }

    func toggleArchive(_ chat: Chat) {
        var updated = chat
        updated.isArchived.toggle()
        save(updated)
    }

    func rename(_ chat: Chat, to title: String) {
        let trimmedTitle = title.trimmed
        guard !trimmedTitle.isEmpty else { return }
        var updated = chat
        updated.title = String(trimmedTitle.prefix(120))
        updated.titleIsCustom = true
        save(updated)
    }

    private func save(_ chat: Chat) {
        do {
            try repository.updateChat(chat)
            reload()
            app.notifyDataChanged()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteAll() {
        do {
            try repository.deleteAllChats()
            try? repository.vacuum()
            chats = []
            canLoadMore = false
            app.notifyDataChanged()
            infoMessage = L("История удалена.", "History deleted.")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func exportAll() -> URL? {
        do {
            return try ExportService.exportAll(repository: repository)
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func importFile(_ url: URL) {
        do {
            let result = try ExportService.importFile(at: url, repository: repository)
            reload()
            app.notifyDataChanged()
            infoMessage = L("Импортировано чатов: \(result.chats), сообщений: \(result.messages).",
                            "Imported chats: \(result.chats), messages: \(result.messages).")
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}
