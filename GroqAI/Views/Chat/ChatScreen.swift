import SwiftUI

/// Экран переписки: верхняя панель, лента сообщений, панель ввода.
struct ChatScreen: View {
    @ObservedObject var vm: ChatViewModel
    let onMenu: () -> Void
    let onSheet: (MainSheet) -> Void

    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var models: ModelStore

    @State private var isAtBottom = true
    @State private var followBottom = true
    @State private var allowLoadOlder = false
    @State private var editingMessage: Message?
    @State private var selectingMessage: Message?
    @State private var showRename = false
    @State private var renameText = ""
    @State private var confirmDeleteChat = false
    @State private var shareItem: ShareItem?

    private let bottomAnchor = "chat-bottom-anchor"

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.5)
            messagesArea
        }
        .background(Theme.background.ignoresSafeArea())
        .sheet(item: $editingMessage) { message in
            EditMessageSheet(original: message.content) { newText in
                vm.edit(message, newText: newText)
            }
        }
        .sheet(item: $selectingMessage) { message in
            SelectTextSheet(text: message.displayText)
        }
        .sheet(item: $shareItem) { item in
            ActivityView(items: [item.url])
        }
        .alert(L("Переименовать чат", "Rename chat"), isPresented: $showRename) {
            TextField(L("Название", "Title"), text: $renameText)
            Button(L("Сохранить", "Save")) { vm.renameCurrentChat(renameText) }
            Button(L("Отмена", "Cancel"), role: .cancel) {}
        }
        .confirmationDialog(L("Удалить этот чат?", "Delete this chat?"), isPresented: $confirmDeleteChat, titleVisibility: .visible) {
            Button(L("Удалить", "Delete"), role: .destructive) { vm.deleteCurrentChat() }
        } message: {
            Text(L("Чат и все его сообщения будут удалены с устройства без возможности восстановления.",
                   "The chat and all its messages will be permanently deleted from this device."))
        }
    }

    // MARK: - Верхняя панель

    private var modelName: String {
        let id = vm.currentConfig.model
        return models.model(withId: id)?.displayName ?? GroqModel.displayName(for: id)
    }

    private var header: some View {
        HStack(spacing: 6) {
            IconButton(systemName: "line.3.horizontal", label: L("Меню", "Menu"), action: onMenu)

            Button {
                onSheet(.modelPicker)
            } label: {
                HStack(spacing: 10) {
                    LogoView(size: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("GROQ AI")
                            .font(.headline)
                            .foregroundColor(Theme.textPrimary)
                        HStack(spacing: 3) {
                            Text(modelName)
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.caption2.weight(.bold))
                        }
                        .font(.caption)
                        .foregroundColor(Theme.textSecondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("Выбор модели. Текущая: ", "Choose model. Current: ") + modelName)

            Spacer(minLength: 4)

            IconButton(systemName: "square.and.pencil", label: L("Новый чат", "New chat")) {
                vm.newChat()
            }

            chatMenu
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Theme.background)
    }

    private var chatMenu: some View {
        Menu {
            Button {
                onSheet(.chatSettings)
            } label: {
                Label(L("Параметры чата", "Chat parameters"), systemImage: "slider.horizontal.3")
            }
            if let chat = vm.chat {
                Button {
                    renameText = chat.title
                    showRename = true
                } label: {
                    Label(L("Переименовать", "Rename"), systemImage: "pencil")
                }
                Button {
                    vm.toggleFavorite()
                } label: {
                    Label(chat.isFavorite ? L("Убрать из избранного", "Remove from favorites") : L("В избранное", "Add to favorites"),
                          systemImage: chat.isFavorite ? "star.slash" : "star")
                }
                Button {
                    vm.toggleArchive()
                } label: {
                    Label(chat.isArchived ? L("Вернуть из архива", "Unarchive") : L("В архив", "Archive"),
                          systemImage: "archivebox")
                }
                Button {
                    if let url = vm.exportCurrentChatMarkdown() { shareItem = ShareItem(url: url) }
                } label: {
                    Label(L("Экспорт в Markdown", "Export as Markdown"), systemImage: "square.and.arrow.up")
                }
                Divider()
                Button(role: .destructive) {
                    if settings.confirmDeletion { confirmDeleteChat = true } else { vm.deleteCurrentChat() }
                } label: {
                    Label(L("Удалить чат", "Delete chat"), systemImage: "trash")
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 19, weight: .medium))
                .foregroundColor(Theme.textPrimary)
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(L("Действия с чатом", "Chat actions"))
    }

    // MARK: - Лента сообщений

    private var messagesArea: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    if vm.hasMoreAbove {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .onAppear {
                                guard allowLoadOlder, let anchorId = vm.messages.first?.id else { return }
                                vm.loadOlder()
                                DispatchQueue.main.async { proxy.scrollTo(anchorId, anchor: .top) }
                            }
                    }

                    if vm.messages.isEmpty {
                        EmptyChatView(modelName: modelName) { prompt in
                            vm.input = prompt
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                    }

                    ForEach(vm.messages) { message in
                        MessageRow(message: message,
                                   renderMarkdown: settings.renderMarkdown,
                                   canRegenerate: canRegenerate(message),
                                   isReasoning: vm.isReasoning && message.status == .streaming,
                                   actions: actions)
                            .equatable()
                            .id(message.id)
                    }

                    Color.clear
                        .frame(height: 1)
                        .id(bottomAnchor)
                        .onAppear {
                            isAtBottom = true
                            followBottom = true
                        }
                        .onDisappear { isAtBottom = false }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 8)
                .frame(maxWidth: 820)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .simultaneousGesture(
                DragGesture(minimumDistance: 10).onChanged { value in
                    // Пользователь прокручивает вверх — не перехватываем прокрутку во время генерации.
                    if value.translation.height > 12 { followBottom = false }
                }
            )
            .overlay(alignment: .top) { bannerOverlay }
            .overlay(alignment: .bottomTrailing) {
                if !isAtBottom && !vm.messages.isEmpty {
                    Button {
                        followBottom = true
                        withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(bottomAnchor, anchor: .bottom) }
                    } label: {
                        Image(systemName: "arrow.down")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(Theme.textPrimary)
                            .frame(width: 38, height: 38)
                            .background(Theme.secondaryBackground, in: Circle())
                            .overlay(Circle().stroke(Theme.separator, lineWidth: 1))
                            .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
                    }
                    .padding(16)
                    .transition(.opacity)
                    .accessibilityLabel(L("Прокрутить вниз", "Scroll to bottom"))
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    modelWarning
                    ComposerView(vm: vm)
                }
            }
            .onChange(of: vm.scrollRequest) { request in
                guard request.force || (settings.autoScroll && followBottom) else { return }
                if request.force { followBottom = true }
                if request.animated {
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(bottomAnchor, anchor: .bottom) }
                } else {
                    proxy.scrollTo(bottomAnchor, anchor: .bottom)
                }
            }
            .onChange(of: vm.chat?.id) { _ in
                allowLoadOlder = false
                enableOlderLoadingSoon()
            }
            .onAppear {
                proxy.scrollTo(bottomAnchor, anchor: .bottom)
                enableOlderLoadingSoon()
            }
        }
    }

    @ViewBuilder
    private var bannerOverlay: some View {
        if let banner = vm.banner {
            BannerView(banner: banner) { vm.banner = nil }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .task(id: banner.id) {
                    guard !banner.isError else { return }
                    try? await Task.sleep(nanoseconds: 2_500_000_000)
                    if vm.banner?.id == banner.id {
                        withAnimation { vm.banner = nil }
                    }
                }
        }
    }

    @ViewBuilder
    private var modelWarning: some View {
        if models.availability(of: vm.currentConfig.model) == false {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundColor(Theme.warning)
                Text(vm.currentConfig.model.isEmpty
                     ? L("Модель не выбрана.", "No model selected.")
                     : L("Модель «\(vm.currentConfig.model)» недоступна в Groq API.", "Model “\(vm.currentConfig.model)” is unavailable in Groq API."))
                    .font(.footnote)
                    .foregroundColor(Theme.textPrimary)
                    .lineLimit(2)
                Spacer(minLength: 4)
                Button(L("Выбрать", "Choose")) { onSheet(.modelPicker) }
                    .font(.footnote.weight(.semibold))
            }
            .padding(12)
            .background(Theme.warning.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.horizontal, 12)
            .padding(.top, 6)
        }
    }

    // MARK: - Действия

    private func canRegenerate(_ message: Message) -> Bool {
        message.role == .assistant && message.id == vm.messages.last?.id && !vm.isGenerating
    }

    private var actions: MessageActions {
        MessageActions(copy: { vm.copy($0) },
                       select: { selectingMessage = $0 },
                       edit: { message in
                           guard !vm.isGenerating else { return }
                           editingMessage = message
                       },
                       regenerate: { vm.regenerate($0) },
                       delete: { vm.delete($0) })
    }

    private func enableOlderLoadingSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { allowLoadOlder = true }
    }
}

