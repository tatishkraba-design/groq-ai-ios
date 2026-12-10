import SwiftUI

/// Боковое меню навигации.
struct SidebarView: View {
    enum Action {
        case newChat
        case open(String)
        case history
        case search
        case favorites
        case models
        case settings
        case api
        case storage
        case about
    }

    @ObservedObject var vm: ChatViewModel
    let onAction: (Action) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                LogoView(size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text("GROQ AI").font(.title3.weight(.bold)).foregroundColor(Theme.textPrimary)
                    Text(L("AI-ассистент", "AI assistant")).font(.caption).foregroundColor(Theme.textSecondary)
                }
                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 16)

            Button {
                onAction(.newChat)
            } label: {
                Label(L("Новый чат", "New chat"), systemImage: "square.and.pencil")
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.horizontal, 16)
            .padding(.bottom, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    row(L("История чатов", "Chat history"), "clock.arrow.circlepath", .history)
                    row(L("Поиск", "Search"), "magnifyingglass", .search)
                    row(L("Избранное", "Favorites"), "star", .favorites)
                    row(L("Выбор модели", "Choose model"), "cpu", .models)

                    if !vm.recentChats.isEmpty {
                        Text(L("Недавние", "Recent"))
                            .font(.caption.weight(.semibold))
                            .foregroundColor(Theme.textSecondary)
                            .padding(.horizontal, 18)
                            .padding(.top, 18)
                            .padding(.bottom, 6)
                        ForEach(vm.recentChats) { chat in
                            Button {
                                onAction(.open(chat.id))
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: chat.isFavorite ? "star.fill" : "bubble.left")
                                        .font(.footnote)
                                        .foregroundColor(chat.isFavorite ? Theme.warning : Theme.textSecondary)
                                        .frame(width: 20)
                                    Text(chat.title)
                                        .font(.subheadline)
                                        .foregroundColor(Theme.textPrimary)
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 18)
                                .padding(.vertical, 9)
                                .background(chat.id == vm.chat?.id ? Theme.accent.opacity(0.14) : Color.clear,
                                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(.horizontal, 6)
                        }
                    }

                    Divider().padding(.vertical, 12).padding(.horizontal, 18)

                    row(L("Настройки", "Settings"), "gearshape", .settings)
                    row(L("Управление API", "API management"), "key", .api)
                    row(L("Хранилище", "Storage"), "internaldrive", .storage)
                    row(L("О приложении", "About"), "info.circle", .about)
                }
                .padding(.bottom, 24)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.secondaryBackground.ignoresSafeArea())
    }

    private func row(_ title: String, _ icon: String, _ action: Action) -> some View {
        Button {
            onAction(action)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundColor(Theme.accent)
                    .frame(width: 24)
                Text(title)
                    .font(.body)
                    .foregroundColor(Theme.textPrimary)
                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
