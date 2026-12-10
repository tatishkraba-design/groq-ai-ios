import SwiftUI
import UniformTypeIdentifiers

/// История чатов: поиск, фильтры (все / избранное / архив), сортировка, экспорт и импорт.
struct HistoryView: View {
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var vm: HistoryViewModel
    let onOpen: (String) -> Void

    @State private var chatToDelete: Chat?
    @State private var chatToRename: Chat?
    @State private var renameText = ""
    @State private var confirmDeleteAll = false
    @State private var showImporter = false
    @State private var shareItem: ShareItem?

    init(app: AppEnvironment, initialFilter: ChatFilter, onOpen: @escaping (String) -> Void) {
        _vm = StateObject(wrappedValue: HistoryViewModel(app: app, filter: initialFilter))
        self.onOpen = onOpen
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker(L("Фильтр", "Filter"), selection: $vm.filter) {
                        ForEach(ChatFilter.allCases) { filter in
                            Text(filter.title).tag(filter)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                }

                if vm.chats.isEmpty {
                    emptyState
                        .listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(vm.chats) { chat in
                            Button {
                                onOpen(chat.id)
                                dismiss()
                            } label: {
                                ChatRowView(chat: chat)
                            }
                            .buttonStyle(.plain)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) { requestDelete(chat) } label: {
                                    Label(L("Удалить", "Delete"), systemImage: "trash")
                                }
                                Button { vm.toggleArchive(chat) } label: {
                                    Label(chat.isArchived ? L("Из архива", "Unarchive") : L("В архив", "Archive"), systemImage: "archivebox")
                                }
                                .tint(Theme.accentSecondary)
                            }
                            .swipeActions(edge: .leading) {
                                Button { vm.toggleFavorite(chat) } label: {
                                    Label(L("Избранное", "Favorite"), systemImage: chat.isFavorite ? "star.slash" : "star")
                                }
                                .tint(Theme.warning)
                            }
                            .contextMenu {
                                Button {
                                    renameText = chat.title
                                    chatToRename = chat
                                } label: { Label(L("Переименовать", "Rename"), systemImage: "pencil") }
                                Button { vm.toggleFavorite(chat) } label: {
                                    Label(chat.isFavorite ? L("Убрать из избранного", "Remove from favorites") : L("В избранное", "Add to favorites"),
                                          systemImage: "star")
                                }
                                Button { vm.toggleArchive(chat) } label: {
                                    Label(chat.isArchived ? L("Вернуть из архива", "Unarchive") : L("В архив", "Archive"), systemImage: "archivebox")
                                }
                                Button(role: .destructive) { requestDelete(chat) } label: {
                                    Label(L("Удалить", "Delete"), systemImage: "trash")
                                }
                            }
                            .onAppear {
                                if chat.id == vm.chats.last?.id { vm.loadMore() }
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .searchable(text: $vm.search,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: L("Поиск по названиям и сообщениям", "Search titles and messages"))
            .navigationTitle(L("История", "History"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Закрыть", "Close")) { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) { toolbarMenu }
            }
            .confirmationDialog(L("Удалить чат?", "Delete chat?"),
                                isPresented: Binding(get: { chatToDelete != nil }, set: { if !$0 { chatToDelete = nil } }),
                                titleVisibility: .visible) {
                Button(L("Удалить", "Delete"), role: .destructive) {
                    if let chat = chatToDelete { vm.delete(chat) }
                    chatToDelete = nil
                }
            } message: {
                Text(chatToDelete?.title ?? "")
            }
            .alert(L("Удалить всю историю?", "Delete all history?"), isPresented: $confirmDeleteAll) {
                Button(L("Удалить всё", "Delete all"), role: .destructive) { vm.deleteAll() }
                Button(L("Отмена", "Cancel"), role: .cancel) {}
            } message: {
                Text(L("Все чаты, сообщения и вложения будут безвозвратно удалены с этого устройства.",
                       "All chats, messages and attachments will be permanently deleted from this device."))
            }
            .alert(L("Переименовать чат", "Rename chat"),
                   isPresented: Binding(get: { chatToRename != nil }, set: { if !$0 { chatToRename = nil } })) {
                TextField(L("Название", "Title"), text: $renameText)
                Button(L("Сохранить", "Save")) {
                    if let chat = chatToRename { vm.rename(chat, to: renameText) }
                    chatToRename = nil
                }
                Button(L("Отмена", "Cancel"), role: .cancel) { chatToRename = nil }
            }
            .alert(L("Ошибка", "Error"),
                   isPresented: Binding(get: { vm.errorMessage != nil }, set: { if !$0 { vm.errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(vm.errorMessage ?? "")
            }
            .alert(L("Готово", "Done"),
                   isPresented: Binding(get: { vm.infoMessage != nil }, set: { if !$0 { vm.infoMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(vm.infoMessage ?? "")
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json], allowsMultipleSelection: false) { result in
                if case .success(let urls) = result, let url = urls.first {
                    vm.importFile(url)
                }
            }
            .sheet(item: $shareItem) { item in
                ActivityView(items: [item.url])
            }
        }
    }

    private var toolbarMenu: some View {
        Menu {
            Picker(L("Сортировка", "Sort"), selection: $vm.sort) {
                ForEach(ChatSort.allCases) { sort in
                    Text(sort.title).tag(sort)
                }
            }
            Divider()
            Button {
                if let url = vm.exportAll() { shareItem = ShareItem(url: url) }
            } label: {
                Label(L("Экспорт всей истории (JSON)", "Export all history (JSON)"), systemImage: "square.and.arrow.up")
            }
            Button {
                showImporter = true
            } label: {
                Label(L("Импорт из файла", "Import from file"), systemImage: "square.and.arrow.down")
            }
            Divider()
            Button(role: .destructive) {
                confirmDeleteAll = true
            } label: {
                Label(L("Удалить всю историю", "Delete all history"), systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: vm.search.isEmpty ? "bubble.left.and.bubble.right" : "magnifyingglass")
                .font(.system(size: 36))
                .foregroundColor(Theme.textSecondary)
            Text(vm.search.isEmpty ? L("Здесь пока пусто", "Nothing here yet") : L("Ничего не найдено", "Nothing found"))
                .font(.headline)
                .foregroundColor(Theme.textPrimary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    private func requestDelete(_ chat: Chat) {
        if settings.confirmDeletion {
            chatToDelete = chat
        } else {
            vm.delete(chat)
        }
    }
}

struct ChatRowView: View {
    let chat: Chat

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: chat.isFavorite ? "star.fill" : (chat.isArchived ? "archivebox" : "bubble.left"))
                .foregroundColor(chat.isFavorite ? Theme.warning : Theme.textSecondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(chat.title)
                    .font(.body.weight(.medium))
                    .foregroundColor(Theme.textPrimary)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(Fmt.relative(chat.updatedAt))
                    Text("·")
                    Text(GroqModel.displayName(for: chat.model)).lineLimit(1)
                }
                .font(.caption)
                .foregroundColor(Theme.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}
