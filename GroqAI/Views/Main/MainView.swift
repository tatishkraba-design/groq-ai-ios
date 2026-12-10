import SwiftUI

enum MainSheet: Identifiable {
    case history(ChatFilter)
    case modelPicker
    case chatSettings
    case settings
    case apiManagement
    case storage
    case about

    var id: String {
        switch self {
        case .history(let filter): return "history-\(filter.rawValue)"
        case .modelPicker: return "models"
        case .chatSettings: return "chat-settings"
        case .settings: return "settings"
        case .apiManagement: return "api"
        case .storage: return "storage"
        case .about: return "about"
        }
    }
}

/// Главный экран: чат + выдвижное боковое меню + модальные разделы.
struct MainView: View {
    @EnvironmentObject private var app: AppEnvironment
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var models: ModelStore
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var chatVM: ChatViewModel
    @State private var sidebarOpen = false
    @State private var sheet: MainSheet?

    init(app: AppEnvironment) {
        _chatVM = StateObject(wrappedValue: ChatViewModel(app: app))
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                ChatScreen(vm: chatVM,
                           onMenu: { setSidebar(true) },
                           onSheet: { sheet = $0 })

                if sidebarOpen {
                    Color.black.opacity(0.4)
                        .ignoresSafeArea()
                        .onTapGesture { setSidebar(false) }
                        .transition(.opacity)
                        .zIndex(1)

                    SidebarView(vm: chatVM, onAction: handle)
                        .frame(width: min(330, geometry.size.width * 0.86))
                        .transition(.move(edge: .leading))
                        .zIndex(2)
                        .gesture(
                            DragGesture(minimumDistance: 20).onEnded { value in
                                if value.translation.width < -60 { setSidebar(false) }
                            }
                        )
                }
            }
        }
        .sheet(item: $sheet) { item in
            sheetContent(item)
                .environmentObject(app)
                .environmentObject(settings)
                .environmentObject(models)
        }
        .task {
            await models.refreshIfNeeded()
            chatVM.ensureValidDefaultModel()
        }
        .onChange(of: scenePhase) { phase in
            if phase != .active { chatVM.saveDraftNow() }
        }
    }

    private func setSidebar(_ open: Bool) {
        if open { chatVM.reloadRecentChats() }
        withAnimation(.easeInOut(duration: 0.25)) { sidebarOpen = open }
    }

    private func handle(_ action: SidebarView.Action) {
        setSidebar(false)
        switch action {
        case .newChat: chatVM.newChat()
        case .open(let id): chatVM.open(chatId: id)
        case .history, .search: sheet = .history(.all)
        case .favorites: sheet = .history(.favorites)
        case .models: sheet = .modelPicker
        case .settings: sheet = .settings
        case .api: sheet = .apiManagement
        case .storage: sheet = .storage
        case .about: sheet = .about
        }
    }

    @ViewBuilder
    private func sheetContent(_ item: MainSheet) -> some View {
        switch item {
        case .history(let filter):
            HistoryView(app: app, initialFilter: filter) { chatId in
                chatVM.open(chatId: chatId)
            }
        case .modelPicker:
            ModelPickerView(mode: .chat, selectedId: chatVM.currentConfig.model) { id in
                chatVM.selectModel(id)
            }
        case .chatSettings:
            ChatSettingsView(vm: chatVM)
        case .settings:
            SettingsView(chatVM: chatVM)
        case .apiManagement:
            NavigationStack {
                APISetupView(mode: .manage)
                    .sheetCloseButton()
            }
        case .storage:
            NavigationStack {
                StorageView()
                    .sheetCloseButton()
            }
        case .about:
            NavigationStack {
                AboutView()
                    .sheetCloseButton()
            }
        }
    }
}
