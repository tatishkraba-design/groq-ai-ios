import SwiftUI

/// Индивидуальные параметры текущего чата: модель, System Prompt, Temperature, Top P, длина ответа, стриминг.
struct ChatSettingsView: View {
    @ObservedObject var vm: ChatViewModel
    @EnvironmentObject private var models: ModelStore
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @State private var config: ChatConfig
    @State private var showModelPicker = false

    init(vm: ChatViewModel) {
        self.vm = vm
        _config = State(initialValue: vm.currentConfig)
    }

    private var model: GroqModel? { models.model(withId: config.model) }

    private var maxTokensLimit: Int {
        max(256, model?.maxCompletionTokens ?? 32768)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(L("Модель", "Model")) {
                    Button {
                        showModelPicker = true
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(GroqModel.displayName(for: config.model)).foregroundColor(Theme.textPrimary)
                                Text(config.model.isEmpty ? "—" : config.model)
                                    .font(.caption.monospaced())
                                    .foregroundColor(Theme.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundColor(Theme.textSecondary)
                        }
                    }
                    if models.availability(of: config.model) == false {
                        Label(L("Модель недоступна — выберите другую.", "Model unavailable — choose another."),
                              systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundColor(Theme.warning)
                    }
                }

                Section {
                    TextEditor(text: $config.systemPrompt)
                        .frame(minHeight: 110)
                } header: {
                    Text("System Prompt")
                } footer: {
                    Text(L("Инструкция, которую модель получает перед диалогом. Например: «Отвечай кратко и по-русски».",
                           "Instructions the model receives before the conversation, e.g. “Answer briefly.”"))
                }

                Section {
                    sliderRow(title: "Temperature", value: $config.settings.temperature, range: 0...2, step: 0.05,
                              hint: L("Ниже — точнее, выше — креативнее", "Lower is more precise, higher is more creative"))
                    sliderRow(title: "Top P", value: $config.settings.topP, range: 0.05...1, step: 0.05,
                              hint: L("1.0 — параметр не передаётся (значение по умолчанию)", "1.0 — not sent (API default)"))
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Max completion tokens")
                            Spacer()
                            Text("\(config.settings.maxTokens)").monospacedDigit().foregroundColor(Theme.textSecondary)
                        }
                        Slider(value: Binding(get: { Double(config.settings.maxTokens) },
                                              set: { config.settings.maxTokens = Int($0 / 64) * 64 }),
                               in: 64...Double(maxTokensLimit), step: 64)
                        Text(L("Лимит модели: ", "Model limit: ") + (model?.maxCompletionTokens.map { "\($0)" } ?? "—"))
                            .font(.caption)
                            .foregroundColor(Theme.textSecondary)
                    }
                    Toggle(L("Потоковая генерация (Streaming)", "Streaming"), isOn: $config.settings.stream)
                } header: {
                    Text(L("Параметры генерации", "Generation parameters"))
                } footer: {
                    Text(L("Модель получает системную инструкцию и последние сообщения в пределах контекстного окна",
                           "The model receives the system prompt and the latest messages within its context window")
                         + (model?.contextWindow.map { " (\(Fmt.tokens($0)))." } ?? ".")
                         + L(" Вся история при этом остаётся на устройстве.", " The full history stays on the device."))
                }

                Section {
                    Button(L("Сбросить к настройкам по умолчанию", "Reset to defaults")) {
                        let currentModel = config.model
                        config = settings.defaultConfig
                        config.model = currentModel
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(L("Параметры чата", "Chat parameters"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Отмена", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Сохранить", "Save")) {
                        config.settings.maxTokens = min(config.settings.maxTokens, maxTokensLimit)
                        vm.updateConfig(config)
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: $showModelPicker) {
                ModelPickerView(mode: .chat, selectedId: config.model) { id in
                    config.model = id
                }
                .environmentObject(models)
                .environmentObject(settings)
            }
        }
    }

    private func sliderRow(title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, hint: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text(String(format: "%.2f", value.wrappedValue)).monospacedDigit().foregroundColor(Theme.textSecondary)
            }
            Slider(value: value, in: range, step: step)
            Text(hint).font(.caption).foregroundColor(Theme.textSecondary)
        }
    }
}
