import SwiftUI

struct AboutView: View {
    var body: some View {
        List {
            Section {
                VStack(spacing: 12) {
                    LogoView(size: 72)
                    Text("GROQ AI").font(.title2.weight(.bold))
                    Text(L("Версия ", "Version ") + Bundle.main.appVersion)
                        .font(.footnote)
                        .foregroundColor(Theme.textSecondary)
                    Text(L("Бесплатный AI-клиент для моделей Groq без сервера, регистрации и подписок.",
                           "A free AI client for Groq models with no server, sign-up or subscriptions."))
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .foregroundColor(Theme.textSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .listRowBackground(Color.clear)
            }

            Section(L("Как это работает", "How it works")) {
                bullet("iphone", L("Приложение обращается напрямую к официальному Groq API с вашим ключом.",
                                   "The app talks directly to the official Groq API using your key."))
                bullet("internaldrive", L("История хранится в SQLite на устройстве, ключ — в Keychain, настройки — в UserDefaults.",
                                          "History is kept in on-device SQLite, the key in Keychain, settings in UserDefaults."))
                bullet("text.badge.minus", L("Модели получают системную инструкцию и последние сообщения в пределах контекстного окна, а не всю историю.",
                                             "Models receive the system prompt and recent messages within the context window, not the whole history."))
            }

            Section(L("Конфиденциальность", "Privacy")) {
                bullet("hand.raised", L("Нет аккаунтов, аналитики, рекламных SDK и облачной синхронизации.",
                                        "No accounts, analytics, ad SDKs or cloud sync."))
                bullet("arrow.up.arrow.down", L("Текст запросов и вложений передаётся в Groq для генерации ответов.",
                                                "Request and attachment text is sent to Groq to generate replies."))
                bullet("mic", L("Голосовой ввод использует распознавание речи iOS — на устройстве, если оно поддерживается, иначе через серверы Apple.",
                                "Voice input uses iOS speech recognition — on-device when supported, otherwise via Apple servers."))
            }

            Section(L("Ограничения", "Limitations")) {
                bullet("gauge.with.dots.needle.33percent", L("Бесплатность приложения не означает безлимитный доступ: действуют лимиты вашего тарифа Groq.",
                                                             "The app is free, but usage is subject to your Groq plan limits."))
                bullet("photo", L("Изображения можно отправлять только моделям с поддержкой изображений. Сканы PDF без текстового слоя не распознаются.",
                                  "Images can only be sent to vision-capable models. Scanned PDFs without a text layer aren't recognized."))
                bullet("info.circle", L("Неофициальное приложение. Не связано с Groq, Inc.; «Groq» — товарный знак его владельца.",
                                        "Unofficial app. Not affiliated with Groq, Inc.; “Groq” is a trademark of its owner."))
            }

            Section(L("Ссылки", "Links")) {
                Link(destination: URL(string: "https://console.groq.com/")!) {
                    Label("Groq Console", systemImage: "arrow.up.right.square")
                }
                Link(destination: URL(string: "https://console.groq.com/docs/overview")!) {
                    Label(L("Документация API", "API documentation"), systemImage: "book")
                }
                Link(destination: URL(string: "https://console.groq.com/docs/models")!) {
                    Label(L("Модели Groq", "Groq models"), systemImage: "cpu")
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(L("О приложении", "About"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func bullet(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .foregroundColor(Theme.accent)
                .frame(width: 22)
            Text(text)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
