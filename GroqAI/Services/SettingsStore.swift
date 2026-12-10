import SwiftUI
import UIKit

enum AppThemeOption: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return L("Системная", "System")
        case .light: return L("Светлая", "Light")
        case .dark: return L("Тёмная", "Dark")
        }
    }

    var interfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: return .unspecified
        case .light: return .light
        case .dark: return .dark
        }
    }
}

enum SettingsKeys {
    static let language = "settings.language"
    static let theme = "settings.theme"
    static let animations = "settings.animations"
    static let autoTitles = "settings.autoTitles"
    static let confirmDeletion = "settings.confirmDeletion"
    static let defaultModel = "settings.defaultModel"
    static let temperature = "settings.temperature"
    static let topP = "settings.topP"
    static let maxTokens = "settings.maxTokens"
    static let systemPrompt = "settings.systemPrompt"
    static let streaming = "settings.streaming"
    static let markdown = "settings.markdown"
    static let autoScroll = "settings.autoScroll"
    static let saveDrafts = "settings.saveDrafts"
    static let onboarded = "app.onboarded"
    static let fileConsent = "app.fileConsent"
    static let installMarker = "app.installMarker"

    static let all = [language, theme, animations, autoTitles, confirmDeletion, defaultModel, temperature, topP,
                      maxTokens, systemPrompt, streaming, markdown, autoScroll, saveDrafts, onboarded, fileConsent]
}

/// Локальные настройки (UserDefaults). API-ключ здесь НЕ хранится.
@MainActor
final class SettingsStore: ObservableObject {
    private typealias K = SettingsKeys
    private let defaults: UserDefaults

    static let maxTokenPresets = [256, 512, 1024, 2048, 4096, 8192, 16384, 32768]

    @Published var language: AppLanguage {
        didSet {
            defaults.set(language.rawValue, forKey: K.language)
            Lang.current = Lang.resolve(language)
        }
    }
    @Published var theme: AppThemeOption {
        didSet { defaults.set(theme.rawValue, forKey: K.theme); applyTheme() }
    }
    @Published var animationsEnabled: Bool { didSet { defaults.set(animationsEnabled, forKey: K.animations) } }
    @Published var autoTitles: Bool { didSet { defaults.set(autoTitles, forKey: K.autoTitles) } }
    @Published var confirmDeletion: Bool { didSet { defaults.set(confirmDeletion, forKey: K.confirmDeletion) } }
    @Published var defaultModel: String { didSet { defaults.set(defaultModel, forKey: K.defaultModel) } }
    @Published var temperature: Double { didSet { defaults.set(temperature, forKey: K.temperature) } }
    @Published var topP: Double { didSet { defaults.set(topP, forKey: K.topP) } }
    @Published var maxTokens: Int { didSet { defaults.set(maxTokens, forKey: K.maxTokens) } }
    @Published var systemPrompt: String { didSet { defaults.set(systemPrompt, forKey: K.systemPrompt) } }
    @Published var streaming: Bool { didSet { defaults.set(streaming, forKey: K.streaming) } }
    @Published var renderMarkdown: Bool { didSet { defaults.set(renderMarkdown, forKey: K.markdown) } }
    @Published var autoScroll: Bool { didSet { defaults.set(autoScroll, forKey: K.autoScroll) } }
    @Published var saveDrafts: Bool { didSet { defaults.set(saveDrafts, forKey: K.saveDrafts) } }
    @Published var hasCompletedOnboarding: Bool { didSet { defaults.set(hasCompletedOnboarding, forKey: K.onboarded) } }
    @Published var fileConsentGiven: Bool { didSet { defaults.set(fileConsentGiven, forKey: K.fileConsent) } }

    var installMarker: Bool {
        get { defaults.bool(forKey: K.installMarker) }
        set { defaults.set(newValue, forKey: K.installMarker) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            K.animations: true,
            K.autoTitles: true,
            K.confirmDeletion: true,
            K.temperature: GenerationSettings.standard.temperature,
            K.topP: GenerationSettings.standard.topP,
            K.maxTokens: GenerationSettings.standard.maxTokens,
            K.streaming: true,
            K.markdown: true,
            K.autoScroll: true,
            K.saveDrafts: true
        ])
        language = AppLanguage(rawValue: defaults.string(forKey: K.language) ?? "") ?? .system
        theme = AppThemeOption(rawValue: defaults.string(forKey: K.theme) ?? "") ?? .system
        animationsEnabled = defaults.bool(forKey: K.animations)
        autoTitles = defaults.bool(forKey: K.autoTitles)
        confirmDeletion = defaults.bool(forKey: K.confirmDeletion)
        defaultModel = defaults.string(forKey: K.defaultModel) ?? ""
        temperature = defaults.double(forKey: K.temperature)
        topP = defaults.double(forKey: K.topP)
        maxTokens = defaults.integer(forKey: K.maxTokens)
        systemPrompt = defaults.string(forKey: K.systemPrompt) ?? ""
        streaming = defaults.bool(forKey: K.streaming)
        renderMarkdown = defaults.bool(forKey: K.markdown)
        autoScroll = defaults.bool(forKey: K.autoScroll)
        saveDrafts = defaults.bool(forKey: K.saveDrafts)
        hasCompletedOnboarding = defaults.bool(forKey: K.onboarded)
        fileConsentGiven = defaults.bool(forKey: K.fileConsent)
        Lang.current = Lang.resolve(language)
    }

    var defaultGenerationSettings: GenerationSettings {
        GenerationSettings(temperature: temperature, topP: topP, maxTokens: maxTokens, stream: streaming)
    }

    var defaultConfig: ChatConfig {
        ChatConfig(model: defaultModel, systemPrompt: systemPrompt, settings: defaultGenerationSettings)
    }

    /// Применяет тему ко всем окнам (надёжнее, чем preferredColorScheme на iOS 16).
    func applyTheme() {
        let style = theme.interfaceStyle
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                window.overrideUserInterfaceStyle = style
            }
        }
    }

    func resetAll() {
        for key in K.all { defaults.removeObject(forKey: key) }
        let standard = GenerationSettings.standard
        language = .system
        theme = .system
        animationsEnabled = true
        autoTitles = true
        confirmDeletion = true
        defaultModel = ""
        temperature = standard.temperature
        topP = standard.topP
        maxTokens = standard.maxTokens
        systemPrompt = ""
        streaming = true
        renderMarkdown = true
        autoScroll = true
        saveDrafts = true
        hasCompletedOnboarding = false
        fileConsentGiven = false
    }
}
