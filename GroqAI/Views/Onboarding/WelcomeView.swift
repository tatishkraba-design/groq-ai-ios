import SwiftUI

/// Экран приветствия при первом запуске. Без регистрации и сбора данных.
struct WelcomeView: View {
    @EnvironmentObject private var app: AppEnvironment
    @State private var appeared = false

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                Spacer(minLength: 32)

                LogoView(size: 96)
                    .shadow(color: Theme.accent.opacity(0.35), radius: 24, y: 8)
                    .scaleEffect(appeared ? 1 : 0.85)
                    .opacity(appeared ? 1 : 0)

                VStack(spacing: 10) {
                    Text("GROQ AI")
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                        .foregroundColor(Theme.textPrimary)
                    Text(L("Быстрый AI-ассистент для общения с языковыми моделями через официальный Groq API.",
                           "A fast AI assistant for chatting with language models via the official Groq API."))
                        .font(.body)
                        .multilineTextAlignment(.center)
                        .foregroundColor(Theme.textSecondary)
                }

                VStack(spacing: 12) {
                    FeatureRow(icon: "lock.iphone",
                               title: L("История только на iPhone", "History stays on your iPhone"),
                               text: L("Переписки хранятся локально. Нет собственного сервера, аккаунтов и облачной синхронизации.",
                                       "Chats are stored locally. No own server, no accounts, no cloud sync."))
                    FeatureRow(icon: "key.fill",
                               title: L("Нужен собственный ключ Groq", "Your own Groq key is required"),
                               text: L("Ключ создаётся в Groq Console и хранится в защищённой связке ключей iOS. Лимиты использования определяются вашим аккаунтом Groq.",
                                       "Create a key in Groq Console; it is kept in the secure iOS Keychain. Usage limits depend on your Groq account."))
                    FeatureRow(icon: "arrow.up.arrow.down.circle",
                               title: L("Честная передача данных", "Transparent data flow"),
                               text: L("Текст ваших запросов (и прикреплённых файлов) отправляется в Groq API только для генерации ответа.",
                                       "The text of your requests (and attached files) is sent to Groq API only to generate replies."))
                }
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 12)

                VStack(spacing: 12) {
                    Button {
                        app.startSetup()
                    } label: {
                        Text(L("Начать", "Get started"))
                    }
                    .buttonStyle(PrimaryButtonStyle())

                    Text(L("Без регистрации, подписок и рекламы", "No sign-up, subscriptions or ads"))
                        .font(.footnote)
                        .foregroundColor(Theme.textSecondary)
                }
                .padding(.top, 8)
            }
            .padding(24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background.ignoresSafeArea())
        .onAppear {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.85)) { appeared = true }
        }
    }
}
