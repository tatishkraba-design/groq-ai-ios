import SwiftUI

struct RootView: View {
    @EnvironmentObject private var app: AppEnvironment
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            switch app.route {
            case .welcome:
                WelcomeView()
                    .transition(.opacity)
            case .apiSetup:
                NavigationStack {
                    APISetupView(mode: .onboarding)
                }
                .transition(.opacity)
            case .main:
                MainView(app: app)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: app.route)
        // Пересоздание интерфейса при смене языка.
        .id(settings.language)
        .tint(Theme.accent)
        .transaction { transaction in
            if !settings.animationsEnabled {
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
        }
        .onAppear { settings.applyTheme() }
        .alert(L("Ошибка базы данных", "Database error"),
               isPresented: Binding(get: { app.databaseError != nil },
                                    set: { if !$0 { app.databaseError = nil } })) {
            Button(L("Сбросить базу данных", "Reset database"), role: .destructive) { app.resetDatabase() }
            Button(L("Продолжить без сохранения", "Continue without saving"), role: .cancel) {}
        } message: {
            Text(L("Не удалось открыть локальную базу истории. Пока ошибка не устранена, новые чаты не сохраняются.\n\n",
                   "Couldn't open the local history database. Until this is fixed, new chats are not saved.\n\n")
                 + (app.databaseError ?? ""))
        }
    }
}
