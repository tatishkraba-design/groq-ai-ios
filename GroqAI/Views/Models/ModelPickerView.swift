import SwiftUI

/// Выбор модели из актуального списка Groq API (с кэшем и ручным обновлением).
struct ModelPickerView: View {
    enum Mode {
        case chat
        case defaultModel
    }

    let mode: Mode
    let selectedId: String
    let onSelect: (String) -> Void

    @EnvironmentObject private var models: ModelStore
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var detailModel: GroqModel?

    private func matches(_ model: GroqModel) -> Bool {
        let query = search.trimmed
        guard !query.isEmpty else { return true }
        return model.id.localizedCaseInsensitiveContains(query) || model.displayName.localizedCaseInsensitiveContains(query)
    }

    var body: some View {
        NavigationStack {
            List {
                statusSection

                let available = models.chatModels.filter(matches)
                if !available.isEmpty {
                    Section(L("Доступны для чата", "Available for chat")) {
                        ForEach(available) { model in
                            Button {
                                onSelect(model.id)
                                dismiss()
                            } label: {
                                ModelRow(model: model,
                                         isSelected: model.id == selectedId,
                                         isDefault: model.id == settings.defaultModel)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button {
                                    settings.defaultModel = model.id
                                } label: {
                                    Label(L("Сделать моделью по умолчанию", "Set as default"), systemImage: "star")
                                }
                                Button {
                                    detailModel = model
                                } label: {
                                    Label(L("Подробнее", "Details"), systemImage: "info.circle")
                                }
                            }
                            .swipeActions(edge: .trailing) {
                                Button {
                                    detailModel = model
                                } label: {
                                    Label(L("Подробнее", "Details"), systemImage: "info.circle")
                                }
                                .tint(Theme.accentSecondary)
                            }
                        }
                    }
                }

                let unavailable = models.unavailableModels.filter(matches)
                if !unavailable.isEmpty {
                    Section {
                        ForEach(unavailable) { model in
                            Button {
                                detailModel = model
                            } label: {
                                ModelRow(model: model, isSelected: false, isDefault: false)
                            }
                            .buttonStyle(.plain)
                        }
                    } header: {
                        Text(L("Недоступны для чата", "Not available for chat"))
                    } footer: {
                        Text(L("Эти модели есть в вашем аккаунте Groq, но предназначены для других задач (речь, модерация) или отключены.",
                               "These models exist in your Groq account but serve other tasks (speech, moderation) or are inactive."))
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .searchable(text: $search, prompt: L("Поиск модели", "Search models"))
            .refreshable { await models.refresh() }
            .navigationTitle(mode == .defaultModel ? L("Модель по умолчанию", "Default model") : L("Выбор модели", "Choose model"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Закрыть", "Close")) { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    if models.isLoading {
                        ProgressView()
                    } else {
                        Button {
                            Task { await models.refresh() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .accessibilityLabel(L("Обновить список", "Refresh list"))
                    }
                }
            }
            .sheet(item: $detailModel) { model in
                ModelDetailView(model: model,
                                canSelect: model.isChatCapable,
                                onSelect: {
                                    onSelect(model.id)
                                    detailModel = nil
                                    dismiss()
                                })
            }
            .task { await models.refreshIfNeeded() }
        }
    }

    @ViewBuilder
    private var statusSection: some View {
        if models.models.isEmpty && models.isLoading {
            Section {
                HStack(spacing: 12) {
                    ProgressView()
                    Text(L("Загружаем список моделей…", "Loading models…")).foregroundColor(Theme.textSecondary)
                }
            }
        }
        if let error = models.lastError {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Label(error.errorDescription ?? "", systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundColor(Theme.textPrimary)
                    if !models.models.isEmpty {
                        Text(L("Показан сохранённый список.", "Showing the cached list."))
                            .font(.caption)
                            .foregroundColor(Theme.textSecondary)
                    }
                    Button(L("Повторить", "Retry")) { Task { await models.refresh() } }
                        .font(.footnote.weight(.semibold))
                }
            }
        } else if let updated = models.lastUpdated {
            Section {
                Text(L("Обновлено: ", "Updated: ") + Fmt.dateTime(updated)
                     + (models.isFromCache ? L(" (из кэша)", " (cached)") : ""))
                    .font(.caption)
                    .foregroundColor(Theme.textSecondary)
            }
        }
    }
}

struct ModelRow: View {
    let model: GroqModel
    let isSelected: Bool
    let isDefault: Bool

    var body: some View {
        let info = ModelCatalog.info(for: model)
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(model.displayName)
                        .font(.headline)
                        .foregroundColor(model.isChatCapable ? Theme.textPrimary : Theme.textSecondary)
                    if isDefault {
                        TagView(text: L("по умолчанию", "default"), color: Theme.accentSecondary)
                    }
                }
                Text(model.id)
                    .font(.caption.monospaced())
                    .foregroundColor(Theme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(info.description)
                    .font(.footnote)
                    .foregroundColor(Theme.textSecondary)
                    .lineLimit(2)
                ModelTags(model: model)
            }
            Spacer(minLength: 0)
            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundColor(Theme.accent)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .opacity(model.isChatCapable ? 1 : 0.7)
    }
}

struct ModelTags: View {
    let model: GroqModel

    var body: some View {
        FlowLayout(spacing: 5) {
            if let reason = model.unavailableReason {
                TagView(text: reason, color: Theme.danger, systemImage: "nosign")
            }
            if let context = model.contextWindow {
                TagView(text: L("контекст ", "context ") + Fmt.tokens(context), color: Theme.accent, systemImage: "text.alignleft")
            }
            if let output = model.maxCompletionTokens {
                TagView(text: L("ответ до ", "output ") + Fmt.tokens(output), color: Theme.accent, systemImage: "arrow.turn.down.right")
            }
            if model.supportsVision {
                TagView(text: L("изображения", "images"), color: Theme.success, systemImage: "photo")
            }
            if model.isReasoning {
                TagView(text: L("рассуждения", "reasoning"), color: Theme.warning, systemImage: "brain")
            }
            if model.hasBuiltInTools {
                TagView(text: L("веб-поиск", "web search"), color: Theme.accentSecondary, systemImage: "globe")
            }
        }
    }
}

struct ModelDetailView: View {
    let model: GroqModel
    let canSelect: Bool
    let onSelect: () -> Void
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let info = ModelCatalog.info(for: model)
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(model.displayName).font(.title3.weight(.bold))
                        Text(model.id).font(.footnote.monospaced()).foregroundColor(Theme.textSecondary).textSelection(.enabled)
                        ModelTags(model: model)
                    }
                    .padding(.vertical, 4)
                }
                Section(L("Описание", "Description")) {
                    Text(info.description)
                }
                Section(L("Назначение", "Purpose")) {
                    Text(info.purpose)
                }
                Section(L("Данные Groq API", "Groq API data")) {
                    detailRow(L("Идентификатор", "Identifier"), model.id)
                    detailRow(L("Владелец", "Owner"), model.ownedBy ?? "—")
                    detailRow(L("Статус", "Status"), model.isActive ? L("активна", "active") : L("отключена", "inactive"))
                    detailRow(L("Контекстное окно", "Context window"), model.contextWindow.map { "\($0)" } ?? "—")
                    detailRow(L("Макс. длина ответа", "Max output tokens"), model.maxCompletionTokens.map { "\($0)" } ?? "—")
                    if let created = model.created {
                        detailRow(L("Добавлена", "Created"), Fmt.date(Date(timeIntervalSince1970: TimeInterval(created))))
                    }
                }
                Section {
                    Text(L("Описание, назначение и возможности (изображения, рассуждения) определяются приложением по семейству модели — API Groq возвращает только идентификатор, статус и лимиты.",
                           "Description, purpose and capabilities (images, reasoning) are inferred by the app from the model family — Groq API only returns the ID, status and limits."))
                        .font(.caption)
                        .foregroundColor(Theme.textSecondary)
                }
                if canSelect {
                    Section {
                        Button(L("Использовать эту модель", "Use this model")) { onSelect() }
                        Button(L("Сделать моделью по умолчанию", "Set as default")) { settings.defaultModel = model.id }
                            .disabled(settings.defaultModel == model.id)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(L("Модель", "Model"))
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseButton()
        }
        .presentationDetents([.medium, .large])
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundColor(Theme.textSecondary)
            Spacer()
            Text(value).multilineTextAlignment(.trailing).foregroundColor(Theme.textPrimary)
        }
        .font(.subheadline)
    }
}
