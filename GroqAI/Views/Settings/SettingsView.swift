import SwiftUI

/// Экран настроек: общие, общение, API, конфиденциальность.
struct SettingsView: View {
    @ObservedObject var chatVM: ChatViewModel
    @EnvironmentObject private var app: AppEnvironment
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var models: ModelStore
    @Environment(\.dismiss) private var dismiss

    enum ConnectionStatus: Equatable {
        case unknown
        case checking
        case ok(Int)
        case failed(String)
    }

    @State private var connection: ConnectionStatus = .unknown
    @State private var showDefaultModelPicker = false
    @State private var confirmClearHistory = false
    @State private var confirmWipe = false
    @State private var confirmDeleteKey = false
    @State private var shareItem: ShareItem?
    @State private var infoMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                generalSection
                chatSection
                apiSection
                privacySection
                Section {
                    NavigationLink {
                        StorageView()
                    } label: {
                        Label(L("Хранилище", "Storage"), systemImage: "internaldrive")
                    }
                    NavigationLink {
                        AboutView()
                    } label: {
                        Label(L("О приложении", "About"), systemImage: "info.circle")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(L("Настройки", "Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseButton()
            .sheet(isPresented: $showDefaultModelPicker) {
                ModelPickerView(mode: .defaultModel, selectedId: settings.defaultModel) { id in
                    settings.defaultModel = id
                }
                .environmentObject(models)
                .environmentObject(settings)
            }
            .sheet(item: $shareItem) { item in
                ActivityView(items: [item.url])
            }
            .alert(L("Удалить всю историю?", "Delete all history?"), isPresented: $confirmClearHistory) {
                Button(L("Удалить", "Delete"), role: .destructive) { clearHistory() }
                Button(L("Отмена", "Cancel"), role: .cancel) {}
            } message: {
                Text(L("Все чаты и вложения будут безвозвратно удалены с устройства. Настройки и API-ключ сохранятся.",
                       "All chats and attachments will be permanently deleted. Settings and the API key are kept."))
            }
            .alert(L("Удалить все локальные данные?", "Delete all local data?"), isPresented: $confirmWipe) {
                Button(L("Удалить всё", "Delete everything"), role: .destructive) { app.wipeAllData() }
                Button(L("Отмена", "Cancel"), role: .cancel) {}
            } message: {
                Text(L("Будут удалены история, вложения, кэш, настройки и API-ключ из Keychain. Приложение вернётся к первому запуску. Отменить действие нельзя.",
                       "History, attachments, cache, settings and the API key in Keychain will be deleted. The app returns to first launch. This can't be undone."))
            }
            .alert(L("Удалить API-ключ?", "Delete API key?"), isPresented: $confirmDeleteKey) {
                Button(L("Удалить", "Delete"), role: .destructive) { app.deleteAPIKey() }
                Button(L("Отмена", "Cancel"), role: .cancel) {}
            } message: {
                Text(L("История сохранится. Для новых ответов потребуется подключить ключ снова.",
                       "History is kept. You'll need to connect a key again for new replies."))
            }
            .alert(L("Готово", "Done"),
                   isPresented: Binding(get: { infoMessage != nil }, set: { if !$0 { infoMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(infoMessage ?? "")
            }
        }
    }

    // MARK: - Общие

    private var generalSection: some View {
        Section(L("Общие", "General")) {
            Picker(L("Язык", "Language"), selection: $settings.language) {
                ForEach(AppLanguage.allCases) { language in
                    Text(language.title).tag(language)
                }
            }
            Picker(L("Тема", "Theme"), selection: $settings.theme) {
                ForEach(AppThemeOption.allCases) { theme in
                    Text(theme.title).tag(theme)
                }
            }
            Toggle(L("Анимации", "Animations"), isOn: $settings.animationsEnabled)
            Toggle(L("Автоматические названия чатов", "Automatic chat titles"), isOn: $settings.autoTitles)
            Toggle(L("Подтверждать удаление", "Confirm deletion"), isOn: $settings.confirmDeletion)
        }
    }

    // MARK: - Общение

    private var chatSection: some View {
        Section {
            Button {
                showDefaultModelPicker = true
            } label: {
                HStack {
                    Text(L("Модель по умолчанию", "Default model")).foregroundColor(Theme.textPrimary)
                    Spacer()
                    Text(GroqModel.displayName(for: settings.defaultModel))
                        .foregroundColor(Theme.textSecondary)
                        .lineLimit(1)
                    Image(systemName: "chevron.right").font(.caption).foregroundColor(Theme.textSecondary)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Temperature")
                    Spacer()
                    Text(String(format: "%.2f", settings.temperature)).monospacedDigit().foregroundColor(Theme.textSecondary)
                }
                Slider(value: $settings.temperature, in: 0...2, step: 0.05)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Top P")
                    Spacer()
                    Text(String(format: "%.2f", settings.topP)).monospacedDigit().foregroundColor(Theme.textSecondary)
                }
                Slider(value: $settings.topP, in: 0.05...1, step: 0.05)
            }
            Picker(L("Максимальная длина ответа", "Max response length"), selection: $settings.maxTokens) {
                ForEach(SettingsStore.maxTokenPresets, id: \.self) { value in
                    Text(L("\(value) токенов", "\(value) tokens")).tag(value)
                }
            }
            NavigationLink {
                SystemPromptEditor(text: $settings.systemPrompt)
            } label: {
                HStack {
                    Text("System Prompt")
                    Spacer()
                    Text(settings.systemPrompt.isEmpty ? L("Не задан", "Not set") : settings.systemPrompt)
                        .lineLimit(1)
                        .foregroundColor(Theme.textSecondary)
                }
            }
            Toggle(L("Потоковая генерация", "Streaming"), isOn: $settings.streaming)
            Toggle(L("Отображать Markdown", "Render Markdown"), isOn: $settings.renderMarkdown)
            Toggle(L("Автопрокрутка", "Auto-scroll"), isOn: $settings.autoScroll)
            Toggle(L("Сохранять черновики", "Save drafts"), isOn: $settings.saveDrafts)
        } header: {
            Text(L("Общение", "Chat"))
        } footer: {
            Text(L("Модель и параметры применяются к новым чатам. Параметры текущего чата меняются в меню «…» → «Параметры чата».",
                   "Model and parameters apply to new chats. Change the current chat's parameters via “…” → “Chat parameters”."))
        }
    }

    // MARK: - API

    private var apiSection: some View {
        Section {
            HStack {
                Text(L("Статус подключения", "Connection status"))
                Spacer()
                connectionLabel
            }
            Button(L("Проверить подключение", "Test connection")) {
                Task { await checkConnection() }
            }
            .disabled(connection == .checking)
            NavigationLink(L("Изменить ключ", "Change key")) {
                APISetupView(mode: .manage)
            }
            Button {
                Task { await models.refresh() }
            } label: {
                HStack {
                    Text(L("Обновить список моделей", "Refresh model list"))
                    Spacer()
                    if models.isLoading {
                        ProgressView()
                    } else {
                        Text("\(models.chatModels.count)").foregroundColor(Theme.textSecondary)
                    }
                }
            }
            Button(L("Удалить ключ", "Delete key"), role: .destructive) {
                confirmDeleteKey = true
            }
        } header: {
            Text("API")
        } footer: {
            if let updated = models.lastUpdated {
                Text(L("Список моделей обновлён: ", "Model list updated: ") + Fmt.dateTime(updated))
            }
        }
    }

    @ViewBuilder
    private var connectionLabel: some View {
        switch connection {
        case .unknown:
            Text(app.keychain.hasAPIKey ? L("Ключ сохранён", "Key saved") : L("Нет ключа", "No key"))
                .foregroundColor(Theme.textSecondary)
        case .checking:
            ProgressView()
        case .ok(let count):
            Label(L("Работает (\(count))", "OK (\(count))"), systemImage: "checkmark.circle.fill")
                .foregroundColor(Theme.success)
        case .failed:
            Label(L("Ошибка", "Error"), systemImage: "xmark.circle.fill")
                .foregroundColor(Theme.danger)
        }
    }

    private func checkConnection() async {
        guard let key = app.keychain.readAPIKey() else {
            connection = .failed(GroqError.missingAPIKey.errorDescription ?? "")
            infoMessage = GroqError.missingAPIKey.errorDescription
            return
        }
        connection = .checking
        do {
            let list = try await app.client.listModels(apiKey: key)
            connection = .ok(list.count)
        } catch {
            let message = GroqError.wrap(error).errorDescription ?? ""
            connection = .failed(message)
            infoMessage = message
        }
    }

    // MARK: - Конфиденциальность

    private var privacySection: some View {
        Section {
            Text(L("История чатов, вложения и настройки хранятся только на этом iPhone и исключены из iCloud-копий. У приложения нет сервера, аналитики и рекламы. Текст запросов и прикреплённых файлов отправляется в Groq API (api.groq.com) по HTTPS для генерации ответов и обрабатывается по правилам Groq.",
                   "Chats, attachments and settings are stored only on this iPhone and excluded from iCloud backups. The app has no server, analytics or ads. The text of your requests and attached files is sent to Groq API (api.groq.com) over HTTPS to generate replies and is processed under Groq's policies."))
                .font(.footnote)
                .foregroundColor(Theme.textSecondary)
            Button {
                do {
                    shareItem = ShareItem(url: try ExportService.exportAll(repository: app.repository))
                } catch {
                    infoMessage = error.localizedDescription
                }
            } label: {
                Label(L("Экспорт истории (JSON)", "Export history (JSON)"), systemImage: "square.and.arrow.up")
            }
            Button(role: .destructive) {
                confirmClearHistory = true
            } label: {
                Label(L("Очистить историю", "Clear history"), systemImage: "trash")
            }
            Button(role: .destructive) {
                confirmWipe = true
            } label: {
                Label(L("Удалить все локальные данные", "Delete all local data"), systemImage: "exclamationmark.octagon")
            }
        } header: {
            Text(L("Конфиденциальность", "Privacy"))
        }
    }

    private func clearHistory() {
        chatVM.stopGeneration()
        do {
            try app.repository.deleteAllChats()
            try? app.repository.vacuum()
            app.notifyDataChanged()
            infoMessage = L("История удалена.", "History deleted.")
        } catch {
            infoMessage = error.localizedDescription
        }
    }
}

struct SystemPromptEditor: View {
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextEditor(text: $text)
                .scrollContentBackground(.hidden)
                .padding(10)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            Text(L("Системная инструкция по умолчанию для новых чатов. Оставьте пустой, чтобы не передавать её.",
                   "Default system instruction for new chats. Leave empty to send none."))
                .font(.footnote)
                .foregroundColor(Theme.textSecondary)
        }
        .padding(16)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("System Prompt")
        .navigationBarTitleDisplayMode(.inline)
    }
}
