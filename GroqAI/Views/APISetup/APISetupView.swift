import SwiftUI

/// Подключение / управление API-ключом Groq.
struct APISetupView: View {
    enum Mode {
        case onboarding
        case manage
    }

    let mode: Mode

    @EnvironmentObject private var app: AppEnvironment
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @StateObject private var vm = APISetupViewModel()
    @State private var revealKey = false
    @State private var confirmDelete = false
    @FocusState private var fieldFocused: Bool

    private let consoleURL = URL(string: "https://console.groq.com/keys")!
    private let docsURL = URL(string: "https://console.groq.com/docs/overview")!

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                keyField
                statusView
                actionButtons
                linksSection
                if mode == .manage && vm.storedKeyHint != nil {
                    deleteSection
                }
                securityNote
            }
            .padding(20)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(mode == .manage ? L("Управление API", "API management") : "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if mode == .onboarding && !settings.hasCompletedOnboarding {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        app.backToWelcome()
                    } label: {
                        Label(L("Назад", "Back"), systemImage: "chevron.left")
                    }
                }
            }
        }
        .onAppear { vm.loadStoredHint(keychain: app.keychain) }
        .confirmationDialog(L("Удалить API-ключ?", "Delete the API key?"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(L("Удалить ключ", "Delete key"), role: .destructive) {
                app.deleteAPIKey()
                dismiss()
            }
        } message: {
            Text(L("Ключ будет удалён из Keychain. История чатов сохранится, но для новых ответов понадобится подключить ключ снова.",
                   "The key will be removed from Keychain. Chat history stays, but you'll need to connect a key again for new replies."))
        }
    }

    // MARK: - Секции

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            LogoView(size: 56)
            Text(L("Подключение Groq", "Connect Groq"))
                .font(.largeTitle.weight(.bold))
                .foregroundColor(Theme.textPrimary)
            Text(L("У приложения нет собственного сервера, поэтому запросы к моделям выполняются напрямую с вашим личным API-ключом Groq. Создайте ключ в Groq Console и вставьте его ниже.",
                   "The app has no server of its own, so model requests go directly to Groq with your personal API key. Create a key in Groq Console and paste it below."))
                .font(.subheadline)
                .foregroundColor(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let hint = vm.storedKeyHint, mode == .manage {
                Label(L("Сохранён ключ ", "Saved key ") + hint, systemImage: "checkmark.seal.fill")
                    .font(.footnote.weight(.medium))
                    .foregroundColor(Theme.success)
            }
        }
    }

    private var keyField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(mode == .manage ? L("Новый API-ключ", "New API key") : L("API-ключ", "API key"))
                .font(.footnote.weight(.semibold))
                .foregroundColor(Theme.textSecondary)
            HStack(spacing: 8) {
                Group {
                    if revealKey {
                        TextField("gsk_…", text: $vm.key)
                    } else {
                        SecureField("gsk_…", text: $vm.key)
                    }
                }
                .font(.system(.body, design: .monospaced))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($fieldFocused)
                .submitLabel(.done)
                .onSubmit { Task { await save() } }

                Button {
                    revealKey.toggle()
                } label: {
                    Image(systemName: revealKey ? "eye.slash" : "eye")
                        .foregroundColor(Theme.textSecondary)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(revealKey ? L("Скрыть ключ", "Hide key") : L("Показать ключ", "Show key"))

                Button {
                    vm.pasteFromClipboard()
                } label: {
                    Image(systemName: "doc.on.clipboard")
                        .foregroundColor(Theme.textSecondary)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Вставить из буфера", "Paste"))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(fieldFocused ? Theme.accent : Theme.separator, lineWidth: 1))
        }
    }

    @ViewBuilder
    private var statusView: some View {
        switch vm.status {
        case .idle:
            EmptyView()
        case .checking:
            HStack(spacing: 10) {
                ProgressView()
                Text(L("Проверяем подключение…", "Checking connection…"))
                    .font(.footnote)
                    .foregroundColor(Theme.textSecondary)
            }
        case .valid(let count):
            Label(L("Подключение работает. Доступно моделей: \(count).", "Connection works. Models available: \(count)."),
                  systemImage: "checkmark.circle.fill")
                .font(.footnote.weight(.medium))
                .foregroundColor(Theme.success)
        case .saved:
            Label(L("Ключ сохранён в Keychain.", "Key saved to Keychain."), systemImage: "lock.fill")
                .font(.footnote.weight(.medium))
                .foregroundColor(Theme.success)
        case .invalid(let message):
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "xmark.octagon.fill").foregroundColor(Theme.danger)
                Text(message)
                    .font(.footnote)
                    .foregroundColor(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .background(Theme.danger.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private var actionButtons: some View {
        VStack(spacing: 12) {
            Button {
                Task { await save() }
            } label: {
                Text(L("Сохранить", "Save"))
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!vm.canSubmit)

            Button {
                fieldFocused = false
                Task { await vm.check(client: app.client) }
            } label: {
                Text(L("Проверить подключение", "Test connection"))
            }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(!vm.canSubmit)
        }
    }

    private var linksSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                openURL(consoleURL)
            } label: {
                Label(L("Открыть Groq Console и создать ключ", "Open Groq Console to create a key"), systemImage: "arrow.up.right.square")
                    .font(.subheadline.weight(.medium))
            }
            Button {
                openURL(docsURL)
            } label: {
                Label(L("Документация Groq API", "Groq API documentation"), systemImage: "book")
                    .font(.subheadline)
            }
        }
        .foregroundColor(Theme.accent)
    }

    private var deleteSection: some View {
        Button(role: .destructive) {
            confirmDelete = true
        } label: {
            Label(L("Удалить сохранённый ключ", "Delete saved key"), systemImage: "trash")
                .font(.subheadline.weight(.medium))
                .foregroundColor(Theme.danger)
        }
    }

    private var securityNote: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(L("Безопасность", "Security"), systemImage: "shield.lefthalf.filled")
                .font(.footnote.weight(.semibold))
                .foregroundColor(Theme.textSecondary)
            Text(L("Ключ хранится в iOS Keychain только на этом устройстве, передаётся лишь в заголовке запросов к api.groq.com по HTTPS и не попадает в базу, настройки или логи. Учтите: при физическом или программном доступе к разблокированному устройству абсолютная защита ключа невозможна. При подозрении на утечку удалите ключ в Groq Console.",
                   "The key is stored in the iOS Keychain on this device only, is sent only in the request header to api.groq.com over HTTPS and never goes into the database, settings or logs. Note: absolute protection isn't possible if someone gains physical or software access to an unlocked device. If you suspect a leak, revoke the key in Groq Console."))
                .font(.caption)
                .foregroundColor(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .cardStyle()
    }

    // MARK: - Действия

    private func save() async {
        guard vm.canSubmit else { return }
        fieldFocused = false
        if await vm.save(app: app) {
            app.apiKeySaved()
            if mode == .manage { dismiss() }
        }
    }
}
