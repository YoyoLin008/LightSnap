import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case chinese = "zh-Hans"
    case english = "en"

    var id: String { rawValue }
    static let key = "appLanguage"
    static func load(from defaults: UserDefaults) -> Self {
        defaults.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .system
    }
    func save(to defaults: UserDefaults) {
        defaults.set(rawValue, forKey: Self.key)
    }
    static var current: Self {
        get { load(from: .standard) }
        set { newValue.save(to: .standard) }
    }

    func resolved(for languages: [String]) -> Self {
        guard self == .system else { return self }
        for tag in languages {
            switch Locale(identifier: tag).language.languageCode?.identifier {
            case "zh": return .chinese
            case "en": return .english
            default: continue
            }
        }
        return .english
    }
    var locale: Locale { Locale(identifier: resolved(for: Locale.preferredLanguages).rawValue) }
    static var isEnglish: Bool { current.resolved(for: Locale.preferredLanguages) == .english }
    var title: String {
        switch self {
        case .system: return tr("跟随系统", "System Default")
        case .chinese: return "简体中文"
        case .english: return "English"
        }
    }
}

func tr(_ chinese: String, _ english: String) -> String {
    AppLanguage.isEnglish ? english : chinese
}