/// Пустое состояние нового чата с готовыми подсказками.
struct EmptyChatView: View {
    let modelName: String
    let onSuggestion: (String) -> Void

    private struct Suggestion: Identifiable {
        let id = UUID()
        let icon: String
        let title: String
        let prompt: String
    }

    private var suggestions: [Suggestion] {
        [
            Suggestion(icon: "lightbulb", title: L("Объясни простыми словами", "Explain simply"),
                       prompt: L("Объясни простыми словами, как работают большие языковые модели.", "Explain in simple words how large language models work.")),
            Suggestion(icon: "chevron.left.forwardslash.chevron.right", title: L("Помоги с кодом", "Help with code"),
                       prompt: L("Напиши на Swift функцию, которая проверяет, является ли строка палиндромом, и объясни её.", "Write a Swift function that checks whether a string is a palindrome and explain it.")),
            Suggestion(icon: "text.badge.checkmark", title: L("Улучши текст", "Improve a text"),
                       prompt: L("Улучши стиль и исправь ошибки в тексте:\n\n", "Improve the style and fix mistakes in this text:\n\n")),
            Suggestion(icon: "list.bullet.rectangle", title: L("Составь план", "Make a plan"),
                       prompt: L("Составь подробный план изучения английского языка на 3 месяца в виде таблицы.", "Make a detailed 3-month plan for learning Spanish as a table."))
        ]
    }

