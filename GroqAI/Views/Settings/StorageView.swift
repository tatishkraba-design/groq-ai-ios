import SwiftUI

/// Управление хранилищем: размер базы, вложений и кэша, очистка временных файлов.
struct StorageView: View {
    @EnvironmentObject private var app: AppEnvironment
    @State private var stats: StorageStats?
    @State private var confirmClearHistory = false
    @State private var message: String?

    var body: some View {
        List {
            Section(L("Использование", "Usage")) {
                row(L("База данных истории", "History database"), stats.map { Fmt.bytes($0.database) })
                row(L("Изображения во вложениях", "Image attachments"), stats.map { Fmt.bytes($0.attachments) })
                row(L("Кэш и временные файлы", "Cache and temporary files"), stats.map { Fmt.bytes($0.cache) })
                row(L("Чатов", "Chats"), stats.map { "\($0.chats)" })
                row(L("Сообщений", "Messages"), stats.map { "\($0.messages)" })
            }

            Section {
                Button {
                    StorageService.clearTemporaryFiles()
                    message = L("Временные файлы удалены.", "Temporary files removed.")
                    refresh()
                } label: {
                    Label(L("Очистить временные файлы и кэш", "Clear temporary files and cache"), systemImage: "sparkles")
                }
                Button {
                    let referenced = (try? app.repository.referencedImageFileNames()) ?? []
                    let removed = StorageService.removeOrphanAttachments(referenced: referenced)
                    message = L("Удалено неиспользуемых файлов: \(removed).", "Unused files removed: \(removed).")
                    refresh()
                } label: {
                    Label(L("Удалить неиспользуемые вложения", "Remove unused attachments"), systemImage: "paperclip")
                }
                Button {
                    do {
                        try app.repository.vacuum()
                        message = L("База данных оптимизирована.", "Database optimized.")
                    } catch {
                        message = error.localizedDescription
                    }
                    refresh()
                } label: {
                    Label(L("Оптимизировать базу данных", "Optimize database"), systemImage: "wand.and.stars")
                }
            } footer: {
                Text(L("Очистка кэша не затрагивает историю чатов. Список моделей будет загружен заново при следующем открытии.",
                       "Clearing the cache doesn't affect chat history. The model list will be reloaded next time."))
            }

            Section {
                Button(role: .destructive) {
                    confirmClearHistory = true
                } label: {
                    Label(L("Удалить всю историю", "Delete all history"), systemImage: "trash")
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(L("Хранилище", "Storage"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { refresh() }
        .refreshable { refresh() }
        .alert(L("Удалить всю историю?", "Delete all history?"), isPresented: $confirmClearHistory) {
            Button(L("Удалить", "Delete"), role: .destructive) {
                do {
                    try app.repository.deleteAllChats()
                    try? app.repository.vacuum()
                    app.notifyDataChanged()
                    message = L("История удалена.", "History deleted.")
                } catch {
                    message = error.localizedDescription
                }
                refresh()
            }
            Button(L("Отмена", "Cancel"), role: .cancel) {}
        } message: {
            Text(L("Все чаты, сообщения и вложения будут безвозвратно удалены с устройства.",
                   "All chats, messages and attachments will be permanently deleted from the device."))
        }
        .alert(L("Хранилище", "Storage"),
               isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    private func row(_ title: String, _ value: String?) -> some View {
        HStack {
            Text(title)
            Spacer()
            if let value {
                Text(value).foregroundColor(Theme.textSecondary).monospacedDigit()
            } else {
                ProgressView()
            }
        }
    }

    private func refresh() {
        stats = StorageService.stats(repository: app.repository)
    }
}