    var body: some View {
        VStack(spacing: 16) {
            LogoView(size: 64)
                .shadow(color: Theme.accent.opacity(0.3), radius: 18, y: 6)
            Text(L("Чем могу помочь?", "How can I help?"))
                .font(.title2.weight(.bold))
                .foregroundColor(Theme.textPrimary)
            Text(modelName)
                .font(.footnote)
                .foregroundColor(Theme.textSecondary)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(suggestions) { suggestion in
                    Button {
                        onSuggestion(suggestion.prompt)
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            Image(systemName: suggestion.icon)
                                .foregroundColor(Theme.accent)
                            Text(suggestion.title)
                                .font(.subheadline.weight(.medium))
                                .foregroundColor(Theme.textPrimary)
                                .multilineTextAlignment(.leading)
                        }
                        .frame(maxWidth: .infinity, minHeight: 64, alignment: .topLeading)
                        .padding(12)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 8)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: 520)
    }
}

/// Редактирование собственного сообщения с повторной генерацией ответа.
struct EditMessageSheet: View {
    @State private var text: String
    let onSubmit: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    init(original: String, onSubmit: @escaping (String) -> Void) {
        _text = State(initialValue: original)
        self.onSubmit = onSubmit
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                TextEditor(text: $text)
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                Text(L("Сообщения после этого будут удалены, а ответ — сгенерирован заново.",
                       "Messages after this one will be removed and the reply regenerated."))
                    .font(.footnote)
                    .foregroundColor(Theme.textSecondary)
            }
            .padding(16)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(L("Редактирование", "Edit message"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Отмена", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Отправить", "Send")) {
                        onSubmit(text)
                        dismiss()
                    }
                    .disabled(text.trimmed.isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
